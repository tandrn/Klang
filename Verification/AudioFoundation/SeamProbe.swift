import AVFAudio
import Foundation

// An isolated offline experiment, not the application's playback engine.
// Constant diagnostic samples are created locally; nothing is sent to an audio device.
enum ProbeError: Error {
    case allocation
    case renderStatus(Int)
    case noProgress
    case incorrectSamples(rate: Double, channels: Int, source: String, maximumError: Float)
}

struct ProbeResult: Codable {
    let sampleRate: Double
    let channels: Int
    let source: String
    let firstFrames: Int
    let secondFrames: Int
    let verifiedFrames: Int
    let maximumAbsoluteError: Float
}

func amplitude(second: Bool, channel: Int) -> Float {
    second ? -0.25 - Float(channel) * 0.125 : 0.125 + Float(channel) * 0.125
}

func connect(_ engine: AVAudioEngine, _ source: AVAudioNode, to destination: AVAudioNode,
             format: AVAudioFormat) throws {
    if #available(macOS 27.0, iOS 27.0, *) {
        try engine.connectNode(source, to: destination, format: format)
    } else {
        engine.connect(source, to: destination, format: format)
    }
}

func makeBuffer(format: AVAudioFormat, frames: Int, second: Bool) throws -> AVAudioPCMBuffer {
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
          let samples = buffer.floatChannelData else { throw ProbeError.allocation }
    buffer.frameLength = AVAudioFrameCount(frames)
    for channel in 0..<Int(format.channelCount) {
        for frame in 0..<frames { samples[channel][frame] = amplitude(second: second, channel: channel) }
    }
    return buffer
}

func runProbe(rate: Double, channels: Int, useFiles: Bool, directory: URL, injectGap: Bool) throws -> ProbeResult {
    let firstFrames = 1_003, secondFrames = 1_549, tailFrames = 64
    let totalFrames = firstFrames + secondFrames + tailFrames
    let chunk: AVAudioFrameCount = 257 // Neither seam nor end aligns with render quanta.
    guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: AVAudioChannelCount(channels)),
          let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
        throw ProbeError.allocation
    }
    let buffers = try [makeBuffer(format: format, frames: firstFrames, second: false),
                       makeBuffer(format: format, frames: secondFrames, second: true)]
    let engine = AVAudioEngine()
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: chunk)
    let player = AVAudioPlayerNode()
    let equalizer = AVAudioUnitEQ(numberOfBands: 10)
    equalizer.bypass = true // This experiment does not test the EQ frequency response.
    engine.attach(player)
    engine.attach(equalizer)
    try connect(engine, player, to: equalizer, format: format)
    try connect(engine, equalizer, to: engine.mainMixerNode, format: format)
    // Pin every edge, including mixer output: implicit mono/stereo mixing changes gain.
    try connect(engine, engine.mainMixerNode, to: engine.outputNode, format: format)
    defer { engine.stop() }

    var files: [AVAudioFile] = []
    if useFiles {
        for (index, buffer) in buffers.enumerated() {
            let url = directory.appending(path: "probe-\(rate)-\(channels)-\(index).caf")
            do {
                var settings = format.settings
                settings[AVLinearPCMIsNonInterleaved] = false
                let writer = try AVAudioFile(forWriting: url, settings: settings)
                try writer.write(from: buffer)
            }
            let file = try AVAudioFile(forReading: url)
            files.append(file)
            player.scheduleFile(file, at: nil)
        }
    } else {
        for (index, buffer) in buffers.enumerated() {
            if injectGap, index == 1 {
                guard let gap = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 7),
                      let samples = gap.floatChannelData else { throw ProbeError.allocation }
                gap.frameLength = 7
                for channel in 0..<channels {
                    for frame in 0..<7 { samples[channel][frame] = 0 }
                }
                player.scheduleBuffer(gap, at: nil)
            }
            player.scheduleBuffer(buffer, at: nil)
        }
    }
    try engine.start()
    if #available(macOS 27.0, iOS 27.0, *) {
        try player.playAudio()
    } else {
        player.play()
    }

    let maximumError = try withExtendedLifetime(files) {
        var verified = 0
        var maximumError: Float = 0
        var stalledRenders = 0
        while verified < totalFrames {
            let requested = min(chunk, AVAudioFrameCount(totalFrames - verified))
            let status = try engine.renderOffline(requested, to: output)
            guard status == .success else { throw ProbeError.renderStatus(status.rawValue) }
            guard let samples = output.floatChannelData else { throw ProbeError.allocation }
            guard output.frameLength > 0 else {
                stalledRenders += 1
                guard stalledRenders < 10 else { throw ProbeError.noProgress }
                continue
            }
            stalledRenders = 0
            for frame in 0..<Int(output.frameLength) {
                let absolute = verified + frame
                for channel in 0..<channels {
                    let expected: Float = absolute < firstFrames
                        ? amplitude(second: false, channel: channel)
                        : absolute < firstFrames + secondFrames
                            ? amplitude(second: true, channel: channel) : 0
                    let actual = samples[channel][frame]
                    guard actual.isFinite else {
                        throw ProbeError.incorrectSamples(rate: rate, channels: channels,
                            source: useFiles ? "file" : "buffer", maximumError: .infinity)
                    }
                    maximumError = max(maximumError, abs(actual - expected))
                }
            }
            verified += Int(output.frameLength)
        }
        return maximumError
    }
    guard maximumError <= 0.000_001 else {
        throw ProbeError.incorrectSamples(rate: rate, channels: channels,
            source: useFiles ? "file" : "buffer", maximumError: maximumError)
    }
    return ProbeResult(sampleRate: rate, channels: channels, source: useFiles ? "file" : "buffer",
        firstFrames: firstFrames, secondFrames: secondFrames, verifiedFrames: totalFrames,
        maximumAbsoluteError: maximumError)
}

func main() throws {
    let directory = URL.temporaryDirectory.appending(path: "klang-seam-" + UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    var results: [ProbeResult] = []
    let injectGap = CommandLine.arguments.contains("--inject-gap")
    for rate in [44_100.0, 48_000.0, 96_000.0] {
        for channels in [1, 2] {
            for useFiles in [false, true] {
                results.append(try runProbe(rate: rate, channels: channels, useFiles: useFiles,
                                           directory: directory, injectGap: injectGap))
            }
        }
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(results), as: UTF8.self))
}

do {
    try main()
} catch {
    FileHandle.standardError.write(Data(("SeamProbe failed: \(error)\n").utf8))
    exit(1)
}
