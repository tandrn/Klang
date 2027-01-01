import AVFAudio
import AudioToolbox
import Foundation

struct Fixture {
    let name: String
    let url: URL
    let rate: Double
    let channels: Int
    let frames: Int
}

struct DecodeReport: Codable {
    let name: String
    let sourceRate: Double
    let channels: Int
    let generatedFrames: Int
    let fileLength: Int64
    let readFrames: Int64
    let normalizedFrames: Int
}

struct NativeDecodeReport: Codable {
    let name: String
    let frames: Int
    let maximumSampleError: Float
    let rmsError: Double
}

struct RenderReport: Codable {
    let rate: Double
    let decodeChunk: Int
    let renderedFrames: Int
    let confirmedPositiveFrames: Int64
    let boundaryTicks: [Int64]
    let checkpointTicks: [Int64]
    let maximumCheckpointFrames: Int64
    let maximumSampleError: Float
    let maximumPendingPCMFrames: Int
    let bridgeAllocatedBytes: UInt64
    let decodes: [DecodeReport]
}

struct ProbeReport: Codable {
    let scope: String
    let mp3FixtureStatus: String
    let nativeDecodes: [NativeDecodeReport]
    let renders: [RenderReport]
    let checks: [String]
}

func diagnosticSample(frame: Int, channel: Int, frames: Int, rate: Double) -> Float {
    let silent = frame < 97 || frame >= frames - 113 || (800..<971).contains(frame)
    return silent ? 0 : Float(0.2 * sin(Double(frame) * 2 * .pi * (channel == 0 ? 997 : 1499) / rate))
}

func makeFixtures(in directory: URL) throws -> (fixtures: [Fixture], mp3Status: String) {
    let definitions: [(String, Double, Int, Int, AudioFormatID, String)] = [
        ("pcm44-mono", 44_100, 1, 16_937, kAudioFormatLinearPCM, "caf"),
        ("pcm96-stereo", 96_000, 2, 31_013, kAudioFormatLinearPCM, "caf"),
        ("alac48-stereo", 48_000, 2, 14_999, kAudioFormatAppleLossless, "m4a"),
        ("flac44-stereo", 44_100, 2, 19_133, kAudioFormatFLAC, "flac"),
        ("aac44-mono", 44_100, 1, 17_777, kAudioFormatMPEG4AAC, "m4a"),
        ("aac48-stereo", 48_000, 2, 18_401, kAudioFormatMPEG4AAC, "m4a"),
        ("cadence-and-silence", 44_100, 1, 270_001, kAudioFormatLinearPCM, "caf")
    ]
    var fixtures: [Fixture] = []
    for (name, rate, channels, frames, codec, ext) in definitions {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: AVAudioChannelCount(channels)),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let samples = buffer.floatChannelData else { throw EngineProbeFailure.check("fixture allocation") }
        buffer.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<channels {
            for frame in 0..<frames {
                // Diagnostic tones with deliberate leading/trailing and interior
                // silence. Never trim samples based on their amplitude.
                samples[channel][frame] = diagnosticSample(frame: frame, channel: channel, frames: frames, rate: rate)
            }
        }
        var settings: [String: Any] = [AVFormatIDKey: codec, AVSampleRateKey: rate,
                                      AVNumberOfChannelsKey: channels]
        if codec == kAudioFormatLinearPCM {
            settings[AVLinearPCMBitDepthKey] = 32
            settings[AVLinearPCMIsFloatKey] = true
            settings[AVLinearPCMIsNonInterleaved] = false
        } else if codec == kAudioFormatMPEG4AAC {
            settings[AVEncoderBitRateKey] = 128_000
        } else {
            settings[AVEncoderBitDepthHintKey] = 24
        }
        let url = directory.appending(path: name + "." + ext)
        do {
            let writer = try AVAudioFile(forWriting: url, settings: settings)
            try writer.write(from: buffer)
        } catch {
            throw EngineProbeFailure.check("write fixture \(name): \(error)")
        } // Close and finalize compressed packet tables before opening a reader.
        fixtures.append(Fixture(name: name, url: url, rate: rate, channels: channels, frames: frames))
    }
    // This is an encoder capability check, never a claim about MP3 decoding.
    var mp3Status = "not tested: system MP3 encoder unavailable; no authorized MP3 fixture supplied"
    do {
        let source = try AVAudioFile(forReading: fixtures[0].url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 20_000) else {
            throw EngineProbeFailure.check("MP3 fixture allocation")
        }
        try source.read(into: buffer)
        let url = directory.appending(path: "mp3-encoder-probe.mp3")
        do {
            let writer = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEGLayer3, AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000
            ])
            try writer.write(from: buffer)
        }
        _ = try AVAudioFile(forReading: url)
        fixtures.insert(Fixture(name: "mp3-44-mono", url: url, rate: 44_100, channels: 1,
                                frames: Int(buffer.frameLength)), at: fixtures.count - 1)
        mp3Status = "generated and decoded locally"
    } catch {
        let ns = error as NSError
        mp3Status += " (" + ns.domain + ":" + String(ns.code) + ")"
    }
    return (fixtures, mp3Status)
}

