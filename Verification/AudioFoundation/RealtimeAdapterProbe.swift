import AVFAudio
import Foundation

private final class RealtimeProbeSession {
    let engine: OpaquePointer
    let bridge: OpaquePointer
    let driver: OpaquePointer
    let quantum: UInt32 = 257
    init(rate: Double = 48_000, epoch: UInt64 = 1, receipts: UInt32 = 8, events: UInt32 = 256) throws {
        guard let engine = KlangRealtimeEngineCreate(rate, epoch, 257, receipts, events) else {
            throw EngineProbeFailure.check("realtime engine creation")
        }
        self.engine = engine
        guard let bridge = KlangRealtimeEngineBridge(engine) else {
            _ = KlangRealtimeEngineStop(engine); KlangRealtimeEngineDestroy(engine)
            throw EngineProbeFailure.check("realtime bridge")
        }
        self.bridge = bridge
        guard let driver = KlangRealtimeTestDriverCreate(bridge) else {
            _ = KlangRealtimeEngineStop(engine); KlangRealtimeEngineDestroy(engine)
            throw EngineProbeFailure.check("realtime callback host")
        }
        self.driver = driver
    }
    deinit {
        // Detach/join the external host before releasing any engine/block/context.
        KlangRealtimeRequestStop(bridge)
        KlangRealtimeTestDriverDestroy(driver)
        precondition(KlangRealtimeEngineStop(engine))
        KlangRealtimeEngineDestroy(engine)
    }
    func render(_ frames: UInt32 = 257) throws -> [[Float]] {
        try require(KlangRealtimeTestDriverBegin(driver, frames), "callback host busy")
        try require(KlangRealtimeTestDriverAwait(driver) == noErr,
            "realtime engine output failed: " + String(KlangRealtimeFault(bridge)))
        return try (0..<UInt32(2)).map { channel in
            guard let data = KlangRealtimeTestDriverSamples(driver, channel) else { throw EngineProbeFailure.check("host samples") }
            return Array(UnsafeBufferPointer(start: data, count: Int(frames)))
        }
    }
    func enqueue(_ data: [[Float]], token: UInt64 = 1, generation: UInt64 = 1,
                 source: UInt64 = 0, gain: Float = 1) throws {
        try data[0].withUnsafeBufferPointer { left in
            try data[1].withUnsafeBufferPointer { right in
                try require(KlangRealtimeEnqueue(bridge, left.baseAddress, right.baseAddress, UInt32(left.count),
                    token, generation, source, gain), "realtime PCM queue full/closed")
            }
        }
    }
    func constant(_ count: Int, token: UInt64 = 1, generation: UInt64 = 1, source: UInt64 = 0,
                  value: Float = 0.25, gain: Float = 1) throws {
        let samples = [Float](repeating: value, count: count)
        try enqueue([samples, samples], token: token, generation: generation, source: source, gain: gain)
    }
    func receipt() throws -> KlangRealtimeReceipt {
        var receipt = KlangRealtimeReceipt()
        try require(KlangRealtimePop(bridge, &receipt), "missing whole realtime receipt")
        return receipt
    }
}

