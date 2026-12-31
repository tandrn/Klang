import AVFAudio
import Foundation

enum EngineProbeFailure: Error {
    case check(String)
}

func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw EngineProbeFailure.check(message) }
}

/// Control-side streaming prototype, outside the app target. A fresh converter per
/// file owns its priming and EOS drain. No silence detection or heuristic trimming.
/// Buffer memory is fixed; only the small verification oracle retains full fixtures.
final class PCMStream {
    let file: AVAudioFile
    let converter: AVAudioConverter
    let input: AVAudioPCMBuffer
    let output: AVAudioPCMBuffer
    private(set) var inputFrames: Int64 = 0
    private(set) var outputFrames: Int64 = 0
    private(set) var ended = false
    private var readFailure: (any Error)?

    init(url: URL, format: AVAudioFormat, chunk: AVAudioFrameCount) throws {
        file = try AVAudioFile(forReading: url)
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format),
              let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw EngineProbeFailure.check("converter allocation")
        }
        self.converter = converter
        self.input = input
        self.output = output
        converter.primeMethod = .normal
        // Explicit mono duplication avoids an implicit mixer/downmix gain policy.
        if file.processingFormat.channelCount == 1 { converter.channelMap = [0, 0] }
    }

    func next() throws -> AVAudioPCMBuffer? {
        if ended { return nil }
        // A converter may finish draining with a zero-length EOS buffer.
        for _ in 0..<16 {
            output.frameLength = 0
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { requested, status in
                do {
                    // Reading beyond known AVAudioFile.length can throw eofErr
                    // instead of returning an empty buffer. Still drain the SRC.
                    if self.file.framePosition >= self.file.length {
                        status.pointee = .endOfStream
                        return nil
                    }
                    try self.file.read(into: self.input, frameCount: min(requested, self.input.frameCapacity))
                    if self.input.frameLength == 0 {
                        status.pointee = .endOfStream
                        return nil
                    }
                    self.inputFrames += Int64(self.input.frameLength)
                    status.pointee = .haveData
                    return self.input
                } catch {
                    self.readFailure = EngineProbeFailure.check("read \(self.file.url.lastPathComponent) at \(self.file.framePosition)/\(self.file.length): \(error)")
                    status.pointee = .endOfStream
                    return nil
                }
            }
            if let readFailure { throw readFailure }
            if let conversionError { throw conversionError }
            if status == .error { throw EngineProbeFailure.check("converter status") }
            ended = status == .endOfStream
            outputFrames += Int64(output.frameLength)
            if output.frameLength > 0 { return output }
            if ended { return nil }
        }
        throw EngineProbeFailure.check("converter made no progress")
    }
}