/// Independent native-rate oracle checks decoder alignment and lossless payload,
/// before the streaming path is compared with different converter partitions.
func verifyNativeDecode(_ fixture: Fixture) throws -> NativeDecodeReport {
    let file = try AVAudioFile(forReading: fixture.url)
    try require(file.length == fixture.frames, "native file duration mismatch: \(fixture.name)")
    guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048) else {
        throw EngineProbeFailure.check("native oracle allocation")
    }
    var cursor = 0
    var maximumError: Float = 0
    var squaredError = 0.0
    while file.framePosition < file.length {
        try file.read(into: buffer, frameCount: min(2048, AVAudioFrameCount(file.length - file.framePosition)))
        try require(buffer.frameLength > 0, "native decoder stalled")
        guard let samples = buffer.floatChannelData else { throw EngineProbeFailure.check("native channels") }
        for channel in 0..<fixture.channels {
            for frame in 0..<Int(buffer.frameLength) {
                let value = samples[channel][frame]
                try require(value.isFinite, "non-finite native decode")
                let expected = diagnosticSample(frame: cursor + frame, channel: channel,
                                                frames: fixture.frames, rate: fixture.rate)
                let error = abs(value - expected)
                maximumError = max(maximumError, error)
                squaredError += Double(error) * Double(error)
            }
        }
        cursor += Int(buffer.frameLength)
    }
    try require(cursor == fixture.frames, "native decoder dropped or padded content")
    let rms = sqrt(squaredError / Double(cursor * fixture.channels))
    let lossy = fixture.name.hasPrefix("aac") || fixture.name.hasPrefix("mp3")
    try require(maximumError <= (lossy ? 0.08 : 0.000_002) && rms <= (lossy ? 0.01 : 0.000_002),
                "native payload/priming error \(fixture.name): max=\(maximumError), rms=\(rms)")
    return NativeDecodeReport(name: fixture.name, frames: cursor, maximumSampleError: maximumError, rmsError: rms)
}

func connectProbe(_ engine: AVAudioEngine, _ source: AVAudioNode, _ destination: AVAudioNode,
                  _ format: AVAudioFormat) throws {
    if #available(macOS 27.0, iOS 27.0, *) { try engine.connectNode(source, to: destination, format: format) }
    else { engine.connect(source, to: destination, format: format) }
}

/// Offline owner is serial. The callback only enters the fixed C bridge. A source
/// callback is a candidate observation; only successful output render promotes it.
final class ProbeBridgeOwner {
    let pointer: OpaquePointer

    init(capacity: UInt32) throws {
        guard let pointer = KlangProbeCreate(capacity) else { throw EngineProbeFailure.check("bridge allocation") }
        self.pointer = pointer
    }

    deinit { KlangProbeDestroy(pointer) }
}