@MainActor
private func ownerCases() throws -> [String] {
    var checks: [String] = []
    try require(KlangRealtimeEngineCreate(.nan, 1, 257, 8, 256) == nil &&
                KlangRealtimeEngineCreate(.infinity, 1, 257, 8, 256) == nil, "nonfinite setup rate accepted")
    do {
        let h = try RealtimeProbeSession()
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
        try h.constant(512)
        let op = try owner.request(.pause, at: 73)
        try require(owner.snapshot.playing && owner.appliedOperation == nil, "publication changed transport")
        let out = try h.render()
        try require(out[0].enumerated().allSatisfy { $0.element == ($0.offset < 73 ? 0.25 : 0) }, "pause PCM boundary")
        try require(owner.snapshot.output == 0, "control read raw source candidates")
        owner.service()
        try require(owner.appliedOperation == op && owner.appliedFrame == 73 && !owner.snapshot.playing &&
            owner.snapshot.source == 73 && owner.snapshot.generation == 2, "confirmed pause owner")
        try owner.request(.seek(17), at: 257)
        _ = try h.render(); owner.service()
        try require(owner.snapshot.source == 17 && owner.snapshot.generation == 3, "confirmed seek position")
        try h.constant(257, generation: 3, source: 17, value: 0.5)
        try owner.request(.resume, at: 514)
        let resumed = try h.render(); owner.service()
        try require(resumed[0].allSatisfy { $0 == 0.5 } && owner.snapshot.source == 274 && owner.snapshot.playing,
                    "resume supplied stale PCM")
        checks.append("pause/seek/resume: actual realtime PCM, confirmed commands and canonical source position")
    }
    for delta in [-1, 0, 1] {
        let h = try RealtimeProbeSession()
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
        try h.constant(257)
        try owner.request(.arm(2), at: 0)
        _ = try h.render(); owner.service()
        try h.constant(73, source: 257)
        try h.constant(257, token: 2, value: 0.5)
        try owner.request(.pause, at: Int64(330 + delta))
        let out = try h.render(); owner.service()
        try require(owner.boundaryCommits == (delta > 0 ? 1 : 0) && owner.snapshot.active == (delta > 0 ? 2 : 1),
                    "boundary/command order targeted stale current")
        try require(out[0].enumerated().allSatisfy { index, value in
            value == (index < 73 + delta ? (index < 73 ? 0.25 : 0.5) : 0)
        }, "before/at/after realtime cancellation PCM")
    }
    checks.append("before/at/after incoming boundary: semantic current follows confirmed render order")
    do {
        let h = try RealtimeProbeSession()
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
        try h.constant(1024)
        _ = try h.render(); owner.service()
        let op = try owner.request(.pause, at: 17) // Deliberately stale absolute fence.
        _ = try h.render(); owner.service()
        try require(owner.snapshot.playing && owner.pending && owner.appliedOperation == nil && owner.retries == 1,
                    "late ACK reported applied or was not safely retried")
        _ = try h.render(); owner.service()
        _ = try h.render(); owner.service()
        try require(owner.appliedOperation == op && !owner.snapshot.playing && owner.snapshot.source == 771,
                    "safe-fence retry never applied")
        checks.append("confirmed Late retries at new admission horizon; original action never falsely applied")
    }
    do {
        let h = try RealtimeProbeSession()
        for sequence in 1...16 {
            let c = KlangFenceCommand(sequence: UInt64(sequence), generation: 1, successor: 0, token: 0,
                effectiveFrame: 100_000 + Int64(sequence), kind: 4)
            try require(KlangRealtimeSubmit(h.bridge, c) == 0, "fill command bound")
        }
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum, startingSequence: 17)
        try owner.request(.pause)
        owner.service(); owner.service(); owner.service()
        try require(owner.phase == .stopping && owner.snapshot.playing && owner.appliedOperation == nil,
                    "backpressure fabricated mutation or unbounded retry")
        try owner.confirmGraphStopped(KlangRealtimeEngineStop(h.engine))
        try require(owner.phase == .stopped && !owner.snapshot.playing, "graph stop not confirmed")
        checks.append("16-command backpressure: finite unpublished retries, actual graph stop before stopped publication")
    }
    do {
        let h = try RealtimeProbeSession()
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
        let now = ContinuousClock.now
        try owner.request(.pause, now: now)
        owner.service(now: now.advanced(by: .seconds(2)))
        try require(owner.phase == .stopping && owner.retries == 0 && owner.appliedOperation == nil,
                    "unknown ACK was blindly retried")
        try owner.confirmGraphStopped(KlangRealtimeEngineStop(h.engine))
        checks.append("ACK timeout is unknown application: no replay, stop closes epoch")
    }
    do {
        let h = try RealtimeProbeSession()
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
        let silent = try h.render(); owner.service()
        try require(silent[0].allSatisfy { $0 == 0 } && owner.snapshot.output == 257 && owner.snapshot.source == 0,
                    "starvation invented source progress")
        try h.constant(257)
        _ = try h.render(); owner.service()
        try require(owner.snapshot.source == 257 && owner.snapshot.output == 514, "starvation recovery lost fixed source")
        checks.append("starvation returns explicit zero output without source credit; supply resumes at exact source frame")
    }
    do {
        let h = try RealtimeProbeSession(receipts: 1)
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
        try h.constant(514)
        _ = try h.render()
        var failed = false
        do { _ = try h.render() } catch { failed = true }
        owner.service()
        try require(failed && owner.phase == .stopping && owner.snapshot.source == 257 && owner.snapshot.output == 257,
                    "receipt loss confirmed an unknown tail")
        try owner.confirmGraphStopped(KlangRealtimeEngineStop(h.engine))
        checks.append("actual realtime receipt overflow closes graph at last whole confirmed prefix")
    }
    do {
        let h = try RealtimeProbeSession(events: 1)
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
        try h.constant(257)
        try owner.request(.pause, at: 0)
        var failed = false
        do { _ = try h.render() } catch { failed = true }
        owner.service()
        try require(failed && owner.phase == .stopping && owner.snapshot.output == 0 && owner.appliedOperation == nil,
                    "lost source ACK survived a failed realtime request")
        try owner.confirmGraphStopped(KlangRealtimeEngineStop(h.engine))
        checks.append("actual realtime source/event failure: no output or command accepted despite mixer success")
    }
    do {
        let h = try RealtimeProbeSession()
        let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
        try h.constant(257)
        try owner.request(.arm(2), at: 0)
        var busy = false
        do { try owner.request(.seek(0)) } catch RealtimeTransportOwner.Failure.busy { busy = true }
        try require(busy && owner.snapshot.incoming == nil, "overlapping intent mutated unpublished transport")
        _ = try h.render(); owner.service()
        try owner.request(.resume, at: 257) // Repeated resume must retain armed incoming.
        try h.constant(257, token: 2, value: 0.5)
        let out = try h.render(); owner.service()
        try require(out[0].allSatisfy { $0 == 0.5 } && owner.snapshot.active == 2 && owner.boundaryCommits == 1,
                    "repeated resume erased pending next")
        checks.append("overlapping semantic intent returns Busy; repeated Resume preserves confirmed incoming proposal")
    }
    do {
        let old = try RealtimeProbeSession(epoch: 41)
        let oldOwner = try RealtimeTransportOwner(bridge: old.bridge, epoch: 41, maximumFrames: old.quantum)
        try old.constant(257); _ = try old.render(); oldOwner.service()
        oldOwner.stop(reason: "route/config reset")
        try oldOwner.confirmGraphStopped(KlangRealtimeEngineStop(old.engine))
        let fresh = try RealtimeProbeSession(epoch: 42)
        let owner = try RealtimeTransportOwner(bridge: fresh.bridge, epoch: 42, maximumFrames: fresh.quantum,
                                               initialSourceFrame: oldOwner.snapshot.source)
        try fresh.constant(257, source: UInt64(oldOwner.snapshot.source))
        let out = try fresh.render(); owner.service()
        try require(oldOwner.snapshot.source == 257 && owner.snapshot.output == 257 && owner.snapshot.source == 514 &&
                    out[0].allSatisfy { $0 == 0.25 }, "new graph reused old epoch time")
        checks.append("graph reset: quiescent stop and new engine/epoch start from explicit source checkpoint")
    }
    return checks
}

