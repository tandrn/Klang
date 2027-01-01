#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import AVFAudio
import CryptoKit
import Foundation

/// Control-side preparation. No full-track PCM cache.
/// This deliberately expensive reference path establishes exact coordinates
/// before playback. Empty decodes fail instead of producing a zero denominator.
struct PreparedPass {
    enum Work: Sendable { case fingerprint, preflight, seek, read, input }
    typealias CancellationCheck = @Sendable (Work) throws -> Void
    let url: URL
    let domain: PassFrameDomain

    private init(url: URL, domain: PassFrameDomain) {
        self.url = url
        self.domain = domain
    }

    static func prepare(url: URL, rate: UInt32, passID: UUID = UUID(),
                        check: @escaping CancellationCheck = { _ in try Task.checkCancellation() }) throws -> PreparedPass {
        guard (1...1_536_000).contains(rate),
              let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 2) else {
            throw PassFrameDomain.Failure.invalidDomain
        }
        let digest = try fingerprint(url, check: check)
        let stream = try PCMStream(url: url, format: format, chunk: 997, checkInput: { try check(.input) })
        while true {
            try check(.preflight)
            if try stream.next() == nil { break }
        }
        try require(stream.ended && stream.inputFrames == stream.file.length, "preflight did not reach decoder EOF")
        let finalDigest = try fingerprint(url, check: check)
        try require(finalDigest == digest, "media changed during preflight")
        return try PreparedPass(url: url, domain: PassFrameDomain(passID: passID, mediaSHA256: digest,
            sampleRate: rate, frameCount: stream.outputFrames))
    }

    func rebound(to id: UUID) throws -> PreparedPass {
        try PreparedPass(url: url, domain: PassFrameDomain(passID: id, mediaSHA256: domain.mediaSHA256,
            sampleRate: domain.sampleRate, frameCount: domain.frameCount))
    }

    static func restore(url: URL, checkpoint: PassCheckpoint,
                        check: @escaping CancellationCheck = { _ in try Task.checkCancellation() }) throws -> PreparedPass {
        let prepared = try prepare(url: url, rate: checkpoint.domain.sampleRate, passID: checkpoint.domain.passID, check: check)
        guard prepared.domain == checkpoint.domain else { throw PassFrameDomain.Failure.incompatibleCheckpoint }
        return prepared
    }

    /// Bounded 64 KiB file hashing. Source assets must remain immutable under the
    /// control owner while a reader is active; staged deletion/leases are a later gate.
    static func fingerprint(_ url: URL, check: CancellationCheck = { _ in try Task.checkCancellation() }) throws -> String {
        try check(.fingerprint)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 65_536), !data.isEmpty {
            try check(.fingerprint)
            hash.update(data: data)
        }
        try check(.fingerprint)
        return hash.finalize().map { String($0, radix: 16).leftPaddedHex }.joined()
    }
}

private extension String {
    var leftPaddedHex: String { count == 1 ? "0" + self : self }
}

/// Borrowed PCM, valid until the next reader.next(). Only sourceRange belongs to
/// the pass; buffer prefix frames were decoded to rebuild SRC state and are skipped.
struct PassPCMBlock {
    let buffer: AVAudioPCMBuffer
    let offset: Int
    let sourceRange: Range<Int64>
    var count: Int { Int(sourceRange.upperBound - sourceRange.lowerBound) }
}

/// One serial control owner. Seek replays a fresh decoder/converter from origin
/// and drops exactly the saved pass prefix. It never seeks encoded packets or
/// converts a saved position through native/output sample rates.
final class PassPCMReader {
    let prepared: PreparedPass
    private let stream: PCMStream
    private let check: PreparedPass.CancellationCheck
    private var pending: AVAudioPCMBuffer?
    private var offset = 0
    // Supply cursor only. A checkpoint for History must use output-confirmed spans.
    private(set) var decodedPosition: Int64
    private(set) var reachedEOF = false

    init(prepared: PreparedPass, checkpoint: PassCheckpoint, chunk: AVAudioFrameCount,
         check: @escaping PreparedPass.CancellationCheck = { _ in try Task.checkCancellation() }) throws {
        try check(.seek)
        guard checkpoint.domain == prepared.domain else { throw PassFrameDomain.Failure.incompatibleCheckpoint }
        try prepared.domain.validate(position: checkpoint.frame)
        try require(chunk > 0 && chunk <= 1024, "reader chunk outside bounded bridge capacity")
        let digest = try PreparedPass.fingerprint(prepared.url, check: check)
        try require(digest == prepared.domain.mediaSHA256, "media changed before replay")
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(prepared.domain.sampleRate), channels: 2) else {
            throw PassFrameDomain.Failure.invalidDomain
        }
        self.prepared = prepared
        self.check = check
        self.stream = try PCMStream(url: prepared.url, format: format, chunk: chunk, checkInput: { try check(.input) })
        self.decodedPosition = checkpoint.frame
        var remaining = try stream.positionPCM(at: checkpoint.frame) ? 0 : checkpoint.frame
        while remaining > 0 {
            try check(.seek)
            guard let buffer = try stream.next() else { throw EngineProbeFailure.check("EOF before seek target") }
            let count = Int64(buffer.frameLength)
            if remaining < count {
                pending = buffer
                offset = Int(remaining)
                remaining = 0
            } else { remaining -= count }
        }
        if decodedPosition == prepared.domain.frameCount {
            try require(pending == nil, "terminal seek has trailing PCM")
            try validateEOF()
        }
    }

    func next() throws -> PassPCMBlock? {
        try check(.read)
        if reachedEOF { return nil }
        if decodedPosition == prepared.domain.frameCount { try validateEOF(); return nil }
        let buffer: AVAudioPCMBuffer
        if let saved = pending { buffer = saved; pending = nil }
        else {
            guard let decoded = try stream.next() else { throw EngineProbeFailure.check("early replay EOF") }
            buffer = decoded
        }
        let count = Int64(buffer.frameLength) - Int64(offset)
        try require(count > 0 && count <= prepared.domain.frameCount - decodedPosition, "replay exceeds fixed duration")
        let block = PassPCMBlock(buffer: buffer, offset: offset, sourceRange: decodedPosition..<(decodedPosition + count))
        offset = 0
        decodedPosition += count
        return block
    }

    private func validateEOF() throws {
        try check(.read)
        let tail = try stream.next()
        try require(tail == nil && stream.ended && stream.outputFrames == prepared.domain.frameCount,
                    "replay EOF differs from fixed duration")
        reachedEOF = true
    }
}
#endif
