import AVFAudio
import Foundation
import XCTest

private final class LifecycleHost {
    let engine: OpaquePointer
    let bridge: OpaquePointer
    private var driver: OpaquePointer?
    init() throws {
        guard let engine = KlangRealtimeEngineCreate(48_000, 1, 257, 8, 256),
              let bridge = KlangRealtimeEngineBridge(engine) else { throw EngineProbeFailure.check("refill engine") }
        self.engine = engine; self.bridge = bridge
        guard let driver = KlangRealtimeTestDriverCreate(bridge) else {
            _ = KlangRealtimeEngineStop(engine); KlangRealtimeEngineDestroy(engine)
            throw EngineProbeFailure.check("refill host")
        }
        self.driver = driver
    }
    func render(_ count: UInt32 = 257) throws -> [[Float]] {
        guard let driver else { throw EngineProbeFailure.check("closed host") }
        try require(KlangRealtimeTestDriverBegin(driver, count), "refill callback begin")
        try require(KlangRealtimeTestDriverAwait(driver) == 0, "refill output failed")
        return try (0..<2).map { channel in
            guard let samples = KlangRealtimeTestDriverSamples(driver, UInt32(channel)) else { throw EngineProbeFailure.check("refill output samples") }
            return Array(UnsafeBufferPointer(start: samples, count: Int(count)))
        }
    }
    func detachAndStop() -> Bool {
        KlangRealtimeRequestStop(bridge)
        if let driver { KlangRealtimeTestDriverDestroy(driver); self.driver = nil }
        return KlangRealtimeEngineStop(engine)
    }
    deinit {
        precondition(detachAndStop())
        KlangRealtimeEngineDestroy(engine)
    }
}

