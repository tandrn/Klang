import Foundation
import SQLite3
import XCTest
@testable import ClickWheelUI

@MainActor
final class HistoryStoreTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    private struct FakeTimeline {
        let pass: History.Pass
        let timeline: History.Timeline
        let anchor: History.Anchor
        let generation = UUID()

        init(at date: Date, pass: History.Pass? = nil, sessionID: UUID = UUID(), name: String = "song") {
            self.pass = pass ?? .init(id: UUID(), track: .init(id: name, title: name, artist: "Artist", album: "Album"),
                                     durationFrames: 100_000, sampleRate: 1000)
            timeline = .init(id: UUID(), sessionID: sessionID, ticksPerSecond: 1000)
            anchor = .init(id: UUID(), timelineID: timeline.id, tick: 0, utc: date, timezoneOffset: 0)
        }

        func interval(_ source: Range<Int64>, at tick: Int64) -> History.Interval {
            .init(id: UUID(), passID: pass.id, sessionID: timeline.sessionID, timelineID: timeline.id,
                  anchorID: anchor.id, source: source, ticks: tick..<(tick + source.upperBound - source.lowerBound),
                  transportGeneration: generation)
        }

        func event(_ kind: History.Kind, sequence: Int64, tick: Int64, frame: Int64) -> History.Event {
            .init(id: UUID(), sessionID: timeline.sessionID, sequence: sequence, passID: pass.id,
                  timelineID: timeline.id, anchorID: anchor.id, tick: tick, frame: frame,
                  transportGeneration: generation, kind: kind)
        }