final class RenderHarness {
    let engine = AVAudioEngine()
    let bridgeOwner: ProbeBridgeOwner
    var bridge: OpaquePointer { bridgeOwner.pointer }
    let output: AVAudioPCMBuffer
    let source: AVAudioSourceNode
    let format: AVAudioFormat
    private(set) var lastRenderStatus: Int?
    static let quantum: AVAudioFrameCount = 257

    init(rate: Double, observationCapacity: UInt32 = 256) throws {
        let owner = try ProbeBridgeOwner(capacity: observationCapacity)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: Self.quantum) else {
            throw EngineProbeFailure.check("render allocation")
        }
        self.bridgeOwner = owner
        self.format = format
        self.output = output
        source = AVAudioSourceNode(format: format) { _, timestamp, frames, data in
            KlangProbeRender(owner.pointer, Int64(timestamp.pointee.mSampleTime), frames, data)
        }
        do {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: Self.quantum)
            engine.attach(source)
            try connectProbe(engine, source, engine.mainMixerNode, format)
            try connectProbe(engine, engine.mainMixerNode, engine.outputNode, format)
            try engine.start()
        } catch {
            engine.stop()
            throw error
        }
    }

    deinit { engine.stop() }

    func drain() -> [KlangProbeSpan] {
        var result: [KlangProbeSpan] = []
        var span = KlangProbeSpan()
        while KlangProbePop(bridge, &span) { result.append(span) }
        return result
    }

    func render(_ frames: AVAudioFrameCount) throws -> [KlangProbeSpan] {
        let start = engine.manualRenderingSampleTime
        let sourceFailures = KlangProbeSourceFailures(bridge)
        do {
            let status = try engine.renderOffline(frames, to: output)
            lastRenderStatus = status.rawValue
            try require(status == .success, "render status: \(status.rawValue)")
            // Mixer output may succeed despite an upstream source error. Source
            // spans remain candidates until BOTH source and output are confirmed.
            try require(KlangProbeSourceFailures(bridge) == sourceFailures, "upstream source failed")
            try require(output.frameLength == frames && engine.manualRenderingSampleTime == start + Int64(frames),
                        "output timeline mismatch")
            let spans = drain()
            try require(spans.allSatisfy { $0.outputStart >= start &&
                $0.outputStart + Int64($0.frames) <= start + Int64(frames) }, "candidate outside successful output")
            return spans
        } catch {
            _ = drain() // No candidates from a failed render enter history.
            // Production must close this epoch and create an explicit coverage gap.
            throw error
        }
    }
}

/// Small control-side cadence oracle. It consumes only confirmed C observations,
/// splits at exact sample deadlines and token boundaries, and coalesces each run.
struct DeliveryProbe {
    let deadlineFrames: Int64
    var currentToken: UInt64 = 0
    var pendingFrames: Int64 = 0
    var confirmedFrames: Int64 = 0
    var checkpoints: [Int64] = []
    var boundaries: [Int64] = []
    var maximumBatch: Int64 = 0

    mutating func consume(_ span: KlangProbeSpan) throws {
        try require(span.kind == 1, "unexpected underrun or muted slot")
        if currentToken != span.token {
            flush(at: span.outputStart)
            currentToken = span.token
            boundaries.append(span.outputStart)
        }
        var cursor = span.outputStart
        var remaining = Int64(span.frames)
        while remaining > 0 {
            let count = min(remaining, deadlineFrames - pendingFrames)
            pendingFrames += count
            confirmedFrames += count
            remaining -= count
            cursor += count
            if pendingFrames == deadlineFrames { flush(at: cursor) }
        }
    }

    mutating func flush(at tick: Int64) {
        if pendingFrames > 0 {
            maximumBatch = max(maximumBatch, pendingFrames)
            checkpoints.append(tick)
            pendingFrames = 0
        }
    }
}

struct Oracle {
    let fixture: Fixture
    let samples: [[Float]]
    let report: DecodeReport
    var count: Int { samples[0].count }
}

