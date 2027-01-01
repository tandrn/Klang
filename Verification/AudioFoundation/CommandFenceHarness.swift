import AVFAudio
import Foundation

/// Created only after the harness has checked the complete successful output.
/// The realtime lifecycle constructs it only inside whole-receipt acceptance.
struct ConfirmedFenceRender {
    let epoch: UInt64
    let sampleRate: Double
    let output: Range<Int64>
    let events: [KlangFenceEvent]
    init(epoch: UInt64, sampleRate: Double, output: Range<Int64>, events: [KlangFenceEvent]) {
        self.epoch = epoch; self.sampleRate = sampleRate; self.output = output; self.events = events
    }
}

final class FenceBridgeStorage {
    let pointer: OpaquePointer
    init(epoch: UInt64, capacity: UInt32) throws {
        guard let pointer = KlangFenceCreate(epoch, 1, 1, capacity) else { throw EngineProbeFailure.check("fence allocation") }
        self.pointer = pointer
    }
    deinit { KlangFenceDestroy(pointer) }
}

/// Offline output confirmation only. Any missing receipt/source/output failure is
/// terminal for this epoch; it cannot promote commands or boundaries from that request.
final class FenceHarness {
    let engine = AVAudioEngine()
    let storage: FenceBridgeStorage
    var bridge: OpaquePointer { storage.pointer }
    let output: AVAudioPCMBuffer
    let source: AVAudioSourceNode
    let epoch: UInt64
    private(set) var closed = false

    init(rate: Double = 48_000, epoch: UInt64 = 1, capacity: UInt32 = 256) throws {
        let storage = try FenceBridgeStorage(epoch: epoch, capacity: capacity)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 257) else {
            throw EngineProbeFailure.check("fence format")
        }
        self.storage = storage; self.output = output; self.epoch = epoch
        source = AVAudioSourceNode(format: format) { _, timestamp, frames, data in
            KlangFenceRender(storage.pointer, Int64(timestamp.pointee.mSampleTime), frames, data)
        }
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 257)
        engine.attach(source)
        try connectProbe(engine, source, engine.mainMixerNode, format)
        try connectProbe(engine, engine.mainMixerNode, engine.outputNode, format)
        do { try engine.start() }
        catch { engine.stop(); throw error }
    }
    deinit { engine.stop() }

    func drain() -> [KlangFenceEvent] {
        var result: [KlangFenceEvent] = []
        var event = KlangFenceEvent()
        while KlangFencePop(bridge, &event) { result.append(event) }
        return result
    }

    func render(_ frames: AVAudioFrameCount) throws -> [KlangFenceEvent] {
        try require(!closed, "closed fence epoch")
        let start = engine.manualRenderingSampleTime
        do {
            let status = try engine.renderOffline(frames, to: output)
            try require(status == .success && KlangFenceFault(bridge) == 0 && output.frameLength == frames &&
                        engine.manualRenderingSampleTime == start + Int64(frames), "unconfirmed fence output")
            let events = drain()
            try require(events.allSatisfy { $0.outputFrame >= start &&
                $0.outputFrame + Int64($0.frames) <= start + Int64(frames) }, "fence receipt outside successful output")
            return events
        } catch {
            _ = drain(); closed = true; throw error
        }
    }

    func renderConfirmed(_ frames: AVAudioFrameCount) throws -> ConfirmedFenceRender {
        let start = engine.manualRenderingSampleTime
        let events = try render(frames)
        return ConfirmedFenceRender(epoch: epoch, sampleRate: engine.manualRenderingFormat.sampleRate,
                                    output: start..<(start + Int64(frames)), events: events)
    }

    @discardableResult
    func submit(_ kind: UInt32, sequence: UInt64, at frame: Int64, generation: UInt64 = 1,
                token: UInt64 = 0, successor: UInt64 = 0) throws -> KlangFenceCommand {
        let command = KlangFenceCommand(sequence: sequence, generation: generation, successor: successor,
                                        token: token, effectiveFrame: frame, kind: kind)
        try require(KlangFenceSubmit(bridge, command) == 0, "fence command publication rejected")
        return command
    }

    func enqueue(token: UInt64, generation: UInt64 = 1, start: UInt64 = 0,
                 samples: [[Float]], offset: Int = 0, count: Int? = nil, gain: Float = 1) throws {
        let count = count ?? samples[0].count - offset
        try samples[0].withUnsafeBufferPointer { left in
            try samples[1].withUnsafeBufferPointer { right in
                guard let left = left.baseAddress, let right = right.baseAddress else { throw EngineProbeFailure.check("empty PCM") }
                try require(KlangFenceEnqueue(bridge, left + offset, right + offset,
                    UInt32(count), token, generation, start, gain), "fence PCM publication rejected")
            }
        }
    }

    func constant(token: UInt64, generation: UInt64 = 1, start: UInt64 = 0,
                  frames: Int, value: Float, gain: Float = 1) throws {
        let data = [Float](repeating: value, count: frames)
        try enqueue(token: token, generation: generation, start: start, samples: [data, data], gain: gain)
    }
}

