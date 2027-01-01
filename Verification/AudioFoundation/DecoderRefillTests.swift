import AVFAudio
import Foundation
import XCTest

private final class RefillHost {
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

private actor RefillGate {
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
final class DecoderRefillTests: XCTestCase {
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
                let id = String(repeating: "0", count: 62) + String(index + 10, radix: 16)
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
    private func coordinator(_ host: RefillHost, _ f: LibraryFixture,
        sleep: RealtimeQueueOwner.Reducer.SleepPolicy = .off,
        repeatMode: RealtimeQueueOwner.Reducer.RepeatMode = .off,
        decoder: RefillDecoder = RefillDecoder()) throws -> DecoderRefillCoordinator {
        var queue = PlayQueue(); queue.order = f.tracks.map { $0.id }; queue.source = .snapshot(queue.order)
        return try DecoderRefillCoordinator(bridge: host.bridge, queue: queue,
            context: .init(currentID: f.tracks[0].id, repeatMode: repeatMode, sleep: sleep),
            tracks: f.tracks, root: f.root, outputAnchor: anchor, decoder: decoder)
    }
    private func stop(_ c: DecoderRefillCoordinator, _ host: RefillHost) async throws {
        c.stop(); try await c.confirmGraphStopped(host.detachAndStop())
        XCTAssertEqual(c.phase, .stopped)
    }
    private func settle(_ c: DecoderRefillCoordinator, _ host: RefillHost) async throws {
        for _ in 0..<20 {
            try await c.pump()
            _ = try host.render(); c.service()
            if c.phase == .playing && !c.transport.snapshot.playing { XCTFail("inconsistent playing"); return }
            if c.phase == .playing { return }
        }
        XCTFail("coordinator failed to settle")
    }

    func testActualIOSModelsAndMixedCodecQueueMatchBothChannels() async throws {
        let f = try fixture(codecs: true); defer { try? FileManager.default.removeItem(at: f.root) }
        var settings = LibrarySettings(); settings.favorites = [f.tracks[0].id]
        settings.lists = [.init(name: "Synthetic", songs: f.tracks.map { $0.id })]
        try settings.write(to: f.root)
        let saved = try LibrarySettings.read(from: f.root)
        XCTAssertEqual(CollectionFilter.favorites.songs(in: f.tracks, settings: saved), [f.tracks[0]])
        XCTAssertEqual(CollectionFilter.album(AlbumID(f.tracks[0]), nil).songs(in: f.tracks, settings: saved).count, 6)
        XCTAssertEqual(CollectionFilter.playlist(try XCTUnwrap(saved.lists.first).id).songs(in: f.tracks, settings: saved).count, 6)
        XCTAssertEqual(try JSONDecoder().decode([Track].self, from: JSONEncoder().encode(f.tracks)), f.tracks)
        let host = try RefillHost(), c = try coordinator(host, f)
        let expected = (0..<2).map { channel in f.samples.flatMap { $0[channel] } }
        var cursor = 0, error: Float = 0
        while cursor < expected[0].count {
            try await c.pump()
            let output = try host.render(); c.service()
            for channel in 0..<2 {
                for index in 0..<min(257, expected[channel].count - cursor) {
                    error = max(error, abs(output[channel][index] - expected[channel][cursor + index]))
                }
            }
            cursor += 257
            XCTAssertEqual(c.transport.phase, .running)
        }
        XCTAssertEqual(error, 0, "mixed codec PCM mismatch")
        XCTAssertEqual(c.snapshot.context.currentID, f.tracks.last?.id)
        XCTAssertEqual(c.transport.boundaryCommits, 5)
        print("KLANG_REFILL_PCM fixtures=6 channels=2 frames=" + String(expected[0].count) + " error=" + String(error))
        try await stop(c, host)
    }

    func testFullRetainsExactPacketWithoutSkippingOrDuplication() async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack)
        try await c.pump(); let position = c.supplyPosition
        for _ in 0..<7 { try await c.pump() }
        XCTAssertEqual(c.supplyPosition, position, "Full lost canonical PCM")
        XCTAssertGreaterThan(c.fullRetries, 0)
        var cursor = 0
        do {
            while cursor < f.samples[0][0].count {
                let output = try host.render(); c.service()
                for channel in 0..<2 {
                    XCTAssertEqual(Array(output[channel].prefix(min(257, f.samples[0][channel].count - cursor))),
                        Array(f.samples[0][channel].dropFirst(cursor).prefix(257)), "Full lost canonical PCM")
                }
                cursor += 257
                if cursor < f.samples[0][0].count { try await c.pump() }
            }
        } catch { XCTFail("Full lost canonical PCM: " + String(describing: error)) }
        try await stop(c, host)
    }