func makeOracle(_ fixture: Fixture, format: AVAudioFormat) throws -> Oracle {
    let stream = try PCMStream(url: fixture.url, format: format, chunk: 997)
    var samples: [[Float]] = [[], []]
    while let buffer = try stream.next() {
        try require(samples[0].count + Int(buffer.frameLength) < 1_000_000, "fixture oracle size cap")
        guard let data = buffer.floatChannelData else { throw EngineProbeFailure.check("oracle channels") }
        for channel in 0..<2 {
            samples[channel].append(contentsOf: UnsafeBufferPointer(start: data[channel], count: Int(buffer.frameLength)))
        }
    }
    try require(stream.inputFrames == Int64(fixture.frames), "decoder did not preserve generated frame count: \(fixture.name)")
    let ideal = Double(fixture.frames) * format.sampleRate / fixture.rate
    try require(abs(Double(samples[0].count) - ideal) <= 1, "normalized duration/priming mismatch: \(fixture.name)")
    try require(samples.allSatisfy { $0.allSatisfy(\.isFinite) }, "non-finite decoded samples")
    return Oracle(fixture: fixture, samples: samples, report: DecodeReport(name: fixture.name,
        sourceRate: fixture.rate, channels: fixture.channels, generatedFrames: fixture.frames,
        fileLength: stream.file.length, readFrames: stream.inputFrames, normalizedFrames: samples[0].count))
}

