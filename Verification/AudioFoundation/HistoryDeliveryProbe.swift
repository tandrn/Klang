import AVFAudio
import Foundation

private func historyRequire(_ condition: Bool, _ message: String) throws {
    if !condition { throw EngineProbeFailure.check(message) }
}

@MainActor
private final class DeliveryFixture {
    let store: HistoryStore
    let recorder: HistoryRecorder
    let owner: ConfirmedHistoryDelivery
    let harness: FenceHarness
    let binding: ConfirmedHistoryDelivery.Binding
    let library: UUID
    let url: URL
    static let utc = Date(timeIntervalSince1970: 1_800_000_000)

    init(root: URL, frames: Int64, rate: UInt32 = 48_000, epoch: UInt64 = 1,
         capacity: Int = 8, attempts: Int = 3, migrate: Bool = true, eventCapacity: UInt32 = 256) async throws {
        library = UUID(); url = root.appending(path: UUID().uuidString + ".sqlite")
        store = try HistoryStore(url: url, libraryID: library, mode: .create)
        if migrate { try await store.migrateLegacy([], migrationID: UUID(), coverageStart: Self.utc) }
        recorder = HistoryRecorder(store: store, capacity: capacity, attemptsPerDrain: attempts)
        let domain = try PassFrameDomain(passID: UUID(), mediaSHA256: String(repeating: "a", count: 64),
                                         sampleRate: rate, frameCount: frames)
        binding = .init(token: 1, domain: domain,
                        track: .init(id: UUID().uuidString, title: "Fixture", artist: "Test", album: "Synthetic"), frame: 0)
        owner = try ConfirmedHistoryDelivery(recorder: recorder, epoch: epoch, initial: binding, utc: Self.utc)
        harness = try FenceHarness(rate: Double(rate), epoch: epoch, capacity: eventCapacity)
    }

    func feed(_ frames: Int, start: Int64, generation: UInt64 = 1, gain: Float = 1,
              fault: HistoryStore.CommitFault = .none) async throws {
        var offset = 0
        while offset < frames {
            let block = min(997, frames - offset)
            try harness.constant(token: 1, generation: generation, start: UInt64(start + Int64(offset)),
                                 frames: block, value: 0.125, gain: gain)
            var remaining = block
            while remaining > 0 {
                let count = min(257, remaining)
                try await owner.consume(harness.renderConfirmed(AVAudioFrameCount(count)), fault: fault)
                remaining -= count
            }
            offset += block
        }
    }
}