/// Bounded integration helper for the existing reducer. Serialized control only;
/// UI snapshots are value deliveries. It never mutates the reducer on publication.
struct FenceControlProbe {
    typealias Transport = TransportTransition<[String]>
    enum Action { case arm(UInt64), invalidate([String]?), cancel(UInt64), resume }
    let epoch: UInt64
    var transport = Transport(queue: ["a", "b", "c"], context: .init(currentID: "a"))
    private(set) var generation: UInt64 = 1
    private var starts: [UInt64: Transport.RenderStart] = [:]
    private var tracks: [UInt64: String] = [1: "a"]
    private var actions: [UInt64: Action] = [:]
    private(set) var rejected: [UInt32] = []
    private(set) var boundaryCommits = 0
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    init(epoch: UInt64 = 1) { self.epoch = epoch }

    mutating func prepare(token: UInt64 = 2, candidate: String = "b", commandSequence: UInt64 = 1) throws {
        try require(starts.count < 4 && tracks.count < 5, "control plan capacity")
        guard let plan = transport.prepare(at: now, select: { queue, _, _ in
            queue = [candidate, "a", "c"]
            return candidate
        }), transport.ready(token: plan.token), let start = transport.schedule(token: plan.token, at: now) else {
            throw EngineProbeFailure.check("control preparation")
        }
        starts[token] = start; tracks[token] = candidate
        try expect(sequence: commandSequence, action: .arm(token))
    }

    mutating func expect(sequence: UInt64, action: Action) throws {
        try require(actions.count < 16 && actions[sequence] == nil, "control command capacity/duplicate")
        actions[sequence] = action
    }

    mutating func consume(_ events: [KlangFenceEvent]) throws {
        for event in events where event.epoch == epoch {
            if event.kind == 4, event.generation == generation, let start = starts.removeValue(forKey: event.token) {
                try require(tracks[event.relatedToken] == transport.context.currentID, "boundary target disagrees with owner")
                if transport.commit(start, at: now) != nil { boundaryCommits += 1 }
            } else if event.kind == 5, let action = actions.removeValue(forKey: event.sequence) {
                guard event.status == 1 else {
                    if case .arm(let token) = action, let start = starts.removeValue(forKey: token) {
                        transport.cancel(token: start.token)
                    }
                    try require(rejected.count < 16, "control rejection capacity")
                    rejected.append(event.status); continue
                }
                try require(tracks[event.token] == transport.context.currentID, "command targeted stale UI current")
                switch action {
                case .arm:
                    try require(event.generation == generation, "arm generation mismatch")
                case .invalidate(let queue):
                    try require(event.generation == generation + 1, "invalidation generation not acknowledged")
                    generation = event.generation
                    var context = transport.context
                    context.playing = false
                    transport.replace(queue: queue ?? transport.queue, context: context)
                    starts.removeAll()
                case .cancel(let token):
                    if let start = starts.removeValue(forKey: token) { transport.cancel(token: start.token) }
                case .resume:
                    try require(event.generation == generation, "resume generation mismatch")
                    // Render Resume retains the armed token. Repeating Resume while
                    // already playing must retain the owner's matching proposal too.
                    if !transport.context.playing {
                        var context = transport.context
                        context.playing = true
                        transport.replace(queue: transport.queue, context: context)
                    }
                }
            }
        }
    }
}
