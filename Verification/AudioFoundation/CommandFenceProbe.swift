import AVFAudio
import Foundation

struct FenceCase: Codable {
    let name: String
    let rate: Double
    let boundary: Int64
    let commandFrame: Int64
    let target: String
    let boundaryCommits: Int
    let maximumSampleError: Float
}

func collectFence(_ harness: FenceHarness, frames: Int) throws -> (events: [KlangFenceEvent], samples: [Float]) {
    var events: [KlangFenceEvent] = [], samples: [Float] = []
    var remaining = frames
    while remaining > 0 {
        let count = min(257, remaining)
        events += try harness.render(AVAudioFrameCount(count))
        guard let data = harness.output.floatChannelData else { throw EngineProbeFailure.check("fence output") }
        for frame in 0..<count {
            try require(data[0][frame] == data[1][frame], "constant channel mismatch")
            samples.append(data[0][frame])
        }
        remaining -= count
    }
    return (events, samples)
}

func verifyPattern(_ samples: [Float], _ expected: (Int) -> Float) throws {
    try require(samples.enumerated().allSatisfy { $0.element == expected($0.offset) }, "cancellation PCM mismatch")
}

func constantBoundary(rate: Double, boundary: Int64, offset: Int64) throws -> FenceCase {
    let h = try FenceHarness(rate: rate)
    var owner = FenceControlProbe()
    try owner.prepare()
    let initialUI = owner.transport.snapshot
    let fence = boundary + offset
    try h.submit(1, sequence: 1, at: 0, token: 2)
    try h.submit(3, sequence: 2, at: fence, successor: 2)
    try owner.expect(sequence: 2, action: .invalidate(["edited", "b", "a"]))
    try h.constant(token: 1, frames: Int(boundary), value: 0.125)
    try h.constant(token: 2, frames: 1024, value: 0.375)
    let result = try collectFence(h, frames: Int(boundary) + 129)
    try verifyPattern(result.samples) { tick in tick >= fence ? 0 : (tick < boundary ? 0.125 : 0.375) }
    try require(owner.transport.context.currentID == "a", "UI advanced before confirmed delivery")
    try owner.consume(result.events)
    let incoming = fence > boundary
    let expectedTarget = incoming ? "b" : "a"
    let acknowledgements = result.events.filter { $0.kind == 5 && $0.sequence == 2 }
    try require(acknowledgements.count == 1 && acknowledgements[0].outputFrame == fence &&
                acknowledgements[0].status == 1 && acknowledgements[0].token == (incoming ? 2 : 1), "wrong cancellation acknowledgement")
    try require(owner.transport.context.currentID == expectedTarget && owner.boundaryCommits == (incoming ? 1 : 0) &&
                owner.transport.queue == ["edited", "b", "a"] && !owner.transport.isCurrent(initialUI),
                "delayed boundary/UI overwrote semantic edit")
    let credited = result.events.filter { $0.kind == 1 }.reduce(Int64(0)) { $0 + Int64($1.frames) }
    try require(credited == fence, "cancelled PCM received credit")
    try owner.consume(result.events) // Duplicate delivery cannot reapply the old proposal.
    try require(owner.boundaryCommits == (incoming ? 1 : 0) && owner.transport.queue == ["edited", "b", "a"], "duplicate receipt mutated owner")
    return FenceCase(name: "constant", rate: rate, boundary: boundary, commandFrame: fence,
                     target: expectedTarget, boundaryCommits: owner.boundaryCommits, maximumSampleError: 0)
}