@MainActor
func historyCadence(_ fixture: Fixture, root: URL, rate: UInt32, chunk: AVAudioFrameCount) async throws -> String {
    let prepared = try PreparedPass.prepare(url: fixture.url, rate: rate)
    let binding = ConfirmedHistoryDelivery.Binding(token: 1, domain: prepared.domain,
        track: .init(id: "cadence", title: "PCM silence retained", artist: "Test", album: "Synthetic"), frame: 0)
    let url = root.appending(path: UUID().uuidString + ".sqlite")
    let store = try HistoryStore(url: url, libraryID: UUID(), mode: .create)
    try await store.migrateLegacy([], migrationID: UUID(), coverageStart: DeliveryFixture.utc)
    let recorder = HistoryRecorder(store: store)
    let owner = try ConfirmedHistoryDelivery(recorder: recorder, epoch: 1, initial: binding, utc: DeliveryFixture.utc)
    let h = try FenceHarness(rate: Double(rate))
    let reader = try PassPCMReader(prepared: prepared, checkpoint: PassCheckpoint(domain: prepared.domain, frame: 0), chunk: chunk)
    var observedDeadline = false
    while let block = try reader.next() {
        guard let data = block.buffer.floatChannelData else { throw EngineProbeFailure.check("cadence PCM") }
        try historyRequire(KlangFenceEnqueue(h.bridge, data[0] + block.offset, data[1] + block.offset,
            UInt32(block.count), 1, 1, UInt64(block.sourceRange.lowerBound), 1), "cadence enqueue")
        var remaining = block.count
        while remaining > 0 {
            let count = min(257, remaining)
            let receipt = try h.renderConfirmed(AVAudioFrameCount(count))
            try await owner.consume(receipt)
            let applied = try owner.applied.checkpoint.frame
            if applied < Int64(rate) * 5 { try historyRequire(owner.durable == nil, "early cadence commit") }
            else {
                try historyRequire(owner.durable?.cursor.checkpoint.frame == Int64(rate) * 5, "sample deadline not exact")
                if receipt.output.lowerBound < Int64(rate) * 5 && receipt.output.upperBound > Int64(rate) * 5 {
                    observedDeadline = true
                }
            }
            remaining -= count
        }
    }
    try historyRequire(reader.reachedEOF && (observedDeadline || prepared.domain.frameCount <= Int64(rate) * 5), "cadence did not cross deadline inside block")
    try await owner.finish(.completed)
    let summary = try await store.summary(), progress = try await store.progress(prepared.domain.passID)
    try historyRequire(abs(summary.totalSeconds - prepared.domain.durationSeconds) < 0.000_01 &&
        progress?.lastFrame == prepared.domain.frameCount && progress?.lastKind == .completed,
        "cadence duration/EOF mismatch")
    let count = try await store.counter(binding.track.id)
    try historyRequire(count.count == 1 && owner.durable?.cursor.checkpoint.frame == prepared.domain.frameCount,
                "cadence qualification/durable mismatch")
    return "PCM/\(rate)/chunk\(chunk): split at \(Int64(rate) * 5), terminal \(prepared.domain.frameCount), qualification once"
}

@MainActor
func historyBoundary(root: URL, delta: Int64) async throws -> String {
    let deadline: Int64 = 48_000 * 5, end = deadline + delta
    let f = try await DeliveryFixture(root: root, frames: end)
    let secondDomain = try PassFrameDomain(passID: UUID(), mediaSHA256: String(repeating: "b", count: 64),
        sampleRate: 48_000, frameCount: 389)
    let second = ConfirmedHistoryDelivery.Binding(token: 2, domain: secondDomain,
        track: .init(id: "incoming", title: "Incoming", artist: "Test", album: "Synthetic"), frame: 0)
    try f.owner.register(second)
    let arm = try f.harness.submit(1, sequence: 1, at: 0, token: 2)
    try f.owner.expect(arm)
    try await f.feed(Int(end - 73), start: 0)
    try f.harness.constant(token: 1, start: UInt64(end - 73), frames: 73, value: 0.125)
    try f.harness.constant(token: 2, frames: 389, value: 0.375)
    let receipt = try f.harness.renderConfirmed(257)
    try await f.owner.consume(receipt)
    let outgoing = try await f.store.progress(f.binding.domain.passID)
    try historyRequire(outgoing?.lastFrame == end && outgoing?.lastKind == .completed &&
        f.owner.durable?.cursor.checkpoint.domain == f.binding.domain, "boundary tail not durable")
    try await f.owner.consume(f.harness.renderConfirmed(205))
    try await f.owner.finish(.completed)
    let revision = try await f.store.revision()
    try await f.owner.consume(receipt)
    try historyRequire(try await f.store.revision() == revision, "closed duplicate changed history")
    let summary = try await f.store.summary()
    try historyRequire(abs(summary.totalSeconds - Double(end + 389) / 48_000) < 0.000_01, "boundary duration doubled/lost")
    return "pass boundary at 5s \(delta): outgoing terminal + incoming exact; duplicate closed receipt ignored"
}