func runMixed(_ fixtures: [Fixture], rate: Double, chunk: AVAudioFrameCount, injectGap: Bool) throws -> RenderReport {
    let harness = try RenderHarness(rate: rate)
    let oracles = try fixtures.map { try makeOracle($0, format: harness.format) }
    let total = oracles.reduce(0) { $0 + $1.count }
    var producerTrack = 0
    var producerFrame: UInt64 = 0
    var decoder: PCMStream? = try PCMStream(url: fixtures[0].url, format: harness.format, chunk: chunk)
    // The negative control changes samples only: seven-frame delay of the second
    // track, preserving valid token, normalized cursor and total frame count.
    var delayCarry = [[Float](repeating: 0, count: 7), [Float](repeating: 0, count: 7)]
    var maximumPending = 0
    var delivery = DeliveryProbe(deadlineFrames: Int64(rate * 5))
    var cursor = 0
    var oracleTrack = 0
    var oracleFrame = 0
    var maximumError: Float = 0
    var attributedFrames: Int64 = 0
    var expectedBoundaries: [Int64] = []
    var boundary = Int64(0)
    for oracle in oracles { expectedBoundaries.append(boundary); boundary += Int64(oracle.count) }

    while cursor < total {
        while KlangProbePending(harness.bridge) < 4, let current = decoder {
            if let buffer = try current.next() {
                guard let samples = buffer.floatChannelData else { throw EngineProbeFailure.check("PCM channels") }
                if injectGap && producerTrack == 1 {
                    for channel in 0..<2 {
                        for frame in 0..<Int(buffer.frameLength) {
                            let index = Int((producerFrame + UInt64(frame)) % 7)
                            let original = samples[channel][frame]
                            samples[channel][frame] = delayCarry[channel][index]
                            delayCarry[channel][index] = original
                        }
                    }
                }
                try require(KlangProbeEnqueue(harness.bridge, samples[0], samples[1], buffer.frameLength,
                    UInt64(producerTrack + 1), producerFrame, 1), "PCM enqueue failed")
                producerFrame += UInt64(buffer.frameLength)
            } else {
                try require(producerFrame == UInt64(oracles[producerTrack].count), "chunk-dependent frame count")
                producerTrack += 1
                producerFrame = 0
                decoder = producerTrack < fixtures.count ?
                    try PCMStream(url: fixtures[producerTrack].url, format: harness.format, chunk: chunk) : nil
            }
            maximumPending = max(maximumPending, Int(KlangProbePending(harness.bridge)) * Int(chunk))
        }
        let count = min(Int(RenderHarness.quantum), total - cursor)
        let spans = try harness.render(AVAudioFrameCount(count))
        try require(KlangProbeLostFrames(harness.bridge) == 0, "unexpected observation overflow")
        guard let actual = harness.output.floatChannelData else { throw EngineProbeFailure.check("output channels") }
        for frame in 0..<count {
            while oracleFrame == oracles[oracleTrack].count { oracleTrack += 1; oracleFrame = 0 }
            for channel in 0..<2 {
                let value = actual[channel][frame]
                try require(value.isFinite, "non-finite output")
                maximumError = max(maximumError, abs(value - oracles[oracleTrack].samples[channel][oracleFrame]))
            }
            oracleFrame += 1
        }
        // Check every observed frame's identity and source coordinate independently
        // of sample values, including content silence and seams inside one quantum.
        for span in spans {
            try require(span.outputStart == attributedFrames, "observation hole/overlap")
            guard span.token > 0 && span.token <= UInt64(oracles.count) else {
                throw EngineProbeFailure.check("unexpected source token")
            }
            let track = Int(span.token - 1)
            try require(span.outputStart == expectedBoundaries[track] + Int64(span.sourceStart) &&
                        span.sourceStart + UInt64(span.frames) <= UInt64(oracles[track].count), "wrong source mapping")
            attributedFrames += Int64(span.frames)
            try delivery.consume(span)
        }
        cursor += count
    }
    delivery.flush(at: Int64(total))
    try require(maximumError <= 0.000_01, "sample mismatch \(maximumError)")
    try require(attributedFrames == Int64(total) && delivery.confirmedFrames == Int64(total), "unconfirmed frames")
    try require(delivery.boundaries == expectedBoundaries, "boundary is not first incoming frame")
    try require(delivery.maximumBatch <= Int64(rate * 5), "checkpoint exceeded five rendered seconds")
    guard let finalBoundary = expectedBoundaries.last else { throw EngineProbeFailure.check("no fixtures") }
    try require(delivery.checkpoints.contains(finalBoundary + Int64(rate * 5)), "missing sample deadline")
    // A drain beyond declared EOF must be silence and must have no positive credit.
    let tail = try harness.render(64)
    try require(tail.allSatisfy { $0.kind == 2 }, "EOF incorrectly attributed to a track")
    for channel in 0..<2 {
        try require((0..<64).allSatisfy { harness.output.floatChannelData?[channel][$0] == 0 }, "nonzero EOF tail")
    }
    return RenderReport(rate: rate, decodeChunk: Int(chunk), renderedFrames: total,
        confirmedPositiveFrames: delivery.confirmedFrames, boundaryTicks: delivery.boundaries,
        checkpointTicks: delivery.checkpoints, maximumCheckpointFrames: delivery.maximumBatch,
        maximumSampleError: maximumError, maximumPendingPCMFrames: maximumPending,
        bridgeAllocatedBytes: KlangProbeAllocatedBytes(), decodes: oracles.map(\.report))
}

func enqueueConstant(_ harness: RenderHarness, frames: Int, value: Float, gain: Float = 1) throws {
    let samples = [Float](repeating: value, count: frames)
    try samples.withUnsafeBufferPointer { data in
        try require(KlangProbeEnqueue(harness.bridge, data.baseAddress, data.baseAddress, UInt32(frames), 1, 0, gain),
                    "constant enqueue")
    }
}