func decodedBoundary(_ outgoing: PreparedPass, incoming: PreparedPass, fixture: Fixture,
                     chunk: AVAudioFrameCount, offset: Int64) throws -> FenceCase {
    let rate = Double(outgoing.domain.sampleRate)
    guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { throw EngineProbeFailure.check("decoded format") }
    let oldFixture = Fixture(name: "outgoing", url: outgoing.url, rate: 96_000, channels: 2, frames: 31_013)
    let oldOracle = try makeOracle(oldFixture, format: format)
    let newOracle = try makeOracle(fixture, format: format)
    let boundary: Int64 = 73, fence = boundary + offset
    let start = outgoing.domain.frameCount - boundary
    let old = try PassPCMReader(prepared: outgoing, checkpoint: PassCheckpoint(domain: outgoing.domain, frame: start), chunk: chunk)
    let next = try PassPCMReader(prepared: incoming, checkpoint: PassCheckpoint(domain: incoming.domain, frame: 0), chunk: chunk)
    let h = try FenceHarness(rate: rate)
    try h.submit(1, sequence: 1, at: 0, token: 2)
    try h.submit(3, sequence: 2, at: fence, successor: 2)
    while let block = try old.next() {
        guard let data = block.buffer.floatChannelData else { throw EngineProbeFailure.check("decoded outgoing channels") }
        try require(KlangFenceEnqueue(h.bridge, data[0] + block.offset, data[1] + block.offset,
            UInt32(block.count), 1, 1, UInt64(block.sourceRange.lowerBound), 1), "decoded outgoing enqueue")
    }
    guard let block = try next.next(), let data = block.buffer.floatChannelData else { throw EngineProbeFailure.check("decoded incoming") }
    try require(KlangFenceEnqueue(h.bridge, data[0] + block.offset, data[1] + block.offset,
        UInt32(block.count), 2, 1, 0, 1), "decoded incoming enqueue")
    let events = try h.render(202)
    guard let samples = h.output.floatChannelData else { throw EngineProbeFailure.check("decoded output") }
    var error: Float = 0
    for channel in 0..<2 {
        for frame in 0..<202 {
            let expected: Float = frame >= fence ? 0 : (frame < boundary ?
                oldOracle.samples[channel][Int(start) + frame] : newOracle.samples[channel][frame - Int(boundary)])
            try require(samples[channel][frame].isFinite, "non-finite fence PCM")
            error = max(error, abs(samples[channel][frame] - expected))
        }
    }
    try require(error <= 0.000_01, "decoded cancellation PCM mismatch")
    let boundaries = events.filter { $0.kind == 4 }
    try require(boundaries.count == (offset > 0 ? 1 : 0), "decoded cancelled boundary committed")
    for event in events where event.kind == 1 {
        let expected = event.token == 1 ? start + event.outputFrame : event.outputFrame - boundary
        try require(event.sourceStart == UInt64(expected) && event.outputFrame + Int64(event.frames) <= fence,
                    "decoded canonical source mapping lost at cancellation")
    }
    return FenceCase(name: fixture.name + "/chunk" + String(chunk), rate: rate, boundary: boundary, commandFrame: fence,
                     target: offset > 0 ? "incoming" : "outgoing", boundaryCommits: boundaries.count, maximumSampleError: error)
}