        func batch(_ intervals: [History.Interval] = [], events: [History.Event] = []) -> History.Batch {
            .init(passes: [pass], timelines: [timeline], anchors: [anchor], intervals: intervals, events: events)
        }
    }

    private func temporary() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "klang-history-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func create(_ folder: URL, library: UUID = UUID(), baseline: Int64 = 4) async throws -> HistoryStore {
        let store = try HistoryStore(url: folder.appending(path: "history.sqlite"), libraryID: library, mode: .create)
        try await store.migrateLegacy([.init(trackID: "song", count: baseline, last: epoch.addingTimeInterval(-100))],
                                      migrationID: UUID(), coverageStart: epoch)
        return store
    }

    private func expectFailure(_ expected: History.Failure? = nil, _ operation: () async throws -> Void,
                               file: StaticString = #filePath, line: UInt = #line) async {
        do { try await operation(); XCTFail("Expected failure", file: file, line: line) }
        catch {
            if let expected { XCTAssertEqual(error as? History.Failure, expected, file: file, line: line) }
        }
    }

    func testQualificationOnceAndMinutesContinueAfterThreshold() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder)
        let fake = FakeTimeline(at: epoch)
        let first = fake.batch([fake.interval(0..<75_000, at: 0)])
        let revision = try await store.write(first)
        let duplicateRevision = try await store.write(first)
        XCTAssertEqual(revision, duplicateRevision)
        try await store.write(fake.batch([fake.interval(75_000..<100_000, at: 75_000), fake.interval(0..<10_000, at: 100_000)]))
        let progress = try await store.progress(fake.pass.id)
        let counter = try await store.counter("song")
        let summary = try await store.summary()
        XCTAssertEqual(progress?.ranges, [0..<100_000])
        XCTAssertEqual(progress?.qualifiedAt, epoch.addingTimeInterval(75))
        XCTAssertEqual(counter.count, 5)
        XCTAssertEqual(counter.last, epoch.addingTimeInterval(75))
        XCTAssertEqual(summary.totalSeconds, 110, accuracy: 0.00001)
        XCTAssertEqual(summary.coverageStart, epoch)
    }

    func testRelistenAndSeekDoNotInventCoverageOrPauseTime() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder)
        let f = FakeTimeline(at: epoch)
        try await store.write(f.batch([f.interval(0..<50_000, at: 0), f.interval(0..<50_000, at: 60_000)],
            events: [f.event(.paused, sequence: 0, tick: 50_000, frame: 50_000),
                     f.event(.seeked, sequence: 1, tick: 60_000, frame: 0)]))
        let before = try await store.counter("song")
        XCTAssertEqual(before.count, 4)
        let mixedPosition = try await store.progress(f.pass.id)
        XCTAssertEqual(mixedPosition?.lastFrame, 50_000)
        XCTAssertEqual(mixedPosition?.lastTick, 110_000)
        try await store.write(f.batch([f.interval(50_000..<80_000, at: 110_000)]))
        let progress = try await store.progress(f.pass.id)
        let summary = try await store.summary()
        XCTAssertEqual(progress?.ranges, [0..<80_000])
        XCTAssertEqual(progress?.qualifiedAt, epoch.addingTimeInterval(135))
        XCTAssertEqual(progress?.lastFrame, 80_000)
        XCTAssertEqual(summary.totalSeconds, 130, accuracy: 0.00001)
    }

    func testCrashBeforeAndAfterCommitAndRestoreDoNotLoseOrDoubleQualification() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let library = UUID(), f = FakeTimeline(at: epoch)
        let store = try await create(folder, library: library)
        let batch = f.batch([f.interval(0..<80_000, at: 0)])
        await expectFailure(.injected) { _ = try await store.write(batch, fault: .beforeCommit) }
        let missing = try await store.progress(f.pass.id)
        let baseline = try await store.counter("song")
        XCTAssertNil(missing); XCTAssertEqual(baseline.count, 4)
        await expectFailure(.injected) { _ = try await store.write(batch, fault: .afterCommit) }
        let restored = try HistoryStore(url: folder.appending(path: "history.sqlite"), libraryID: library)
        let saved = try await restored.progress(f.pass.id)
        let revision = try await restored.write(batch)
        XCTAssertEqual(saved?.revision, revision)
        let counter = try await restored.counter("song"), summary = try await restored.summary()
        XCTAssertEqual(counter.count, 5)
        XCTAssertEqual(summary.totalSeconds, 80, accuracy: 0.00001)
        // Restore reads SQLite's revision, policy and coverage, never a stale JSON counted flag.
        XCTAssertEqual(saved?.ranges, [0..<80_000])
        XCTAssertEqual(saved?.lastFrame, 80_000)
    }

    func testLegacyMigrationIsAtomicAndNeverRebasesAfterCommit() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let library = UUID()
        let store = try HistoryStore(url: folder.appending(path: "history.sqlite"), libraryID: library, mode: .create)
        let legacy = [History.Legacy(trackID: "song", count: 4, last: epoch)]
        await expectFailure(.injected) { try await store.migrateLegacy(legacy, migrationID: UUID(), coverageStart: self.epoch, fault: .beforeCommit) }
        await expectFailure(.notMigrated) { _ = try await store.write(.init()) }
        let none = try await store.counter("song")
        XCTAssertEqual(none.count, 0)
        await expectFailure(.injected) { try await store.migrateLegacy(legacy, migrationID: UUID(), coverageStart: self.epoch, fault: .afterCommit) }
        let reopened = try HistoryStore(url: folder.appending(path: "history.sqlite"), libraryID: library)
        try await reopened.migrateLegacy([.init(trackID: "song", count: 99, last: epoch)], migrationID: UUID(), coverageStart: epoch)
        let counter = try await reopened.counter("song"), summary = try await reopened.summary()
        XCTAssertEqual(counter.count, 4)
        XCTAssertEqual(summary.totalSeconds, 0)
    }

    func testLegacyAlreadyCountedPolicySurvivesMultipleRestarts() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let library = UUID(), store = try await create(folder, library: library)
        var pass = FakeTimeline(at: epoch).pass
        pass.policy = .legacyAlreadyCounted
        let f = FakeTimeline(at: epoch, pass: pass)
        try await store.write(f.batch([f.interval(0..<90_000, at: 0)]))
        for _ in 0..<2 {
            let reopened = try HistoryStore(url: folder.appending(path: "history.sqlite"), libraryID: library)
            let saved = try await reopened.progress(pass.id)
            XCTAssertEqual(saved?.pass.policy, .legacyAlreadyCounted)
            XCTAssertNil(saved?.qualifiedAt)
            let counter = try await reopened.counter("song")
            XCTAssertEqual(counter.count, 4)
        }
    }

    func testRestartAndClockEpochReuseTicksWithoutCollapsingMinutes() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder)
        let a = FakeTimeline(at: epoch)
        let b = FakeTimeline(at: epoch, pass: a.pass)
        let reset = FakeTimeline(at: epoch.addingTimeInterval(100), pass: a.pass, sessionID: b.timeline.sessionID)
        for f in [a, b, reset] { try await store.write(f.batch([f.interval(0..<10_000, at: 0)])) }
        let summary = try await store.summary(), saved = try await store.progress(a.pass.id)
        XCTAssertEqual(summary.totalSeconds, 30, accuracy: 0.00001)
        XCTAssertEqual(saved?.ranges, [0..<10_000])
    }

    func testCrossfadeUnionAndPeriodClipping() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder)
        let a = FakeTimeline(at: epoch)
        let b = FakeTimeline(at: epoch, name: "other")
        let overlap = History.Interval(id: UUID(), passID: b.pass.id, sessionID: a.timeline.sessionID,
            timelineID: a.timeline.id, anchorID: a.anchor.id, source: 0..<20_000,
            ticks: 10_000..<30_000, transportGeneration: UUID())
        var batch = a.batch([a.interval(0..<20_000, at: 0), overlap]); batch.passes.append(b.pass)
        try await store.write(batch)
        let summary = try await store.summary()
        XCTAssertEqual(summary.totalSeconds, 30, accuracy: 0.00001)
        XCTAssertEqual(summary.trackSeconds.values.reduce(0, +), 40, accuracy: 0.00001)
        let slice = try await store.summary(in: .init(start: epoch.addingTimeInterval(15), duration: 10))
        XCTAssertEqual(slice.totalSeconds, 10, accuracy: 0.00001)
        XCTAssertEqual(slice.trackSeconds["song"], 5)
        XCTAssertEqual(slice.trackSeconds["other"], 10)
    }

    func testMidnightTimezoneAndUTCJumpUseAnchorsNotWallClockDuration() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder)
        let date = try Date("2026-12-31T23:59:50Z", strategy: .iso8601)
        let f = FakeTimeline(at: date)
        let jump = History.Anchor(id: UUID(), timelineID: f.timeline.id, tick: 20_000,
                                  utc: date.addingTimeInterval(-3600), timezoneOffset: 3600, ambiguous: true)
        let second = History.Interval(id: UUID(), passID: f.pass.id, sessionID: f.timeline.sessionID,
            timelineID: f.timeline.id, anchorID: jump.id, source: 20_000..<30_000,
            ticks: 20_000..<30_000, transportGeneration: UUID())
        var batch = f.batch([f.interval(0..<20_000, at: 0), second]); batch.anchors.append(jump)
        try await store.write(batch)
        let summary = try await store.summary()
        XCTAssertEqual(summary.totalSeconds, 30, accuracy: 0.00001)
        XCTAssertTrue(summary.ambiguousClock)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let midnight = try Date("2027-01-01T00:00:00Z", strategy: .iso8601)
        let period = try XCTUnwrap(calendar.dateInterval(of: .day, for: midnight))
        let day = try await store.summary(in: period)
        XCTAssertEqual(day.totalSeconds, 10, accuracy: 0.00001)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: -3600))
        let shifted = try XCTUnwrap(calendar.dateInterval(of: .day, for: midnight))
        let previous = try await store.summary(in: shifted)
        XCTAssertEqual(previous.totalSeconds, 30, accuracy: 0.00001)
    }

    func testIntervalAndEventIdentityConflictsRollbackWholeCheckpoint() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        let heard = f.interval(0..<10_000, at: 0)
        let event = f.event(.paused, sequence: 4, tick: 10_000, frame: 10_000)
        try await store.write(f.batch([heard], events: [event]))
        // A new batch can retry existing immutable rows without recounting.
        try await store.write(f.batch([heard], events: [event]))
        let clash = f.event(.resumed, sequence: 4, tick: 11_000, frame: 10_000)
        await expectFailure(.conflict) { _ = try await store.write(f.batch([f.interval(10_000..<20_000, at: 10_000)], events: [clash])) }
        let summary = try await store.summary()
        XCTAssertEqual(summary.totalSeconds, 10, accuracy: 0.00001)
    }

    func testDeleteFailureRollbackAndTombstoneRejectsLateWrites() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        try await store.write(f.batch([f.interval(0..<80_000, at: 0)]))
        await expectFailure(.injected) { try await store.delete(trackID: "song", fault: .beforeCommit) }
        let intact = try await store.counter("song")
        XCTAssertEqual(intact.count, 5)
        try await store.delete(trackID: "song")
        let removed = try await store.counter("song"), summary = try await store.summary()
        XCTAssertEqual(removed.count, 0); XCTAssertEqual(summary.totalSeconds, 0)
        await expectFailure(.deletedTrack) { _ = try await store.write(f.batch([f.interval(80_000..<90_000, at: 80_000)])) }
    }

    func testCorruptFutureWrongLibraryAndMissingStoresAreNeverReplaced() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "history.sqlite"), library = UUID()
        await expectFailure(.missingStore) { _ = try HistoryStore(url: url, libraryID: library) }
        let corrupt = Data("damaged database".utf8)
        try corrupt.write(to: url)
        await expectFailure { _ = try HistoryStore(url: url, libraryID: library) }
        XCTAssertEqual(try Data(contentsOf: url), corrupt)
        try FileManager.default.removeItem(at: url)
        _ = try await create(folder, library: library)
        await expectFailure(.wrongLibrary) { _ = try HistoryStore(url: url, libraryID: UUID()) }
        let database = try HistoryDatabase(url: url, create: false)
        try database.query("PRAGMA user_version=99")
        let bytes = try Data(contentsOf: url)
        await expectFailure(.schema(99)) { _ = try HistoryStore(url: url, libraryID: library) }
        XCTAssertEqual(try Data(contentsOf: url), bytes)
    }

    func testActualSQLiteFullIsAtomicAndBaselineRemainsReadable() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let library = UUID(), store = try await create(folder, library: library)
        let database = try HistoryDatabase(url: folder.appending(path: "history.sqlite"), create: false)
        let pages = try database.query("PRAGMA page_count")[0][0].integer
        let limited = try HistoryStore(url: folder.appending(path: "history.sqlite"), libraryID: library, maximumPages: Int(pages))
        let passes = (0..<10).map { _ in
            History.Pass(id: UUID(), track: .init(id: "new", title: String(repeating: "x", count: 4000), artist: "", album: ""), durationFrames: 1000, sampleRate: 1000)
        }
        await expectFailure(.sqlite(SQLITE_FULL)) { _ = try await limited.write(.init(passes: passes)) }
        let counter = try await store.counter("song"), missing = try await limited.progress(passes[0].id)
        XCTAssertEqual(counter.count, 4); XCTAssertNil(missing)
    }

    func testRecorderBoundsFailureBufferAndPersistsExplicitOverflowGap() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try HistoryStore(url: folder.appending(path: "history.sqlite"), libraryID: UUID(), mode: .create)
        let recorder = HistoryRecorder(store: store, capacity: 2), f = FakeTimeline(at: epoch)
        for i: Int64 in 0..<8 { try await recorder.submit(f.batch([f.interval(0..<1000, at: i * 1000)]), at: epoch) }
        let buffered = await recorder.bufferedBatches, notice = await recorder.notice
        XCTAssertEqual(buffered, 3); XCTAssertNotNil(notice)
        try await store.migrateLegacy([], migrationID: UUID(), coverageStart: epoch)
        await recorder.flush()
        let empty = await recorder.bufferedBatches, clear = await recorder.notice
        let summary = try await store.summary()
        XCTAssertEqual(empty, 0); XCTAssertNil(clear)
        XCTAssertEqual(summary.totalSeconds, 2, accuracy: 0.00001)
        XCTAssertEqual(summary.gaps.map(\.reason), ["bufferOverflow"])
    }

    func testRecorderReportsOnlyCommittedPositionsAndBoundsRetryWork() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        let recorder = HistoryRecorder(store: store, capacity: 2, attemptsPerDrain: 3)
        let batch = f.batch([f.interval(0..<75_000, at: 0)])
        let failed = try await recorder.submit(batch, at: epoch, fault: .beforeCommit)
        XCTAssertTrue(failed.accepted); XCTAssertTrue(failed.committed.isEmpty)
        XCTAssertEqual(failed.writeAttempts, 3)
        let prior = try await store.progress(f.pass.id)
        XCTAssertNil(prior)
        // First attempt commits but loses its reply. Second is an idempotent lookup.
        let recovered = await recorder.flush(fault: .afterCommit)
        XCTAssertEqual(recovered.writeAttempts, 2)
        XCTAssertEqual(recovered.committed.map { $0.batchID }, [batch.id])
        let saved = try await store.progress(f.pass.id), counter = try await store.counter("song")
        XCTAssertEqual(saved?.revision, recovered.committed.first?.revision)
        XCTAssertEqual(saved?.lastFrame, 75_000); XCTAssertEqual(counter.count, 5)
        let empty = await recorder.flush()
        XCTAssertEqual(empty.writeAttempts, 0); XCTAssertTrue(empty.committed.isEmpty)
    }

    func testRecorderOverflowAdmissionIsSeparateFromDurability() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        let recorder = HistoryRecorder(store: store, capacity: 1, attemptsPerDrain: 1)
        let first = f.batch([f.interval(0..<1000, at: 0)])
        let a = try await recorder.submit(first, at: epoch, fault: .afterCommit)
        XCTAssertTrue(a.accepted); XCTAssertTrue(a.committed.isEmpty)
        let dropped = try await recorder.submit(f.batch([f.interval(1000..<2000, at: 1000)]), at: epoch)
        XCTAssertFalse(dropped.accepted)
        XCTAssertTrue(dropped.committed.contains(where: { $0.batchID == first.id }))
        let summary = try await store.summary()
        XCTAssertEqual(summary.totalSeconds, 1)
        XCTAssertEqual(summary.gaps.map { $0.reason }, ["bufferOverflow"])
    }

    func testPassFingerprintIsOptionalForOldSnapshotsAndImmutableForNewOnes() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        let oldData = try JSONEncoder().encode(f.pass)
        let decoded = try JSONDecoder().decode(History.Pass.self, from: oldData)
        XCTAssertNil(decoded.mediaSHA256)
        var pass = f.pass
        pass.mediaSHA256 = String(repeating: "a", count: 64)
        let new = FakeTimeline(at: epoch, pass: pass)
        try await store.write(new.batch([new.interval(0..<1000, at: 0)]))
        pass.mediaSHA256 = String(repeating: "b", count: 64)
        let changed = FakeTimeline(at: epoch, pass: pass)
        await expectFailure(.conflict) { _ = try await store.write(changed.batch()) }
        var malformed = f.pass
        malformed.mediaSHA256 = "bad"
        await expectFailure(.invalid("media fingerprint")) {
            _ = try await store.write(.init(passes: [malformed]))
        }
    }

    func testPagedSummaryAndCheckpointWritesAtUsefulVolume() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        for page: Int64 in 0..<10 {
            let intervals = (0..<100).map { i in f.interval(0..<1000, at: (page * 100 + Int64(i)) * 1000) }
            try await store.write(f.batch(intervals))
        }
        let summary = try await store.summary(), count = try await store.counter("song")
        XCTAssertEqual(summary.totalSeconds, 1000, accuracy: 0.00001)
        XCTAssertEqual(count.count, 4)
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.appending(path: "history.sqlite").path)
        let bytes = try XCTUnwrap(attributes[.size] as? NSNumber).intValue
        XCTAssertLessThan(bytes, 2_000_000, "1000 synthetic rows need no media-size storage")
    }

    func testChangedBatchIDPayloadAndInvalidMappingsCannotMutateHistory() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        var batch = f.batch([f.interval(0..<10_000, at: 0)])
        try await store.write(batch)
        batch.intervals = [f.interval(0..<20_000, at: 10_000)]
        await expectFailure(.conflict) { _ = try await store.write(batch) }
        await expectFailure(.invalid("out of order interval")) {
            _ = try await store.write(f.batch([f.interval(0..<1000, at: 5000)]))
        }
        let wrongSession = History.Interval(id: UUID(), passID: f.pass.id, sessionID: UUID(),
            timelineID: f.timeline.id, anchorID: f.anchor.id, source: 0..<1000,
            ticks: 10_000..<11_000, transportGeneration: UUID())
        await expectFailure(.invalid("interval")) { _ = try await store.write(f.batch([wrongSession])) }
        let summary = try await store.summary()
        XCTAssertEqual(summary.totalSeconds, 10, accuracy: 0.00001)
    }

    func testTerminalEventsRestoreAtDurableFrameWithoutAddingUnknownTail() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        for (index, kind) in [History.Kind.resumed, .interrupted, .routeReset, .failed, .skipped, .completed].enumerated() {
            let event = f.event(kind, sequence: Int64(index), tick: Int64(index * 1000), frame: 123)
            try await store.write(f.batch(events: [event]))
            let progress = try await store.progress(f.pass.id)
            XCTAssertEqual(progress?.lastKind, kind)
            XCTAssertEqual(progress?.lastFrame, 123)
        }
        let summary = try await store.summary(), count = try await store.counter("song")
        XCTAssertEqual(summary.totalSeconds, 0)
        XCTAssertEqual(count.count, 4)
    }

    func testDeletingBufferedTrackDoesNotPoisonOtherTrackWrites() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try HistoryStore(url: folder.appending(path: "history.sqlite"), libraryID: UUID(), mode: .create)
        let recorder = HistoryRecorder(store: store), f = FakeTimeline(at: epoch)
        try await recorder.submit(f.batch([f.interval(0..<1000, at: 0)]), at: epoch)
        try await store.migrateLegacy([], migrationID: UUID(), coverageStart: epoch)
        try await store.delete(trackID: "song")
        let other = FakeTimeline(at: epoch, name: "other")
        try await recorder.submit(other.batch([other.interval(0..<1000, at: 0)]), at: epoch)
        let summary = try await store.summary(), buffered = await recorder.bufferedBatches
        XCTAssertEqual(summary.trackSeconds, ["other": 1])
        XCTAssertEqual(buffered, 0)
        XCTAssertEqual(summary.gaps.map(\.reason), ["deletedCheckpoint"])
    }

    func testPasslessCheckpointRejectedBeforeBufferingOrDeletion() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), f = FakeTimeline(at: epoch)
        try await store.write(f.batch([f.interval(0..<1000, at: 0)]))
        let recorder = HistoryRecorder(store: store)
        let missingSnapshot = History.Batch(intervals: [f.interval(1000..<2000, at: 1000)])
        await expectFailure(.invalid("checkpoint pass snapshots")) {
            try await recorder.submit(missingSnapshot, at: self.epoch)
        }
        try await store.delete(trackID: "song")
        await expectFailure(.invalid("checkpoint pass snapshots")) {
            try await recorder.submit(missingSnapshot, at: self.epoch)
        }
        let buffered = await recorder.bufferedBatches
        XCTAssertEqual(buffered, 0)
    }

    func testEarlierEventAndClosedTimelineCannotRewindRestoredPosition() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder), a = FakeTimeline(at: epoch)
        try await store.write(a.batch([a.interval(0..<20_000, at: 0)]))
        await expectFailure(.invalid("out of order checkpoint")) {
            _ = try await store.write(a.batch(events: [a.event(.seeked, sequence: 0, tick: 10_000, frame: 0)]))
        }
        let b = FakeTimeline(at: epoch.addingTimeInterval(30), pass: a.pass)
        try await store.write(b.batch([b.interval(20_000..<25_000, at: 0)]))
        await expectFailure(.invalid("closed timeline")) {
            _ = try await store.write(a.batch([a.interval(25_000..<30_000, at: 20_000)]))
        }
        let restored = try await store.progress(a.pass.id)
        XCTAssertEqual(restored?.lastFrame, 25_000)
        XCTAssertEqual(restored?.lastTimelineID, b.timeline.id)
        var mixed = b.batch([b.interval(25_000..<30_000, at: 5000), a.interval(25_000..<30_000, at: 20_000)])
        mixed.timelines.append(a.timeline)
        await expectFailure(.invalid("checkpoint timeline boundary")) { _ = try await store.write(mixed) }
    }

    func testClearSnapshotRemainsEmptyAfterReopenAndLegacyReplay() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let library = UUID(), migration = UUID(), f = FakeTimeline(at: epoch)
        let url = folder.appending(path: "history.sqlite")
        let store = try HistoryStore(url: url, libraryID: library, mode: .create)
        let legacy = [History.Legacy(trackID: "song", count: 2, last: epoch)]
        try await store.migrateLegacy(legacy, migrationID: migration, coverageStart: epoch)
        try await store.write(f.batch([f.interval(0..<75_000, at: 0)]))
        let before = try await store.listeningSnapshot()
        XCTAssertEqual(before.first?.count, 3)
        try await store.clearListening()
        let reopened = try HistoryStore(url: url, libraryID: library)
        try await reopened.migrateLegacy(legacy, migrationID: migration, coverageStart: epoch)
        let after = try await reopened.listeningSnapshot(), progress = try await reopened.progress(f.pass.id)
        XCTAssertTrue(after.isEmpty)
        XCTAssertNil(progress)
    }

    func testReimportRequiresCompletedDeletionAndOldBatchCannotResurrectCredit() async throws {
        let folder = try temporary(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await create(folder, baseline: 0)
        let id = String(repeating: "d", count: 64), first = FakeTimeline(at: epoch, name: String(repeating: "d", count: 64))
        let oldBatch = first.batch([first.interval(0..<75_000, at: 0)])
        try await store.write(oldBatch)
        var intent = try await store.beginDeletion(trackID: id)
        await expectFailure(.deletedTrack) { try await store.readmitCompletedDeletion(id) }
        for stage: MediaDeletionIntent.Stage in [.fenced, .staged, .historyDeleted, .settingsRemoved, .filesRemoved, .complete] {
            intent = try await store.advanceDeletion(intent, to: stage)
        }
        try await store.readmitCompletedDeletion(id)
        let next = FakeTimeline(at: epoch.addingTimeInterval(100), name: id)
        try await store.write(next.batch([next.interval(0..<75_000, at: 0)]))
        try await store.write(oldBatch)
        let count = try await store.counter(id), oldProgress = try await store.progress(first.pass.id)
        XCTAssertEqual(count.count, 1)
        XCTAssertNil(oldProgress)
    }
}