    func testSeekRefillsConfirmedPositionAndGenerationBeforeResume() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack)
        try await c.pump(); _ = try host.render(); c.service()
        let old = c.transport.snapshot, source: Int64 = 1731
        let domain = c.activeDomain
        try c.request(.seek(source), at: old.output + 73)
        do { try c.request(.seek(2)); XCTFail("overlapping seek accepted") } catch DecoderRefillCoordinator.Failure.busy {}
        let output = try host.render(); c.service()
        XCTAssertEqual(Array(output[0].prefix(73)), Array(f.samples[0][0].dropFirst(Int(old.source)).prefix(73)))
        XCTAssertTrue(output[0].dropFirst(73).allSatisfy { $0 == 0 })
        XCTAssertEqual(c.transport.snapshot.source, source)
        XCTAssertEqual(c.transport.snapshot.generation, 2)
        XCTAssertFalse(c.transport.snapshot.playing)
        try await c.pump(); XCTAssertEqual(c.phase, .resuming)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(c.supplyPosition), source + 257)
        XCTAssertEqual(c.activeDomain, domain, "refill changed an existing pass domain")
        _ = try host.render(); c.service()
        let resumed = try host.render(); c.service()
        XCTAssertEqual(c.phase, .playing)
        for channel in 0..<2 {
            XCTAssertEqual(resumed[channel], Array(f.samples[0][channel].dropFirst(Int(source)).prefix(257)))
        }
        XCTAssertEqual(c.snapshot.context.sleep, .endOfTrack)
        try await stop(c, host)
    }

    func testManualSkipSelectsAfterOrderedBoundaryAndResumeACK() async throws {
        let f = try fixture(frames: 529); defer { try? FileManager.default.removeItem(at: f.root) }
        for direction: RealtimeQueueOwner.Reducer.Advance in [.next, .previous] {
            for delta in [-1, 0, 1] {
                let host = try RefillHost(), c = try coordinator(host, f)
                try await c.pump()
                _ = try host.render(); c.service(); try await c.pump()
                _ = try host.render(); c.service(); try await c.pump()
                XCTAssertEqual(c.transport.snapshot.output, 514)
                try c.request(.advance(direction), at: Int64(529 + delta))
                _ = try host.render(); c.service()
                let current = delta > 0 ? 1 : 0
                XCTAssertEqual(c.snapshot.context.currentID, f.tracks[current].id)
                try await settle(c, host)
                let target = direction == .next ? (current + 1) % 3 : (current + 2) % 3
                for _ in 0..<12 {
                    try await c.pump(); _ = try host.render(); c.service()
                    if c.snapshot.context.currentID == f.tracks[target].id { break }
                }
                XCTAssertEqual(c.snapshot.context.currentID, f.tracks[target].id, "manual selected stale current or waited for old EOF")
                try await stop(c, host)
            }
        }
    }

    func testLateOpenCompletionCannotChangeAcceptedCommand() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let gate = RefillGate(.open, occurrence: 2)
        let decoder = RefillDecoder(beforeReply: { await gate.hold($0) })
        let host = try RefillHost(), c = try coordinator(host, f, decoder: decoder)
        let pending = Task { try await c.pump() }
        try await gate.wait()
        try c.request(.pause, at: 0)
        await gate.resume()
        do { try await pending.value } catch { XCTFail("stale completion changed accepted command: " + String(describing: error)) }
        XCTAssertEqual(c.phase, .invalidating, "stale completion changed accepted command")
        XCTAssertEqual(c.transport.phase, .running, "stale completion changed accepted command")
        XCTAssertEqual(c.snapshot.context.currentID, f.tracks[0].id)
        _ = try host.render(); c.service(); XCTAssertEqual(c.phase, .paused)
        try c.request(.resume); try await settle(c, host)
        let readers = await decoder.readerCount; XCTAssertLessThanOrEqual(readers, 2)
        try await stop(c, host)
        let closed = await decoder.readerCount; XCTAssertEqual(closed, 0)
    }

    func testLateReadAfterInvalidateACKPublishesNoPCM() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let gate = RefillGate(.read)
        let decoder = RefillDecoder(beforeReply: { await gate.hold($0) })
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack, decoder: decoder)
        let pending = Task { try await c.pump() }
        try await gate.wait(); try c.request(.pause, at: 0)
        _ = try host.render(); c.service()
        await gate.resume()
        do { try await pending.value } catch { XCTFail("stale completion changed accepted command: " + String(describing: error)) }
        XCTAssertEqual(c.phase, .paused, "stale completion changed accepted command")
        XCTAssertEqual(c.pendingPCM, 0, "stale completion published PCM")
        XCTAssertEqual(c.transport.snapshot.source, 0)
        try await stop(c, host)
    }

    func testCancellationInsideConverterInputReleasesReader() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let decoder = RefillDecoder(check: { work in
            if case .input = work {
                withUnsafeCurrentTask { $0?.cancel() }
                try Task.checkCancellation()
            }
        })
        let id = UUID(), url = f.tracks[0].file(in: f.root)
        let work = Task { @concurrent in try await decoder.execute(.open(id, url, 48_000, 0, 257)) }
        do { _ = try await work.value; XCTFail("converter input ignored task cancellation") }
        catch { XCTAssertTrue(error is CancellationError, String(describing: error)) }
        let readers = await decoder.readerCount; XCTAssertEqual(readers, 0)
    }

    func testCandidateFailureDoesNotCommitOrRetryForever() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        try FileManager.default.removeItem(at: f.tracks[1].file(in: f.root))
        let host = try RefillHost(), c = try coordinator(host, f)
        try await c.pump()
        XCTAssertEqual(c.notice, "candidate decoder failed")
        for _ in 0..<5 { _ = try host.render(); c.service(); try await c.pump() }
        XCTAssertEqual(c.snapshot.context.currentID, f.tracks[0].id)
        XCTAssertEqual(c.transport.boundaryCommits, 0)
        XCTAssertFalse(c.hasIncoming)
        try await stop(c, host)
    }

    func testDecodedEOFDoesNotConsumeSleepBeforeConfirmedTail() async throws {
        let f = try fixture(count: 1, frames: 529); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack)
        try await c.pump()
        XCTAssertTrue(c.decoderEOF)
        XCTAssertEqual(c.transport.snapshot.source, 0)
        XCTAssertEqual(c.snapshot.context.sleep, .endOfTrack)
        _ = try host.render(); c.service(); try await c.pump()
        XCTAssertEqual(c.snapshot.context.sleep, .endOfTrack)
        _ = try host.render(); c.service(); try await c.pump()
        _ = try host.render(); c.service(); try await c.pump()
        for _ in 0..<3 { _ = try host.render(); c.service() }
        XCTAssertEqual(c.phase, .paused)
        XCTAssertEqual(c.transport.snapshot.source, 529)
        XCTAssertEqual(c.snapshot.context.sleep, .off)
        try await stop(c, host)
    }

    func testQueueEditsRefillAndPreserveActualMetadataAndSleep() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack)
        try await c.pump(); _ = try host.render(); c.service()
        let edits: [RealtimeQueueOwner.Edit] = [.playNext(f.tracks[2].id), .shuffle(true, f.tracks), .repeatMode(.all)]
        for edit in edits {
            try c.request(edit, at: c.transport.snapshot.output)
            _ = try host.render(); c.service(); try await settle(c, host)
            XCTAssertEqual(c.snapshot.context.sleep, .endOfTrack)
        }
        var saved = LibrarySettings(); saved.shuffle = true; saved.loop = .all
        let roundtrip = try JSONDecoder().decode(PlayQueue.self, from: JSONEncoder().encode(c.snapshot.queue))
        XCTAssertEqual(roundtrip.source, c.snapshot.queue.source)
        XCTAssertEqual(roundtrip.upcoming(after: c.snapshot.context.currentID, settings: saved), c.snapshot.queue.upcoming(after: c.snapshot.context.currentID, settings: saved))
        XCTAssertTrue(c.snapshot.context.shuffle)
        XCTAssertEqual(c.snapshot.context.repeatMode, .all)
        try await stop(c, host)
    }

    func testStopWhileReadSuspendedRetiresAllReaders() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let gate = RefillGate(.read), decoder = RefillDecoder(beforeReply: { await gate.hold($0) })
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack, decoder: decoder)
        let pending = Task { try await c.pump() }
        try await gate.wait(); c.stop(); await gate.resume()
        try await pending.value
        try await c.confirmGraphStopped(host.detachAndStop())
        XCTAssertEqual(c.phase, .stopped)
        let readers = await decoder.readerCount; XCTAssertEqual(readers, 0)
        XCTAssertEqual(c.transport.snapshot.source, 0)
    }

    func testRepeatedSeeksKeepDomainAndRejectOldSupplyAcrossGenerations() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack)
        try await c.pump(); _ = try host.render(); c.service()
        let domain = try XCTUnwrap(c.activeDomain)
        for (index, source) in [17, 1501, 0, 3881, 257].enumerated() {
            try c.request(.seek(Int64(source)), at: c.transport.snapshot.output)
            _ = try host.render(); c.service()
            XCTAssertEqual(c.transport.snapshot.source, Int64(source))
            try await c.pump()
            XCTAssertEqual(c.activeDomain, domain)
            _ = try host.render(); c.service()
            let resumed = try host.render(); c.service()
            let count = min(257, f.samples[0][0].count - source)
            for channel in 0..<2 {
                XCTAssertEqual(Array(resumed[channel].prefix(count)), Array(f.samples[0][channel].dropFirst(source).prefix(count)))
                XCTAssertTrue(resumed[channel].dropFirst(count).allSatisfy { $0 == 0 })
            }
            XCTAssertEqual(c.transport.snapshot.generation, UInt64(index + 2))
        }
        try await stop(c, host)
    }

    func testRepeatOneCreatesFreshPassAndRepeatedResumeKeepsArmedPlan() async throws {
        let f = try fixture(count: 1, frames: 529); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, repeatMode: .one)
        try await c.pump()
        let firstDomain = c.activeDomain
        _ = try host.render(); c.service()
        _ = try host.render(); c.service()
        try c.request(.resume, at: c.transport.snapshot.output)
        let expected = f.samples[0]
        var cursor = 514
        while c.transport.boundaryCommits < 2 {
            try await c.pump()
            let output = try host.render(); c.service()
            for channel in 0..<2 {
                for offset in 0..<257 {
                    XCTAssertEqual(output[channel][offset], expected[channel][(cursor + offset) % 529])
                }
            }
            cursor += 257
            if cursor > 4_000 { XCTFail("repeat pass did not commit"); break }
        }
        XCTAssertNotEqual(c.activeDomain?.passID, firstDomain?.passID)
        XCTAssertEqual(c.activeDomain?.mediaSHA256, firstDomain?.mediaSHA256)
        XCTAssertEqual(c.snapshot.context.currentID, f.tracks[0].id)
        try await stop(c, host)
    }

    func testChangedMediaDuringRefillFailsClosedWithoutAdoptingNewDomain() async throws {
        let f = try fixture(count: 1); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack)
        try await c.pump(); _ = try host.render(); c.service()
        try c.request(.seek(17), at: c.transport.snapshot.output)
        _ = try host.render(); c.service()
        let file = f.tracks[0].file(in: f.root)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd(); try handle.write(contentsOf: Data([0, 1, 2, 3])); try handle.close()
        do { try await c.pump(); XCTFail("refill adopted changed media") } catch {}
        XCTAssertEqual(c.phase, .stopping)
        XCTAssertEqual(c.transport.snapshot.source, 17)
        XCTAssertEqual(c.transport.snapshot.generation, 2)
        XCTAssertEqual(c.pendingPCM, 0)
        try await stop(c, host)
    }

    func testPausedPumpReleasesReadersAndPrematureFinishIsRejected() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let decoder = RefillDecoder(), host = try RefillHost()
        let c = try coordinator(host, f, sleep: .endOfTrack, decoder: decoder)
        try await c.pump()
        do { try c.request(.finishCurrent); XCTFail("premature EOF consumed sleep") }
        catch DecoderRefillCoordinator.Failure.invalid {}
        XCTAssertEqual(c.snapshot.context.sleep, .endOfTrack)
        try c.request(.pause, at: 0); _ = try host.render(); c.service()
        try await c.pump()
        let readers = await decoder.readerCount; XCTAssertEqual(readers, 0)
        XCTAssertEqual(c.phase, .paused)
        try await stop(c, host)
    }

    func testUnknownCommandOutcomeStopsWithoutResumingOrCreditingSilence() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack)
        try await c.pump()
        try c.request(.pause, at: 0)
        c.service(now: ContinuousClock.now.advanced(by: .seconds(2)))
        XCTAssertEqual(c.phase, .stopping)
        XCTAssertEqual(c.transport.snapshot.source, 0)
        do { try await c.pump(); XCTFail("closed epoch admitted decoder work") } catch DecoderRefillCoordinator.Failure.closed {}
        try await stop(c, host)
    }

    func testResumeDuringCandidatePreparationIsIdempotent() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let gate = RefillGate(.open, occurrence: 2)
        let decoder = RefillDecoder(beforeReply: { await gate.hold($0) })
        let host = try RefillHost(), c = try coordinator(host, f, decoder: decoder)
        let pending = Task { try await c.pump() }
        try await gate.wait()
        try c.request(.resume, at: 0)
        await gate.resume()
        do { try await pending.value }
        catch { XCTFail("repeated Resume closed preparing epoch: " + String(describing: error)) }
        XCTAssertEqual(c.transport.phase, .running, "repeated Resume closed preparing epoch")
        XCTAssertEqual(c.phase, .playing, "repeated Resume closed preparing epoch")
        XCTAssertEqual(c.snapshot.context.currentID, f.tracks[0].id)
        try await stop(c, host)
    }

    func testPausedSeekUsesRetainedPassWithoutImplicitResume() async throws {
        let f = try fixture(); defer { try? FileManager.default.removeItem(at: f.root) }
        let host = try RefillHost(), c = try coordinator(host, f, sleep: .endOfTrack)
        try await c.pump()
        let domain = c.activeDomain
        try c.request(.pause, at: 0); _ = try host.render(); c.service()
        try await c.pump()
        XCTAssertEqual(c.phase, .paused)
        do { try c.request(.seek(17), at: c.transport.snapshot.output, resume: false) }
        catch {
            XCTFail("paused seek lost retained domain: " + String(describing: error))
            try await stop(c, host); return
        }
        _ = try host.render(); c.service(); try await c.pump()
        XCTAssertEqual(c.phase, .paused)
        XCTAssertFalse(c.transport.snapshot.playing)
        XCTAssertEqual(c.transport.snapshot.source, 17)
        XCTAssertEqual(c.transport.snapshot.generation, 3)
        try c.request(.resume); try await settle(c, host)
        XCTAssertEqual(c.activeDomain, domain)
        XCTAssertEqual(c.snapshot.context.sleep, .endOfTrack)
        try await stop(c, host)
    }
}