@MainActor
func historyTransport(root: URL) async throws -> String {
    let f = try await DeliveryFixture(root: root, frames: 48_000 * 12)
    try await f.feed(48_000 * 5 - 73, start: 0)
    let pauseTick: Int64 = 48_000 * 5
    let pause = try f.harness.submit(3, sequence: 1, at: pauseTick, successor: 2)
    try f.owner.expect(pause, kind: .paused)
    try f.harness.constant(token: 1, start: UInt64(pauseTick - 73), frames: 257, value: 0.125)
    try await f.owner.consume(f.harness.renderConfirmed(257))
    let paused = try await f.store.progress(f.binding.domain.passID)
    try historyRequire(paused?.lastFrame == pauseTick && paused?.lastKind == .paused, "pause deadline mapping")
    let initialGeneration = f.owner.durable?.cursor.generation
    let output = f.harness.engine.manualRenderingSampleTime
    let seek = try f.harness.submit(3, sequence: 2, at: output, generation: 2, successor: 3)
    try f.owner.expect(seek, kind: .seeked, seekFrame: 17)
    try await f.owner.consume(f.harness.renderConfirmed(19))
    try historyRequire(f.owner.durable?.cursor.checkpoint.frame == 17 && f.owner.durable?.cursor.generation != initialGeneration,
                "seek before durable ACK")
    let resumeTick = f.harness.engine.manualRenderingSampleTime
    let resume = try f.harness.submit(4, sequence: 3, at: resumeTick, generation: 3)
    try f.owner.expect(resume, kind: .resumed)
    try await f.feed(997, start: 17, generation: 3)
    let duplicate = try f.harness.renderConfirmed(23) // underrun: gap, no invented source
    try await f.owner.consume(duplicate)
    let before = try await f.store.revision()
    try await f.owner.consume(duplicate)
    try historyRequire(try await f.store.revision() == before, "duplicate render was not idempotent")
    // Stale generation invalidation is rejected, even though the owner registered an intent.
    let stale = try f.harness.submit(3, sequence: 4, at: f.harness.engine.manualRenderingSampleTime, generation: 1, successor: 2)
    try f.owner.expect(stale, kind: .paused)
    try await f.owner.consume(f.harness.renderConfirmed(17))
    try historyRequire(try await f.store.revision() == before, "rejected stale command persisted")
    try await f.owner.finish(.interrupted)
    let summary = try await f.store.summary()
    try historyRequire(abs(summary.totalSeconds - Double(pauseTick + 997) / 48_000) < 0.000_01 &&
        summary.gaps.contains(where: { $0.reason == "outputUnderrun" }), "pause/seek/silence invented time")
    return "pause at cadence; seek generation ACK; resume; stale rejection; duplicate; underrun gap"
}

