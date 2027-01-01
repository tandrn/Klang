import Foundation
import XCTest
@testable import ClickWheelUI

@MainActor
final class MediaDeletionTests: XCTestCase {
    private let target = String(repeating: "a", count: 64)
    private let other = String(repeating: "b", count: 64)
    private let at = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Settings: Codable {
        var ids: Set<String>
    }
    private struct Fixture {
        let root: URL
        let library: UUID
        let store: HistoryStore
        let late: History.Batch
    }
    private func fixture() async throws -> Fixture {
        let root = URL.temporaryDirectory.appending(path: "klang-deletion-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        for id in [target, other] {
            let folder = root.appending(path: id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data((id + "-fixture").utf8).write(to: folder.appending(path: "audio.pcm"))
        }
        try Data("unrelated".utf8).write(to: root.appending(path: "sentinel"))
        try Self.seedSettings(root, ids: [target, other])
        let library = UUID(), store = try HistoryStore(url: root.appending(path: "history.sqlite"), libraryID: library, mode: .create)
        try await store.migrateLegacy([target, other].map { .init(trackID: $0, count: 4, last: at) },
                                      migrationID: UUID(), coverageStart: at)
        let timeline = History.Timeline(id: UUID(), sessionID: UUID(), ticksPerSecond: 1000)
        let anchor = History.Anchor(id: UUID(), timelineID: timeline.id, tick: 0, utc: at, timezoneOffset: 0)
        let passes = [target, other].map { History.Pass(id: UUID(), track: .init(id: $0, title: "Fixture", artist: "Test", album: "Synthetic"), durationFrames: 1000, sampleRate: 1000) }
        let intervals = passes.map { History.Interval(id: UUID(), passID: $0.id, sessionID: timeline.sessionID,
            timelineID: timeline.id, anchorID: anchor.id, source: 0..<800, ticks: 0..<800, transportGeneration: UUID()) }
        try await store.write(.init(passes: passes, timelines: [timeline], anchors: [anchor], intervals: intervals))
        let late = History.Batch(passes: [passes[0]], intervals: [.init(id: UUID(), passID: passes[0].id,
            sessionID: timeline.sessionID, timelineID: timeline.id, anchorID: anchor.id,
            source: 800..<900, ticks: 800..<900, transportGeneration: UUID())])
        return Fixture(root: root, library: library, store: store, late: late)
    }
    private func coordinator(_ f: Fixture, store: HistoryStore? = nil) throws -> StagedMediaDeletion {
        let root = f.root
        return try StagedMediaDeletion(root: root, store: store ?? f.store, removeSettings: { id in
            try Self.removeSettings(root, id: id)
        })
    }
    nonisolated private static func seedSettings(_ root: URL, ids: Set<String>) throws {
        #if os(iOS)
        var settings = LibrarySettings()
        settings.favorites = ids
        settings.randomOrder = ids.sorted()
        settings.lyricsOffsets = Dictionary(uniqueKeysWithValues: ids.map { ($0, 0.5) })
        settings.listening = Listening(entries: Dictionary(uniqueKeysWithValues: ids.map { ($0, .init(last: .now, count: 4)) }))
        settings.lists = [.init(name: "Fixture", songs: ids.sorted())]
        try settings.write(to: root)
        #else
        try JSONEncoder().encode(Settings(ids: ids)).write(to: root.appending(path: ".settings.json"), options: .atomic)
        #endif
    }
    nonisolated private static func removeSettings(_ root: URL, id: String) throws {
        #if os(iOS)
        var settings = try LibrarySettings.read(from: root)
        settings.remove(id)
        try settings.write(to: root)
        let saved = try LibrarySettings.read(from: root)
        guard saved.listening?.entries[id] == nil, saved.lyricsOffsets?[id] == nil,
              !saved.favorites.contains(id), saved.randomOrder?.contains(id) != true,
              !saved.lists.contains(where: { $0.songs.contains(id) }) else { throw History.Failure.conflict }
        #else
        let url = root.appending(path: ".settings.json")
        var settings = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: url))
        settings.ids.remove(id)
        try JSONEncoder().encode(settings).write(to: url, options: .atomic)
        #endif
    }
    private func assertRemoved(_ f: Fixture) async throws {
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.root.appending(path: target).path))
        XCTAssertEqual(try Data(contentsOf: f.root.appending(path: other).appending(path: "audio.pcm")), Data((other + "-fixture").utf8))
        XCTAssertEqual(try Data(contentsOf: f.root.appending(path: "sentinel")), Data("unrelated".utf8))
        let count = try await f.store.counter(target), otherCount = try await f.store.counter(other)
        XCTAssertEqual(count.count, 0); XCTAssertEqual(otherCount.count, 5)
        do { _ = try await f.store.write(f.late); XCTFail("late history resurrected deletion") }
        catch { XCTAssertEqual(error as? History.Failure, .deletedTrack) }
        #if os(iOS)
        let settings = try LibrarySettings.read(from: f.root)
        XCTAssertNil(settings.listening?.entries[target]); XCTAssertNotNil(settings.listening?.entries[other])
        XCTAssertEqual(settings.favorites, [other]); XCTAssertEqual(settings.randomOrder, [other])
        XCTAssertEqual(settings.lists.first?.songs, [other]); XCTAssertNil(settings.lyricsOffsets?[target])
        #else
        let settings = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: f.root.appending(path: ".settings.json")))
        XCTAssertEqual(settings.ids, [other])
        #endif
    }

    func testEveryActionAndCommitFaultRecoversWithoutFalseSuccessOrResurrection() async throws {
        var faults: [StagedMediaDeletion.Fault] = []
        for point in StagedMediaDeletion.Point.allCases { faults += [.before(point), .after(point)] }
        for stage in MediaDeletionIntent.Stage.allCases { faults += [.beforeCommit(stage), .afterCommit(stage)] }
        for fault in faults {
            let f = try await fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
            let owner = try coordinator(f); _ = try await owner.open()
            let failed = try await owner.remove(target, fence: { _ in }, fault: fault)
            XCTAssertFalse(failed.completed, "fault \(fault)"); XCTAssertNotNil(failed.notice)
            let recovered = try HistoryStore(url: f.root.appending(path: "history.sqlite"), libraryID: f.library)
            let fresh = try coordinator(f, store: recovered); _ = try await fresh.open()
            if failed.intent != nil {
                do { _ = try await fresh.acquire(target); XCTFail("pending deletion admitted a reader") }
                catch {}
            }
            let result = try await fresh.remove(target, fence: { _ in })
            XCTAssertTrue(result.completed, "\(fault): \(result.notice ?? "")")
            if let original = failed.intent { XCTAssertEqual(result.intent?.id, original.id) }
            let revision = try await recovered.revision()
            let repeated = try await fresh.remove(target, fence: { _ in XCTFail("completed retry fenced again") })
            XCTAssertTrue(repeated.completed)
            let after = try await recovered.revision()
            XCTAssertEqual(revision, after)
            try await assertRemoved(f)
        }
    }

    func testLeasesRevokeBeforeRenameAndUnrelatedReaderSurvives() async throws {
        let f = try await fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let owner = try coordinator(f); _ = try await owner.open()
        let active = try await owner.acquire(target), unaffected = try await owner.acquire(other)
        let pending = try await owner.remove(target, fence: { _ in })
        XCTAssertFalse(pending.completed); XCTAssertEqual(pending.intent?.stage, .requested)
        XCTAssertThrowsError(try active.check()); XCTAssertNoThrow(try unaffected.check())
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.appending(path: target).path))
        await owner.release(active)
        let done = try await owner.remove(target, fence: { _ in })
        XCTAssertTrue(done.completed); XCTAssertNoThrow(try unaffected.check())
        await owner.release(unaffected)
        try await assertRemoved(f)
    }

    func testSymlinksConflictsAndUnknownStagingArtifactsPreserveFiles() async throws {
        let f = try await fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let owner = try coordinator(f); _ = try await owner.open()
        let staging = f.root.appending(path: ".deletions")
        let orphan = staging.appending(path: "unowned.payload")
        try Data("keep".utf8).write(to: orphan)
        let first = try await owner.remove(target, fence: { _ in }, fault: .after(.rename))
        XCTAssertFalse(first.completed); XCTAssertEqual(first.intent?.stage, .fenced)
        let live = f.root.appending(path: target)
        try FileManager.default.createDirectory(at: live, withIntermediateDirectories: false)
        try Data("new-import".utf8).write(to: live.appending(path: "new"))
        let conflict = try await owner.remove(target, fence: { _ in })
        XCTAssertFalse(conflict.completed)
        XCTAssertEqual(try Data(contentsOf: live.appending(path: "new")), Data("new-import".utf8))
        try FileManager.default.removeItem(at: live)
        let done = try await owner.remove(target, fence: { _ in })
        XCTAssertTrue(done.completed); XCTAssertEqual(try Data(contentsOf: orphan), Data("keep".utf8))
        // A symlink track folder must not allow traversal into another track.
        try FileManager.default.createSymbolicLink(at: live, withDestinationURL: f.root.appending(path: other))
        let again = try await owner.remove(target, fence: { _ in })
        XCTAssertFalse(again.completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.appending(path: other).appending(path: "audio.pcm").path))
        do { _ = try await owner.remove("../escape", fence: { _ in }); XCTFail("accepted traversal") } catch {}
    }

    func testIntentAndLeaseAdmissionRemainBounded() async throws {
        let f = try await fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let owner = try coordinator(f); _ = try await owner.open()
        var permits: [MediaReadPermit] = []
        for _ in 0..<16 { permits.append(try await owner.acquire(target)) }
        do { _ = try await owner.acquire(target); XCTFail("unbounded leases") } catch {}
        for permit in permits { await owner.release(permit) }
        for number in 0..<32 {
            let hex = String(number, radix: 16)
            _ = try await f.store.beginDeletion(trackID: String(repeating: "0", count: 64 - hex.count) + hex)
        }
        do { _ = try await f.store.beginDeletion(trackID: target); XCTFail("unbounded intents") } catch {}
        let pending = try await owner.open()
        XCTAssertEqual(pending.count, 32)
        do { _ = try await owner.remove(target, fence: { _ in }); XCTFail("unbounded pending RAM") } catch {}
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.root.appending(path: target).path))
    }

    func testVersionOneMigrationRetainsHistory() async throws {
        let f = try await fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let db = try HistoryDatabase(url: f.root.appending(path: "history.sqlite"), create: false)
        try db.executeScript("DROP TABLE media_deletions; PRAGMA user_version=1;")
        let reopened = try HistoryStore(url: f.root.appending(path: "history.sqlite"), libraryID: f.library)
        let counter = try await reopened.counter(target), pending = try await reopened.pendingDeletions()
        XCTAssertEqual(counter.count, 5); XCTAssertTrue(pending.isEmpty)
        let intent = try await reopened.beginDeletion(trackID: target)
        let same = try await reopened.beginDeletion(trackID: target, fault: .afterCommit)
        XCTAssertEqual(intent, same)
    }
}