func fencePolicyChecks() throws -> [String] {
    var checks: [String] = []
    do {
        let h = try FenceHarness()
        try h.submit(1, sequence: 1, at: 0, token: 2)
        try h.submit(3, sequence: 2, at: 200, successor: 2)
        let cancel = try h.submit(2, sequence: 3, at: 72, token: 2) // Earlier urgent fence, published later.
        try require(KlangFenceSubmit(h.bridge, cancel) == 1, "duplicate command sequence accepted")
        try h.constant(token: 1, frames: 73, value: 0.125)
        try h.constant(token: 2, frames: 200, value: 0.375)
        let result = try collectFence(h, frames: 257)
        try verifyPattern(result.samples) { $0 < 73 ? 0.125 : 0 }
        try require(result.events.filter { $0.kind == 5 }.map(\.sequence) == [1, 3, 2] &&
                    !result.events.contains { $0.kind == 4 }, "future command concealed urgent cancellation")
        checks.append("future commands sorted by (fence, sequence); urgent cancel bypasses future head; duplicate rejected")
    }
    do {
        let h = try FenceHarness()
        try h.submit(1, sequence: 1, at: 0, token: 2)
        try h.submit(2, sequence: 2, at: 72, token: 2)
        try h.submit(1, sequence: 3, at: 90, token: 3)
        try h.submit(1, sequence: 4, at: 91, token: 2)
        try h.submit(1, sequence: 5, at: 100, generation: 99, token: 4)
        try h.constant(token: 1, frames: 73, value: 0.125)
        try h.constant(token: 2, frames: 100, value: 0.375)
        try h.constant(token: 3, start: 900, frames: 64, value: 0.625)
        let result = try collectFence(h, frames: 200)
        try verifyPattern(result.samples) { $0 < 73 ? 0.125 : (($0 >= 90 && $0 < 154) ? 0.625 : 0) }
        let boundaries = result.events.filter { $0.kind == 4 }
        try require(boundaries.count == 1 && boundaries[0].token == 3 && boundaries[0].sourceStart == 900 &&
                    boundaries[0].outputFrame == 90, "replacement token did not own first positive frame")
        try require(result.events.contains { $0.sequence == 4 && $0.status == 4 } &&
                    result.events.contains { $0.sequence == 5 && $0.status == 2 }, "stale arm or token reuse accepted")
        try h.constant(token: 2, frames: 20, value: 0.375)
        try verifyPattern(try collectFence(h, frames: 20).samples) { _ in 0 }
        checks.append("cancelled queued/late PCM never resurfaces; replacement token waits for arm; reused/stale tokens rejected")
    }
    for cancel: Int64? in [nil, 90, 93] {
        let h = try FenceHarness()
        try h.submit(1, sequence: 1, at: 0, token: 2)
        if let cancel { try h.submit(2, sequence: 2, at: cancel, token: 2) }
        try h.constant(token: 1, frames: 73, value: 0.125)
        try h.constant(token: 2, frames: 20, value: 0.375, gain: 0)
        try h.constant(token: 2, start: 20, frames: 80, value: 0)
        let result = try collectFence(h, frames: 200)
        let boundaries = result.events.filter { $0.kind == 4 }
        try require(boundaries.count == (cancel == nil ? 1 : 0), "muted prefix committed boundary")
        if cancel == nil {
            try require(boundaries[0].outputFrame == 93 && boundaries[0].sourceStart == 20 &&
                        result.events.contains { $0.kind == 1 && $0.token == 2 }, "positive-gain content silence failed to commit")
        }
    }
    checks.append("muted incoming prefix does not commit; positive-gain content silence commits; cancel before/at first positive wins")
    for resumeFrame: Int64 in [72, 73, 74] {
        let h = try FenceHarness()
        var owner = FenceControlProbe()
        try owner.prepare()
        try h.submit(1, sequence: 1, at: 0, token: 2)
        try h.submit(4, sequence: 2, at: resumeFrame)
        try owner.expect(sequence: 2, action: .resume)
        try h.submit(3, sequence: 3, at: 100, successor: 2)
        try owner.expect(sequence: 3, action: .invalidate(["edited-after-resume"]))
        try h.constant(token: 1, frames: 73, value: 0.125)
        try h.constant(token: 2, frames: 200, value: 0.375)
        let first = try collectFence(h, frames: 100)
        try verifyPattern(first.samples) { $0 < 73 ? 0.125 : 0.375 }
        try owner.consume(first.events)
        try require(owner.transport.context.currentID == "b" && owner.boundaryCommits == 1 &&
                    owner.transport.queue == ["b", "a", "c"], "repeated resume cancelled pending transition")
        let second = try collectFence(h, frames: 100)
        try verifyPattern(second.samples) { _ in 0 }
        try owner.consume(second.events)
        try require(owner.transport.context.currentID == "b" && owner.transport.queue == ["edited-after-resume"],
                    "post-resume command failed to target incoming current")
    }
    checks.append("repeated Resume before/at/after boundary is idempotent and preserves proposal, PCM and incoming command target")
    do {
        let h = try FenceHarness()
        var owner = FenceControlProbe()
        try owner.prepare()
        try h.submit(1, sequence: 1, at: 0, generation: 99, token: 2)
        let events = try h.render(1)
        try owner.consume(events)
        try require(owner.transport.plan == nil && owner.transport.context.currentID == "a" && owner.rejected == [2],
                    "rejected arm left a scheduled owner plan")
        checks.append("rejected arm ACK clears its token-scoped reducer plan without changing current/queue")
    }
    do {
        let h = try FenceHarness()
        var owner = FenceControlProbe()
        try owner.prepare()
        let oldUI = owner.transport.snapshot
        try h.submit(1, sequence: 1, at: 0, token: 2)
        try h.constant(token: 1, frames: 73, value: 0.125)
        try h.constant(token: 2, frames: 512, value: 0.375)
        let first = try collectFence(h, frames: 257) // Deliberately withhold all owner/UI delivery.
        try require(KlangFenceAdmissionEnd(h.bridge) == 257 && owner.transport.context.currentID == "a", "admission horizon")
        try h.submit(3, sequence: 2, at: 72, successor: 2)
        try owner.expect(sequence: 2, action: .invalidate(["should-not-apply"]))
        try h.submit(2, sequence: 3, at: 257, token: 2)
        let second = try collectFence(h, frames: 64)
        try verifyPattern(second.samples) { _ in 0.375 }
        try require(second.events.contains { $0.sequence == 2 && $0.status == 3 && $0.outputFrame == 257 && $0.requestedFrame == 72 && $0.token == 2 } &&
                    second.events.contains { $0.sequence == 3 && $0.status == 5 }, "late/obsolete cancellation reported success")
        try owner.consume(first.events + second.events)
        try owner.consume(first.events + second.events)
        try require(owner.transport.context.currentID == "b" && owner.boundaryCommits == 1 &&
                    owner.rejected == [3] && owner.transport.queue == ["b", "a", "c"] && !owner.transport.isCurrent(oldUI), "late command undid incoming current")
        var newEpoch = FenceControlProbe(epoch: 2)
        try newEpoch.prepare()
        try newEpoch.consume(first.events + second.events)
        try require(newEpoch.transport.context.currentID == "a" && newEpoch.boundaryCommits == 0, "old epoch receipts accepted")
        checks.append("late fence explicitly rejected, post-boundary cancel obsolete, delayed UI/duplicate/old epoch receipts fenced")
    }
    for resumeFrame: Int64 in [73, 100] {
        let h = try FenceHarness()
        var owner = FenceControlProbe()
        try owner.prepare()
        try h.submit(1, sequence: 1, at: 0, token: 2)
        try h.submit(3, sequence: 2, at: 73, successor: 2)
        try owner.expect(sequence: 2, action: .invalidate(nil))
        try h.submit(4, sequence: 3, at: 73, generation: 1)
        try owner.expect(sequence: 3, action: .resume)
        try h.submit(4, sequence: 4, at: resumeFrame, generation: 2)
        try owner.expect(sequence: 4, action: .resume)
        try h.constant(token: 1, frames: 73, value: 0.125)
        try h.constant(token: 2, frames: 128, value: 0.375)
        try h.constant(token: 1, generation: 2, start: 900, frames: 128, value: 0.625)
        let result = try collectFence(h, frames: 200)
        try verifyPattern(result.samples) { $0 < 73 ? 0.125 : ($0 < resumeFrame ? 0 : 0.625) }
        try owner.consume(result.events)
        try require(owner.transport.context.currentID == "a" && owner.transport.context.playing && owner.generation == 2 &&
                    owner.rejected == [2] && owner.boundaryCommits == 0, "generation resume adopted stale PCM/current")
    }
    checks.append("invalidate then resume at same/later fence uses generation 2 only; stale resume rejected; fixed source restarts at 900")
    do {
        let h = try FenceHarness()
        for sequence: UInt64 in 1...16 { try h.submit(4, sequence: sequence, at: 1000 + Int64(sequence)) }
        _ = try collectFence(h, frames: 1)
        let urgent = KlangFenceCommand(sequence: 17, generation: 1, successor: 2, token: 0, effectiveFrame: 1, kind: 3)
        try require(KlangFenceSubmit(h.bridge, urgent) == 2, "pending future commands escaped capacity accounting")
        let result = try collectFence(h, frames: 1024)
        try require(result.events.filter { $0.kind == 5 }.count == 16, "full queue lost acknowledgements")
        try h.submit(3, sequence: 17, at: 1025, successor: 2)
        let ack = try h.render(1)
        try require(ack.contains { $0.sequence == 17 && $0.status == 1 }, "released capacity not reusable")
        checks.append("16 outstanding bound includes future commands; full publication fails explicitly and retry preserves sequence")
    }
    do {
        let h = try FenceHarness(capacity: 1)
        try h.submit(1, sequence: 1, at: 0, token: 2)
        try h.constant(token: 1, frames: 73, value: 0.125)
        var failed = false
        do { _ = try h.render(100) } catch { failed = true }
        try require(failed && h.closed && h.drain().isEmpty && KlangFenceFault(h.bridge) != 0 &&
                    KlangFenceFirstLostFrame(h.bridge) == 0, "lost receipt promoted command or boundary")
        let command = KlangFenceCommand(sequence: 2, generation: 1, successor: 2, token: 0, effectiveFrame: 100, kind: 3)
        try require(KlangFenceSubmit(h.bridge, command) == 3, "closed epoch accepted new command")
        checks.append("receipt overflow/source error closes epoch and discards all request candidates; no false ACK success")
    }
    return checks
}