@MainActor
func historyFaults(root: URL) async throws -> [String] {
    var checks: [String] = []
    let deadline = 48_000 * 5
    for fault in [HistoryStore.CommitFault.beforeCommit, .afterCommit] {
        let f = try await DeliveryFixture(root: root, frames: Int64(deadline + 73), attempts: 1)
        try await f.feed(deadline + 73, start: 0, fault: fault)
        try historyRequire(f.owner.durable == nil && f.owner.pendingPositions == 1 &&
                    (try f.owner.applied.checkpoint.frame) == Int64(deadline + 73),
                    "durable advanced without commit receipt")
        let countBefore = try await f.store.counter(f.binding.track.id)
        try historyRequire(countBefore.count == (fault == .afterCommit ? 1 : 0), "unexpected threshold before commit test")
        let revision = try await f.store.revision()
        let prior = try await f.store.progress(f.binding.domain.passID)
        if fault == .beforeCommit { try historyRequire(prior == nil, "before commit left partial rows") }
        else { try historyRequire(prior?.lastFrame == Int64(deadline), "after commit missing rows") }
        try await f.owner.service()
        try historyRequire(f.owner.durable?.cursor.checkpoint.frame == Int64(deadline) && f.owner.pendingPositions == 0,
                    "retry failed to acknowledge stable batch")
        if fault == .afterCommit { try historyRequire(try await f.store.revision() == revision, "unknown outcome doubled revision") }
        try await f.owner.finish(.interrupted)
        let summary = try await f.store.summary()
        try historyRequire(abs(summary.totalSeconds - Double(deadline + 73) / 48_000) < 0.000_01, "retry duplicated intervals")
        checks.append("\(fault): applied/durable separated, stable batch retry and revision")
    }
    do {
        let f = try await DeliveryFixture(root: root, frames: Int64(deadline * 5), capacity: 2, attempts: 3)
        try await f.feed(deadline * 4 + 17, start: 0, fault: .beforeCommit)
        try historyRequire(f.owner.pendingPositions == 2 && f.owner.durable == nil, "overflow positions unbounded")
        let buffered = await f.recorder.bufferedBatches
        try historyRequire(buffered == 3, "recorder overflow capacity")
        try await f.owner.service()
        try await f.owner.finish(.interrupted)
        let summary = try await f.store.summary()
        try historyRequire(summary.gaps.contains(where: { $0.reason == "bufferOverflow" }) &&
            abs(summary.totalSeconds - (10 + 17.0 / 48_000)) < 0.000_01 && f.owner.pendingPositions == 0,
            "overflow gap or bounded FIFO prefix missing")
        checks.append("bounded capacity 2+gap; rejected tail never credited; recovered FIFO prefix")
    }
    do {
        let f = try await DeliveryFixture(root: root, frames: 5000)
        try await f.feed(997, start: 0, gain: 0)
        try await f.owner.finish(.interrupted)
        let summary = try await f.store.summary(), progress = try await f.store.progress(f.binding.domain.passID)
        try historyRequire(summary.totalSeconds == 0 && progress?.lastFrame == 997, "muted credited heard time or lost position")
        checks.append("muted source advances checkpoint with zero heard duration")
    }
    for capacity: UInt32 in [1, 256] {
        let f = try await DeliveryFixture(root: root, frames: 5000, eventCapacity: capacity)
        try await f.feed(257, start: 0)
        if capacity == 1 {
            // A second independent graph overflows observations inside one output call.
            let bad = f.harness
            try bad.constant(token: 1, start: 257, frames: 73, value: 0.125)
            try bad.constant(token: 1, start: 330, frames: 184, value: 0.125)
            var failed = false
            do { _ = try bad.renderConfirmed(257) } catch { failed = true }
            try historyRequire(failed && bad.closed, "source observation failure produced confirmation")
        } else {
            var failed = false
            do { _ = try f.harness.renderConfirmed(258) } catch { failed = true }
            try historyRequire(failed && f.harness.closed, "invalid output produced confirmation")
        }
        try await f.owner.finish(.failed)
        let summary = try await f.store.summary()
        try historyRequire(abs(summary.totalSeconds - 257.0 / 48_000) < 0.000_01 && f.owner.closed,
                    "failed output credited unconfirmed tail")
    }
    checks.append("source overflow and output failure: no confirmation, prior tail only + explicit closed epoch gap")
    do {
        let f = try await DeliveryFixture(root: root, frames: 5000)
        try f.harness.constant(token: 1, frames: 514, value: 0.125)
        let lost = try f.harness.renderConfirmed(257)
        let later = try f.harness.renderConfirmed(257)
        var rejected = false
        do { try await f.owner.consume(later) } catch { rejected = true }
        try historyRequire(rejected && f.owner.closed, "delivery order gap did not close epoch")
        let revision = try await f.store.revision()
        try await f.owner.consume(lost)
        let summary = try await f.store.summary()
        let finalRevision = try await f.store.revision()
        try historyRequire(summary.totalSeconds == 0 && finalRevision == revision &&
            summary.gaps.contains(where: { $0.reason == "invalidRenderDelivery" }), "lost delivery rejoined heard history")
        checks.append("missing delivery fails closed atomically; late prefix cannot reopen epoch")
    }
    return checks
}