func runObservationChecks() throws -> [String] {
    var checks: [String] = []
    do {
        let harness = try RenderHarness(rate: 48_000)
        let starved = try harness.render(257)
        try require(starved.count == 1 && starved[0].kind == 2 && starved[0].frames == 257, "underrun credit")
        try enqueueConstant(harness, frames: 257, value: 0.25)
        let resumed = try harness.render(257)
        try require(resumed.count == 1 && resumed[0].outputStart == 257 && resumed[0].sourceStart == 0 &&
                    resumed[0].kind == 1, "underrun source advanced")
        checks.append("underrun: explicit 257-frame gap, source resumes at frame zero")
    }
    do {
        let harness = try RenderHarness(rate: 48_000)
        try enqueueConstant(harness, frames: 257, value: 0)
        let silent = try harness.render(257)
        try require(silent.count == 1 && silent[0].kind == 1 && silent[0].frames == 257, "content silence lost")
        try enqueueConstant(harness, frames: 257, value: 0.25, gain: 0)
        let muted = try harness.render(257)
        try require(muted.count == 1 && muted[0].kind == 3 && muted[0].frames == 257, "zero gain credited")
        try require((0..<257).allSatisfy { harness.output.floatChannelData?[0][$0] == 0 }, "muted output")
        checks.append("content silence credited at positive gain; zero gain excluded")
    }
    do {
        let harness = try RenderHarness(rate: 48_000, observationCapacity: 1)
        try enqueueConstant(harness, frames: 1024, value: 0.25)
        // Deliberately withhold the consumer, independently of PCM starvation.
        for _ in 0..<3 {
            let status = try harness.engine.renderOffline(257, to: harness.output)
            try require(status == .success, "overflow output render")
        }
        let spans = harness.drain()
        try require(spans.count == 1 && spans[0].outputStart == 0 &&
                    KlangProbeFirstLostTick(harness.bridge) == 257 && KlangProbeLostFrames(harness.bridge) == 514,
                    "overflow is not explicit")
        let afterLoss = try harness.render(100)
        try require(afterLoss.isEmpty && KlangProbeLostFrames(harness.bridge) == 614, "overflow falsely recovered")
        checks.append("observation overflow: bounded ring, sticky loss at tick 257, no fabricated tail")
    }
    do {
        let harness = try RenderHarness(rate: 48_000)
        try enqueueConstant(harness, frames: 257, value: 0.25)
        var failed = false
        do { _ = try harness.render(258) } catch { failed = true }
        try require(failed && harness.engine.manualRenderingSampleTime == 0, "invalid output request credited")
        try require(harness.drain().isEmpty, "failed render retained observations")
        checks.append("failed output request: no confirmed frames or retained candidates")
    }
    do {
        let harness = try RenderHarness(rate: 48_000)
        try enqueueConstant(harness, frames: 257, value: 0.25)
        KlangProbeFailNextRender(harness.bridge)
        var failed = false
        do { _ = try harness.render(257) } catch { failed = true }
        try require(failed && harness.drain().isEmpty, "failed source candidates promoted")
        checks.append("source error after supplying candidates: engine status \(harness.lastRenderStatus ?? -1), source failure detected, candidates discarded, epoch closed")
    }
    return checks
}

#if !FRAME_MAPPING_PROBE && !COMMAND_FENCE_PROBE
@main
enum EngineAdapterProbe {
    static func main() {
        do {
            let directory = URL.temporaryDirectory.appending(path: "klang-engine-fixtures-" + UUID().uuidString,
                                                             directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let generated = try makeFixtures(in: directory)
            let nativeDecodes = try generated.fixtures.map(verifyNativeDecode)
            var renders: [RenderReport] = []
            for rate in [44_100.0, 48_000.0, 96_000.0] {
                for chunk: AVAudioFrameCount in [509, 1024] {
                    renders.append(try runMixed(generated.fixtures, rate: rate, chunk: chunk,
                        injectGap: CommandLine.arguments.contains("--inject-gap")))
                }
            }
            let checks = try runObservationChecks()
            let report = ProbeReport(scope: "Offline actual AVAudioEngine output and synthetic fixtures only; no device or production activation",
                                     mp3FixtureStatus: generated.mp3Status, nativeDecodes: nativeDecodes,
                                     renders: renders, checks: checks)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(report), as: UTF8.self))
        } catch {
            FileHandle.standardError.write(Data(("EngineAdapterProbe failed: \(error)\n").utf8))
            exit(1)
        }
    }
}
#endif