private actor LifecycleGate {
    let step: RefillDecoder.Step
    let occurrence: Int
    private var count = 0
    private var arrived = false
    private var release: CheckedContinuation<Void, Never>?
    init(_ step: RefillDecoder.Step, occurrence: Int = 1) { self.step = step; self.occurrence = occurrence }
    func hold(_ step: RefillDecoder.Step) async {
        guard step == self.step else { return }
        count += 1
        guard count == occurrence else { return }
        arrived = true
        await withCheckedContinuation { release = $0 }
    }
    func wait() async throws {
        for _ in 0..<1000 {
            if arrived { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw EngineProbeFailure.check("decoder gate arrival timeout")
    }
    func resume() { release?.resume(); release = nil }
}

@MainActor
final class AudioLifecycleTests: XCTestCase {
    private let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    private struct LibraryFixture {
        let root: URL
        let tracks: [Track]
        let samples: [[[Float]]]
        let names: [String]
    }
    private func fixture(codecs: Bool = false, count: Int = 3, frames: Int = 4_123) throws -> LibraryFixture {
        let root = URL.temporaryDirectory.appending(path: "klang-refill-fixtures-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        do {
            let fixtures: [Fixture]
            if codecs {
                fixtures = Array(try makeFixtures(in: root).fixtures.prefix(6))
            } else {
                fixtures = try (0..<count).map { index in
                    let url = root.appending(path: "tone-" + String(index) + ".caf")
                    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
                    let data = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(frames)))
                    data.frameLength = UInt32(frames)
                    let channels = try XCTUnwrap(data.floatChannelData)
                    for channel in 0..<2 {
                        for frame in 0..<frames {
                            channels[channel][frame] = Float((frame * (channel + 1) + index * 103) % 997) / 997 * 0.4 - 0.2
                        }
                    }
                    do { let file = try AVAudioFile(forWriting: url, settings: format.settings); try file.write(from: data) }
                    return Fixture(name: "pcm-" + String(index), url: url, rate: 48_000, channels: 2, frames: frames)
                }
            }
            var tracks: [Track] = [], samples: [[[Float]]] = []
            for (index, fixture) in fixtures.enumerated() {
                let id = String(repeating: "0", count: 62) + String(index + 16, radix: 16)
                let folder = root.appending(path: id)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                let filename = fixture.url.lastPathComponent
                try FileManager.default.copyItem(at: fixture.url, to: folder.appending(path: filename))
                tracks.append(Track(id: id, filename: filename, title: fixture.name, artist: "Synthetic",
                    album: "Refill", duration: Double(fixture.frames) / fixture.rate, added: anchor,
                    albumArtist: "Synthetic", trackNumber: index + 1, discNumber: 1))
                let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
                samples.append(try makeOracle(fixture, format: format).samples)
            }
            return LibraryFixture(root: root, tracks: tracks, samples: samples, names: fixtures.map { $0.name })
        } catch { try? FileManager.default.removeItem(at: root); throw error }
    }

    private struct Rig {
        let owner: AudioLifecycleOwner
        let host: LifecycleHost
        let store: HistoryStore
        let libraryID: UUID
    }
    private func rig(_ f: LibraryFixture, queueCount: Int? = nil, capacity: Int = 8, attempts: Int = 3,
                     libraryID: UUID? = nil, restored: ConfirmedHistoryDelivery.Restored? = nil,
                     beforeReply: (@Sendable (RefillDecoder.Step) async -> Void)? = nil) async throws -> Rig {
        let id = libraryID ?? UUID()
        let store = try HistoryStore(url: f.root.appending(path: ".lifecycle.sqlite"), libraryID: id,
                                     mode: libraryID == nil ? .create : .existing)
        try await store.migrateLegacy([], migrationID: UUID(), coverageStart: anchor)
        var queue = PlayQueue(); queue.order = Array(f.tracks.prefix(queueCount ?? f.tracks.count)).map { $0.id }
        queue.source = .snapshot(queue.order)
        let host = try LifecycleHost()
        let owner = try AudioLifecycleOwner(bridge: host.bridge, queue: queue,
            context: .init(currentID: f.tracks[0].id), tracks: f.tracks, root: f.root, store: store, utc: anchor,
            recorderCapacity: capacity, attemptsPerDrain: attempts, restored: restored, beforeReply: beforeReply,
            removeSettings: { id in
                var settings = try LibrarySettings.read(from: f.root)
                settings.remove(id); try settings.write(to: f.root)
            }, stopGraph: { host.detachAndStop() })
        _ = try await owner.open()
        return Rig(owner: owner, host: host, store: store, libraryID: id)
    }
    @discardableResult
    private func step(_ r: Rig, fault: HistoryStore.CommitFault = .none) async throws -> [[Float]] {
        try await r.owner.pump(fault: fault)
        let output = try r.host.render()
        try await r.owner.service(fault: fault)
        XCTAssertEqual(r.owner.coordinator.transport.phase, .running)
        return output
    }
    private func settle(_ r: Rig) async throws {
        for _ in 0..<24 {
            _ = try await step(r)
            if r.owner.coordinator.phase == .playing || r.owner.coordinator.phase == .paused { return }
        }
        XCTFail("lifecycle failed to settle")
    }

    func testConfirmedOutputReachesSQLiteWithExactTailAndBothChannels() async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f)
        let first = try await step(r), second = try await step(r)
        for channel in 0..<2 {
            XCTAssertEqual(first[channel] + second[channel], Array(f.samples[0][channel].prefix(514)))
        }
        let applied = try XCTUnwrap(r.owner.applied)
        XCTAssertEqual(applied.checkpoint.frame, 514)
        XCTAssertNil(r.owner.durable)
        try await r.owner.close()
        let progress = try await r.store.progress(applied.checkpoint.domain.passID)
        let summary = try await r.store.summary()
        XCTAssertEqual(progress?.lastFrame, 514)
        XCTAssertEqual(summary.trackSeconds[f.tracks[0].id] ?? 0, 514.0 / 48_000, accuracy: 1e-10,
                       "confirmed output missing from SQLite")
        XCTAssertTrue(r.owner.terminalDrained)
        let leases = await r.owner.media.liveLeases
        XCTAssertEqual(leases, 0)
    }

    func testSixCodecsBoundaryHistoryAndSQLiteAgree() async throws {
        let f = try fixture(codecs: true); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f)
        let expected = (0..<2).map { channel in f.samples.flatMap { $0[channel] } }
        var offset = 0
        while offset < expected[0].count {
            let output = try await step(r)
            for channel in 0..<2 {
                XCTAssertEqual(Array(output[channel].prefix(min(257, expected[channel].count - offset))),
                               Array(expected[channel].dropFirst(offset).prefix(257)))
            }
            offset += 257
        }
        try await r.owner.close()
        let summary = try await r.store.summary()
        for index in f.tracks.indices {
            XCTAssertEqual(summary.trackSeconds[f.tracks[index].id] ?? 0, Double(f.samples[index][0].count) / 48_000, accuracy: 1e-10)
        }
        XCTAssertEqual(r.owner.coordinator.transport.boundaryCommits, 5)
        print("KLANG_LIFECYCLE_PCM fixtures=6 channels=2 error=0")
    }

    func testPauseSeekResumeAndLateRetryPersistOnlyConfirmedSource() async throws {
        let f = try fixture(count: 1, frames: 40_000); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f)
        _ = try await step(r); _ = try await step(r)
        try r.owner.request(.pause, at: 0) // Known Late must register its next actual attempt.
        try await settle(r)
        XCTAssertEqual(r.owner.coordinator.phase, .paused)
        XCTAssertGreaterThan(r.owner.coordinator.transport.retries, 0)
        let before = try XCTUnwrap(r.owner.applied).checkpoint.frame
        for _ in 0..<3 { _ = try r.host.render(); try await r.owner.service() }
        XCTAssertEqual(r.owner.applied?.checkpoint.frame, before)
        try r.owner.request(.seek(2_000), at: r.owner.coordinator.transport.snapshot.output, resume: false)
        try await settle(r)
        XCTAssertEqual(r.owner.applied?.checkpoint.frame, 2_000)
        try r.owner.request(.resume)
        try await settle(r)
        _ = try await step(r)
        let after = try XCTUnwrap(r.owner.applied).checkpoint.frame
        try await r.owner.close()
        let summary = try await r.store.summary()
        XCTAssertEqual(summary.totalSeconds, Double(before + after - 2_000) / 48_000, accuracy: 1e-10)
    }

    func testCurrentDeletionWaitsForExactTerminalCommitAndRetries() async throws {
        let f = try fixture(count: 2); defer { try? FileManager.default.removeItem(at: f.root) }
        var settings = LibrarySettings(); settings.favorites = Set(f.tracks.map { $0.id })
        settings.lists = [.init(name: "Keep", songs: f.tracks.map { $0.id })]; try settings.write(to: f.root)
        let r = try await rig(f, attempts: 1)
        _ = try await step(r); _ = try await step(r)
        let applied = try XCTUnwrap(r.owner.applied)
        let failed = try await r.owner.remove(f.tracks[0].id, historyFault: .beforeCommit)
        XCTAssertFalse(failed.completed, "deletion advanced without terminal commit")
        XCTAssertEqual(failed.intent?.stage, .requested, "deletion advanced without terminal commit")
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.tracks[0].file(in: f.root).path), "deletion advanced without terminal commit")
        XCTAssertFalse(r.owner.terminalDrained, "deletion advanced without terminal commit")
        let leases = await r.owner.media.liveLeases
        XCTAssertEqual(leases, 0); XCTAssertEqual(r.owner.coordinator.phase, .stopped)
        let retry = try await r.owner.remove(f.tracks[0].id)
        XCTAssertTrue(retry.completed); XCTAssertEqual(retry.intent?.id, failed.intent?.id)
        let progress = try await r.store.progress(applied.checkpoint.domain.passID)
        XCTAssertNil(progress)
        let saved = try LibrarySettings.read(from: f.root)
        XCTAssertFalse(saved.favorites.contains(f.tracks[0].id)); XCTAssertTrue(saved.favorites.contains(f.tracks[1].id))
        XCTAssertEqual(saved.lists.first?.songs, [f.tracks[1].id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.tracks[1].file(in: f.root).path))
    }

    func testUnknownTerminalCommitRequiresReceiptRetryWithoutDuplicateTime() async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f, attempts: 1)
        _ = try await step(r)
        try await r.owner.close(fault: .afterCommit)
        XCTAssertFalse(r.owner.terminalDrained)
        let first = try await r.store.summary()
        XCTAssertEqual(first.totalSeconds, 257.0 / 48_000, accuracy: 1e-10)
        try await r.owner.close()
        let retried = try await r.store.summary()
        XCTAssertTrue(r.owner.terminalDrained)
        XCTAssertEqual(retried.totalSeconds, first.totalSeconds, accuracy: 1e-10)
        XCTAssertEqual(retried.gaps.count, first.gaps.count)
    }

    func testUnrelatedRemovalKeepsPlaybackAndItsHistory() async throws {
        let f = try fixture(count: 2); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f, queueCount: 1)
        _ = try await step(r)
        let removed = try await r.owner.remove(f.tracks[1].id)
        XCTAssertTrue(removed.completed); XCTAssertEqual(r.owner.coordinator.phase, .playing)
        _ = try await step(r)
        try await r.owner.close()
        let summary = try await r.store.summary()
        XCTAssertEqual(summary.totalSeconds, 514.0 / 48_000, accuracy: 1e-10)
    }

    private func suspendedDeletion(_ step: RefillDecoder.Step) async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let gate = LifecycleGate(step)
        let r = try await rig(f, beforeReply: { await gate.hold($0) })
        let pump = Task { try await r.owner.pump() }
        try await gate.wait()
        let remove = Task { try await r.owner.remove(f.tracks[0].id) }
        for _ in 0..<1_000 {
            if r.owner.coordinator.phase == .stopping { break }
            await Task.yield()
        }
        XCTAssertEqual(r.owner.coordinator.phase, .stopping)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.tracks[0].file(in: f.root).path))
        await gate.resume()
        try await pump.value
        let report = try await remove.value
        XCTAssertTrue(report.completed); XCTAssertEqual(r.owner.coordinator.suppliedPackets, 0)
        let leases = await r.owner.media.liveLeases
        XCTAssertEqual(leases, 0)
    }
    func testDeletionDuringSuspendedOpenJoinsReaderBeforeStaging() async throws { try await suspendedDeletion(.open) }
    func testDeletionDuringSuspendedReadDiscardsCopiedPacket() async throws { try await suspendedDeletion(.read) }

    func testRestoreUsesSQLiteDomainAndLeaseWithoutSourceZeroPublication() async throws {
        let f = try fixture(count: 1, frames: 20_000); defer { try? FileManager.default.removeItem(at: f.root) }
        let old = try await rig(f)
        _ = try await step(old); _ = try await step(old)
        try await old.owner.close()
        let cursor = try XCTUnwrap(old.owner.applied)
        let track = f.tracks[0]
        let restored = try await ConfirmedHistoryDelivery.restore(store: old.store, domain: cursor.checkpoint.domain,
            track: .init(id: track.id, title: track.title, artist: track.artist, album: track.album))
        let saved = try XCTUnwrap(restored)
        let next = try await rig(f, libraryID: old.libraryID, restored: saved)
        try await next.owner.pump()
        XCTAssertEqual(next.owner.coordinator.suppliedPackets, 0)
        XCTAssertEqual(next.owner.coordinator.phase, .invalidating)
        let silence = try next.host.render()
        XCTAssertTrue(silence.flatMap { $0 }.allSatisfy { $0 == 0 })
        try await next.owner.service()
        try await settle(next)
        let start = try XCTUnwrap(next.owner.applied).checkpoint.frame
        let output = try await step(next)
        for channel in 0..<2 {
            XCTAssertEqual(output[channel], Array(f.samples[0][channel].dropFirst(Int(start)).prefix(257)))
        }
        XCTAssertEqual(next.owner.applied?.checkpoint.domain, saved.checkpoint.domain)
        XCTAssertNotEqual(next.owner.applied?.timelineID, cursor.timelineID)
        try await next.owner.close()
        let summary = try await next.store.summary()
        XCTAssertTrue(summary.gaps.contains(where: { $0.reason == "restartUnconfirmedTail" }))
    }

    func testReopenBlocksEveryUnfinishedDeletionAndPreservesOperation() async throws {
        for stage in MediaDeletionIntent.Stage.allCases {
            let f = try fixture(count: 1)
            do {
                let old = try await rig(f)
                _ = try await step(old)
                let failed = try await old.owner.remove(f.tracks[0].id, fault: .afterCommit(stage))
                XCTAssertFalse(failed.completed)
                try await old.owner.close()
                let reopened = try StagedMediaDeletion(root: f.root, store: old.store, removeSettings: { _ in })
                let pending = try await reopened.open()
                if stage != .complete { XCTAssertEqual(pending.first?.id, failed.intent?.id) }
                do { _ = try await reopened.acquire(f.tracks[0].id); XCTFail("unfinished deletion admitted reader") } catch {}
                let done = try await reopened.remove(f.tracks[0].id, fence: { _ in })
                XCTAssertTrue(done.completed); XCTAssertEqual(done.intent?.id, failed.intent?.id)
            } catch { try? FileManager.default.removeItem(at: f.root); throw error }
            try FileManager.default.removeItem(at: f.root)
        }
    }

    func testFiveSecondCadenceBackpressureRetainsTerminalUntilDurable() async throws {
        let f = try fixture(count: 1, frames: 300_000); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f, capacity: 1, attempts: 1)
        for _ in 0..<940 { _ = try await step(r, fault: .beforeCommit) }
        XCTAssertNil(r.owner.durable)
        let cursor = try XCTUnwrap(r.owner.applied)
        XCTAssertGreaterThan(cursor.checkpoint.frame, 240_000)
        try r.owner.request(.pause, at: r.owner.coordinator.transport.snapshot.output)
        _ = try r.host.render(); try await r.owner.service(fault: .beforeCommit)
        try await r.owner.close(fault: .beforeCommit)
        XCTAssertFalse(r.owner.terminalDrained)
        XCTAssertGreaterThan(r.owner.stagedCheckpoints, 0)
        try await r.owner.close()
        XCTAssertTrue(r.owner.terminalDrained)
        XCTAssertEqual(r.owner.durable?.cursor.checkpoint.frame, cursor.checkpoint.frame)
        let summary = try await r.store.summary()
        XCTAssertEqual(summary.totalSeconds, Double(cursor.checkpoint.frame) / 48_000, accuracy: 1e-10)
        XCTAssertTrue(summary.gaps.contains(where: { $0.reason == "bufferOverflow" }))
    }

    func testFailedGraphDoesNotInventSourceTailAndDeletionCanFenceIt() async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f)
        _ = try await step(r)
        let cursor = try XCTUnwrap(r.owner.applied)
        // A callback/graph failure has no output-return receipt for a new tail.
        KlangRealtimeRequestStop(r.host.bridge)
        r.owner.coordinator.stop(reason: "injected host failure")
        try await r.owner.service()
        XCTAssertEqual(r.owner.coordinator.phase, .stopped)
        let summary = try await r.store.summary()
        XCTAssertEqual(summary.totalSeconds, Double(cursor.checkpoint.frame) / 48_000, accuracy: 1e-10)
        let progress = try await r.store.progress(cursor.checkpoint.domain.passID)
        XCTAssertEqual(progress?.lastKind, .failed)
        let removed = try await r.owner.remove(f.tracks[0].id)
        XCTAssertTrue(removed.completed)
    }

    func testChangedMediaRestoreFailsBeforeAnyPCMAndReleasesPermit() async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let old = try await rig(f)
        _ = try await step(old); try await old.owner.close()
        let cursor = try XCTUnwrap(old.owner.applied), track = f.tracks[0]
        let restored = try await ConfirmedHistoryDelivery.restore(store: old.store, domain: cursor.checkpoint.domain,
            track: .init(id: track.id, title: track.title, artist: track.artist, album: track.album))
        var bytes = try Data(contentsOf: track.file(in: f.root))
        bytes[bytes.count - 32] ^= 1
        try bytes.write(to: track.file(in: f.root))
        let next = try await rig(f, libraryID: old.libraryID, restored: try XCTUnwrap(restored))
        do { try await next.owner.pump(); XCTFail("changed-media restore admitted PCM") } catch {}
        XCTAssertEqual(next.owner.coordinator.suppliedPackets, 0)
        XCTAssertEqual(next.owner.coordinator.phase, .stopped)
        let leases = await next.owner.media.liveLeases
        XCTAssertEqual(leases, 0)
    }

    func testStartupRequestRejectsBeforePublicationWithoutStoppingEpoch() async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f)
        do { try r.owner.request(.pause, at: 0); XCTFail("startup command silently stopped epoch") } catch {}
        XCTAssertEqual(r.owner.coordinator.transport.phase, .running, "startup command silently stopped epoch")
        XCTAssertEqual(r.owner.coordinator.phase, .starting)
        try await r.owner.close()
    }

    func testRequestDuringInitialOpenRejectsWithoutInvalidatingDecoder() async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let gate = LifecycleGate(.open)
        let r = try await rig(f, beforeReply: { await gate.hold($0) })
        let pump = Task { try await r.owner.pump() }
        try await gate.wait()
        do { try r.owner.request(.pause, at: 0); XCTFail("startup command silently stopped epoch") } catch {}
        await gate.resume()
        try await pump.value
        XCTAssertEqual(r.owner.coordinator.transport.phase, .running, "startup command silently stopped epoch")
        XCTAssertEqual(r.owner.coordinator.phase, .playing)
        try await r.owner.close()
    }

    func testManualSkipAndSilentEditPersistExactConfirmedFrames() async throws {
        let f = try fixture(count: 2, frames: 5_000); defer { try? FileManager.default.removeItem(at: f.root) }
        let r = try await rig(f)
        _ = try await step(r); _ = try await step(r)
        let old = try XCTUnwrap(r.owner.applied)
        XCTAssertNotNil(r.owner.coordinator.transport.snapshot.incoming)
        try r.owner.request(.advance(.next), at: r.owner.coordinator.transport.snapshot.output)
        var oldEnd = old.checkpoint.frame
        var newEnd: Int64 = 0
        // One-frame outputs make the exact outgoing tail independently observable
        // from numeric confirmations even when the boundary shares a receipt.
        for _ in 0..<1_100 {
            try await r.owner.pump()
            let before = r.owner.coordinator.transport.snapshot
            let output = try r.host.render(1)
            try await r.owner.service()
            let after = r.owner.coordinator.transport.snapshot
            let heard = before.active == after.active ? after.source - before.source : after.source
            XCTAssertTrue(heard == 0 || heard == 1)
            let index = r.owner.coordinator.snapshot.context.currentID == f.tracks[0].id ? 0 : 1
            if index == 0 { oldEnd = after.source } else { newEnd = after.source }
            if heard == 1 {
                for channel in 0..<2 {
                    XCTAssertEqual(output[channel][0], f.samples[index][channel][Int(after.source - 1)])
                }
            }
            if newEnd >= 32 { break }
        }
        XCTAssertGreaterThanOrEqual(newEnd, 32)
        XCTAssertEqual(r.owner.coordinator.transport.boundaryCommits, 1)
        let current = try XCTUnwrap(r.owner.applied)
        try r.owner.request(.repeatMode(.one), at: r.owner.coordinator.transport.snapshot.output)
        _ = try r.host.render(1); try await r.owner.service()
        let checkpoint = try await r.store.progress(current.checkpoint.domain.passID)
        XCTAssertEqual(checkpoint?.lastKind, .checkpoint, "silent invalidate invented a pause")
        try await settle(r)
        let final = try XCTUnwrap(r.owner.applied)
        try await r.owner.close()
        let summary = try await r.store.summary()
        let previous = try await r.store.progress(old.checkpoint.domain.passID)
        XCTAssertEqual(previous?.lastKind, .skipped)
        XCTAssertEqual(summary.trackSeconds[f.tracks[0].id] ?? 0, Double(oldEnd) / 48_000, accuracy: 1e-10)
        XCTAssertEqual(summary.trackSeconds[f.tracks[1].id] ?? 0, Double(final.checkpoint.frame) / 48_000, accuracy: 1e-10)
    }
}