@MainActor
func historyReviewRegressions(root: URL) async throws -> [String] {
    var checks: [String] = []
    if CommandLine.arguments.contains("--review-muted") || !CommandLine.arguments.contains("--review-rejected") {
        let f = try await DeliveryFixture(root: root, frames: 73)
        let nextDomain = try PassFrameDomain(passID: UUID(), mediaSHA256: String(repeating: "b", count: 64),
                                             sampleRate: 48_000, frameCount: 257)
        let next = ConfirmedHistoryDelivery.Binding(token: 2, domain: nextDomain, track: f.binding.track, frame: 0)
        try f.owner.register(next)
        try f.owner.expect(f.harness.submit(1, sequence: 1, at: 0, token: 2))
        // A rejected repeated Arm must retain the already armed binding.
        try f.owner.expect(f.harness.submit(1, sequence: 2, at: 0, token: 2))
        try f.harness.constant(token: 1, frames: 73, value: 0.125)
        try f.harness.constant(token: 2, frames: 31, value: 0.375, gain: 0)
        try f.harness.constant(token: 2, start: 31, frames: 226, value: 0.375)
        try await f.owner.consume(f.harness.renderConfirmed(257))
        try await f.owner.consume(f.harness.renderConfirmed(73))
        try await f.owner.finish(.completed)
        let summary = try await f.store.summary(), progress = try await f.store.progress(nextDomain.passID)
        try historyRequire(abs(summary.totalSeconds - 299.0 / 48_000) < 0.000_01 &&
            progress?.ranges == [31..<257] && progress?.lastFrame == 257 && !f.harness.closed,
            "incoming muted prefix lost coordinates or gained heard credit")
        checks.append("review P2: incoming muted prefix retains active until first-positive boundary; exact source/no heard credit")
    }
    if CommandLine.arguments.contains("--review-rejected") || !CommandLine.arguments.contains("--review-muted") {
        let f = try await DeliveryFixture(root: root, frames: 5000)
        for token: UInt64 in 2...7 {
            let domain = try PassFrameDomain(passID: UUID(), mediaSHA256: String(repeating: "b", count: 64),
                                             sampleRate: 48_000, frameCount: 257)
            try f.owner.register(.init(token: token, domain: domain, track: f.binding.track, frame: 0))
            // Future numeric generation is rejected as stale by the live bridge.
            try f.owner.expect(f.harness.submit(1, sequence: token, at: f.harness.engine.manualRenderingSampleTime,
                                               generation: 2, token: token))
            try await f.owner.consume(f.harness.renderConfirmed(17))
        }
        let valid = try PassFrameDomain(passID: UUID(), mediaSHA256: String(repeating: "c", count: 64),
                                       sampleRate: 48_000, frameCount: 257)
        try f.owner.register(.init(token: 8, domain: valid, track: f.binding.track, frame: 0))
        try f.owner.expect(f.harness.submit(1, sequence: 8, at: f.harness.engine.manualRenderingSampleTime, token: 8))
        try f.harness.constant(token: 8, frames: 257, value: 0.375)
        try await f.owner.consume(f.harness.renderConfirmed(257))
        try await f.owner.finish(.completed)
        let summary = try await f.store.summary()
        try historyRequire(abs(summary.totalSeconds - 257.0 / 48_000) < 0.000_01,
                           "rejected proposals prevented later confirmed Arm")
        checks.append("review P2: six rejected Arm ACKs release unused registrations; capacity remains available")
    }
    return checks
}