@main
enum CommandFenceProbe {
    static func main() {
        do {
            var cases: [FenceCase] = []
            for rate in [44_100.0, 48_000.0, 96_000.0] {
                for boundary: Int64 in [1, 73, 256, 257, 258, 509, 1024] {
                    for offset: Int64 in [-1, 0, 1] { cases.append(try constantBoundary(rate: rate, boundary: boundary, offset: offset)) }
                }
            }
            let directory = URL.temporaryDirectory.appending(path: "klang-command-fixtures-" + UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let generated = try makeFixtures(in: directory)
            for rate: UInt32 in [44_100, 48_000, 96_000] {
                let outgoing = try PreparedPass.prepare(url: generated.fixtures[1].url, rate: rate)
                for fixture in generated.fixtures {
                    let incoming = try PreparedPass.prepare(url: fixture.url, rate: rate)
                    for chunk: AVAudioFrameCount in [509, 1024] {
                        for offset: Int64 in [-1, 0, 1] {
                            cases.append(try decodedBoundary(outgoing, incoming: incoming, fixture: fixture, chunk: chunk, offset: offset))
                        }
                    }
                }
            }
            let report = try JSONSerialization.data(withJSONObject: [
                "scope": "Offline ordered commands, confirmed ACK/boundary receipts and existing TransportTransition reducer; no production/device",
                "cases": JSONSerialization.jsonObject(with: JSONEncoder().encode(cases)),
                "checks": fencePolicyChecks(), "mp3": generated.mp3Status,
                "bridgeAllocatedBytes": KlangFenceAllocatedBytes()
            ], options: [.prettyPrinted, .sortedKeys])
            print(String(decoding: report, as: UTF8.self))
        } catch {
            FileHandle.standardError.write(Data(("CommandFenceProbe failed: \(error)\n").utf8))
            exit(1)
        }
    }
}
