#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import AVFAudio
import Foundation

struct RefillPacket: Sendable {
    let reader: UUID
    let source: Range<Int64>
    let left: [Float]
    let right: [Float]
    let permit: MediaReadPermit?
}

/// Owns all file/converter/borrowed-buffer state. No bridge or queue access.
/// Only bounded, copied stereo packets leave this actor; at most two readers live.
actor RefillDecoder {
    enum Step: Sendable, Equatable { case open, read, reset, release }
    enum Command: Sendable {
        case open(UUID, URL, UInt32, Int64, UInt32)
        case read(UUID)
        case reset
        case release(UUID)
        var step: Step {
            switch self {
            case .open: .open
            case .read: .read
            case .reset: .reset
            case .release: .release
            }
        }
    }
    enum Reply: Sendable {
        case opened(UUID, String, UInt32, Int64, MediaReadPermit?)
        case packet(RefillPacket?)
        case done
    }
    // Bounded per-epoch cache. PassPCMReader revalidates the full digest on
    // every open, including cache hits, before supplying any sample.
    private var preparedPasses: [PreparedPass] = []
    private var readers: [UUID: PassPCMReader] = [:]
    private var permits: [UUID: MediaReadPermit] = [:]
    private let media: StagedMediaDeletion?
    private let check: PreparedPass.CancellationCheck
    // Latency seam: a result can already exist when cancellation arrives.
    private let beforeReply: (@Sendable (Step) async -> Void)?

    init(media: StagedMediaDeletion? = nil, check: @escaping PreparedPass.CancellationCheck = { _ in try Task.checkCancellation() },
         beforeReply: (@Sendable (Step) async -> Void)? = nil) {
        self.media = media; self.check = check; self.beforeReply = beforeReply
    }

    func execute(_ command: Command) async throws -> Reply {
        // Teardown must release media permits even when the playback task was cancelled.
        if case .reset = command {} else { try Task.checkCancellation() }
        let reply: Reply
        switch command {
        case .reset:
            readers.removeAll()
            let released = Array(permits.values); permits.removeAll()
            for permit in released { await media?.release(permit) }
            reply = .done
        case .release(let id):
            readers[id] = nil
            if let permit = permits.removeValue(forKey: id) { await media?.release(permit) }
            reply = .done
        case .open(let id, let url, let rate, let source, let chunk):
            let permit = try await media?.acquire(url.deletingLastPathComponent().lastPathComponent)
            do {
            try Task.checkCancellation()
            try require(readers[id] == nil && readers.count < 2, "decoder reader admission")
            let extra = check
            let cancellation: PreparedPass.CancellationCheck = { work in
                try Task.checkCancellation(); try permit?.check(); try extra(work)
            }
            let cached = preparedPasses.firstIndex(where: { $0.url == url && $0.domain.sampleRate == rate })
                .map { preparedPasses.remove(at: $0) }
            let reader = try await Self.buildReader(url, id, rate, source, chunk, cached, cancellation)
            try Task.checkCancellation()
            try permit?.check()
            try require(readers[id] == nil && readers.count < 2, "decoder admission changed")
            let prepared = reader.prepared
            if preparedPasses.count == 2 { preparedPasses.removeFirst() }
            preparedPasses.append(prepared)
            readers[id] = reader
            permits[id] = permit
            let domain = prepared.domain
            reply = .opened(domain.passID, domain.mediaSHA256, domain.sampleRate, domain.frameCount, permit)
            } catch {
                if let permit { await media?.release(permit) }
                throw error
            }
        case .read(let id):
            guard let reader = readers[id] else { throw EngineProbeFailure.check("unknown decoder reader") }
            if let block = try reader.next() {
                guard let channels = block.buffer.floatChannelData else { throw EngineProbeFailure.check("decoder channels") }
                let packet = RefillPacket(reader: id, source: block.sourceRange,
                    left: Array(UnsafeBufferPointer(start: channels[0] + block.offset, count: block.count)),
                    right: Array(UnsafeBufferPointer(start: channels[1] + block.offset, count: block.count)),
                    permit: permits[id])
                try Task.checkCancellation(); reply = .packet(packet)
            } else { reply = .packet(nil) }
        }
        await beforeReply?(command.step)
        return reply
    }

    // A cold open must not block reads on the current reader's actor.
    // Transfer the new converter once, before it has any shared references.
    @concurrent private static func buildReader(_ url: URL, _ id: UUID, _ rate: UInt32,
        _ source: Int64, _ chunk: UInt32, _ cached: PreparedPass?,
        _ check: @escaping PreparedPass.CancellationCheck) async throws -> sending PassPCMReader {
        let prepared = try cached?.rebound(to: id) ?? PreparedPass.prepare(url: url, rate: rate, passID: id, check: check)
        let checkpoint = try PassCheckpoint(domain: prepared.domain, frame: source)
        return try PassPCMReader(prepared: prepared, checkpoint: checkpoint, chunk: chunk, check: check)
    }

    var readerCount: Int { readers.count }
}
#endif