@MainActor
func historyRestart(root: URL) async throws -> String {
    let f = try await DeliveryFixture(root: root, frames: 48_000 * 6)
    try await f.feed(48_000 * 5 + 997, start: 0) // crash: drop the unflushed tail
    let reopened = try HistoryStore(url: f.url, libraryID: f.library)
    guard let restored = try await ConfirmedHistoryDelivery.restore(store: reopened,
        domain: f.binding.domain, track: f.binding.track) else { throw EngineProbeFailure.check("missing restore") }
    let checkpoint = restored.checkpoint
    try historyRequire(restored.revision > 0 && checkpoint.frame == 48_000 * 5, "restore accepted an uncommitted tail")
    let binding = ConfirmedHistoryDelivery.Binding(token: 1, domain: checkpoint.domain, track: f.binding.track, frame: checkpoint.frame)
    let recorder = HistoryRecorder(store: reopened)
    let owner = try ConfirmedHistoryDelivery(recorder: recorder, epoch: 2, initial: binding,
        utc: DeliveryFixture.utc.addingTimeInterval(86400), restored: restored)
    let fresh = try FenceHarness(epoch: 2)
    try fresh.constant(token: 1, start: UInt64(checkpoint.frame), frames: 997, value: 0.125)
    var remaining = 997
    while remaining > 0 {
        let count = min(257, remaining)
        try await owner.consume(fresh.renderConfirmed(AVAudioFrameCount(count)))
        remaining -= count
    }
    try await owner.finish(.interrupted)
    let afterRestart = try await reopened.revision()
    try await owner.consume(f.harness.renderConfirmed(257))
    try historyRequire(try await reopened.revision() == afterRestart, "stale epoch reopened history")
    let counter = try await reopened.counter(f.binding.track.id), summary = try await reopened.summary()
    try historyRequire(counter.count == 1 && summary.gaps.contains(where: { $0.reason == "restartUnconfirmedTail" }) && abs(summary.totalSeconds - (5 + 997.0 / 48_000)) < 0.000_01,
                "restart invented gap or doubled qualification")
    try historyRequire(owner.durable?.cursor.timelineID != f.owner.durable?.cursor.timelineID, "restart reused timeline")
    let wrong = try PassFrameDomain(passID: checkpoint.domain.passID, mediaSHA256: String(repeating: "b", count: 64),
        sampleRate: checkpoint.domain.sampleRate, frameCount: checkpoint.domain.frameCount)
    var rejected = false
    do { _ = try await ConfirmedHistoryDelivery.restore(store: reopened, domain: wrong, track: f.binding.track) }
    catch { rejected = true }
    try historyRequire(rejected, "restore accepted changed media")
    return "restart: SQLite frame/revision/media authority, fresh timeline, no wall-clock tail; qualification once"
}

@main
@MainActor
enum HistoryDeliveryProbe {
    static func main() async {
        do {
            let root = URL.temporaryDirectory.appending(path: "klang-history-delivery-fixtures-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let fixtures = try makeFixtures(in: root)
            if CommandLine.arguments.contains("--review-muted") || CommandLine.arguments.contains("--review-rejected") {
                _ = try await historyReviewRegressions(root: root)
                return
            }
            let cadence = fixtures.fixtures.first { $0.name == "cadence-and-silence" }!
            var checks: [String] = []
            for rate: UInt32 in [44_100, 48_000, 96_000] {
                checks.append(try await historyCadence(cadence, root: root, rate: rate, chunk: rate == 48_000 ? 509 : 1024))
            }
            for fixture in fixtures.fixtures where ["alac48-stereo", "flac44-stereo", "aac44-mono", "aac48-stereo"].contains(fixture.name) {
                checks.append(fixture.name + ": " + (try await historyCadence(fixture, root: root, rate: 48_000, chunk: 509)))
            }
            for delta: Int64 in [-1, 0, 1] { checks.append(try await historyBoundary(root: root, delta: delta)) }
            checks.append(try await historyTransport(root: root))
            checks += try await historyFaults(root: root)
            checks += try await historyReviewRegressions(root: root)
            checks.append(try await historyRestart(root: root))
            let data = try JSONEncoder().encode(checks)
            print(String(decoding: data, as: UTF8.self))
        } catch {
            FileHandle.standardError.write(Data(("HistoryDeliveryProbe failed: \(error)\n").utf8))
            exit(1)
        }
    }
}