@MainActor
private func decodedCases(root: URL) throws -> [[String: Any]] {
    let fixtures = try makeFixtures(in: root).fixtures.filter { !$0.name.contains("cadence") }
    var reports: [[String: Any]] = []
    let h = try RealtimeProbeSession()
    let owner = try RealtimeTransportOwner(bridge: h.bridge, epoch: 1, maximumFrames: h.quantum)
    for (index, fixture) in fixtures.enumerated() {
        let token = UInt64(index + 1)
        let prepared = try PreparedPass.prepare(url: fixture.url, rate: 48_000)
        let reader = try PassPCMReader(prepared: prepared, checkpoint: PassCheckpoint(domain: prepared.domain, frame: 0), chunk: 257)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2) else {
            throw EngineProbeFailure.check("oracle format")
        }
        let oracle = try makeOracle(fixture, format: format)
        if index > 0 { try owner.request(.arm(token), at: owner.snapshot.output) }
        var cursor = 0, maximumError: Float = 0
        while let block = try reader.next() {
            guard let data = block.buffer.floatChannelData else { throw EngineProbeFailure.check("reader data") }
            let samples = (0..<2).map { Array(UnsafeBufferPointer(start: data[$0] + block.offset, count: block.count)) }
            try h.enqueue(samples, token: token, source: UInt64(block.sourceRange.lowerBound))
            let out = try h.render(UInt32(block.count)); owner.service()
            try require(owner.phase == .running, "realtime decoded owner closed: " + (owner.notice ?? ""))
            for channel in 0..<2 {
                for i in 0..<block.count { maximumError = max(maximumError, abs(out[channel][i] - oracle.samples[channel][cursor + i])) }
            }
            cursor += block.count
        }
        try require(cursor == oracle.count && maximumError == 0 && owner.snapshot.source == Int64(cursor) &&
                    owner.snapshot.active == token && owner.boundaryCommits == index,
                    "realtime decoded PCM mismatch: " + fixture.name)
        reports.append(["fixture": fixture.name, "frames": cursor, "maximumSampleError": maximumError])
    }
    return reports
}

@main
struct RealtimeAdapterProbe {
    @MainActor static func main() async {
        do {
            let root = URL.temporaryDirectory.appending(path: "klang-realtime-fixtures-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: root) }
            let checks = try ownerCases()
            let decodes = try decodedCases(root: root)
            let report: [String: Any] = ["scope": "Actual AVAudioEngine realtime manual block, C callback, synthetic fixtures; no hardware or production",
                "checks": checks, "decodes": decodes, "allocatedBytes": KlangRealtimeAllocatedBytes()]
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            FileHandle.standardOutput.write(data); print()
        } catch {
            FileHandle.standardError.write(Data(("RealtimeAdapterProbe failed: " + String(describing: error) + "\n").utf8))
            exit(1)
        }
    }
}
