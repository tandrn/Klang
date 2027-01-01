#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import Foundation

/// Verification-only canonical coordinates. A pass never adopts a route's rate.
/// Duration is the number of normalized PCM frames actually drained to EOF.
struct PassFrameDomain: Codable, Equatable {
    let passID: UUID
    let mediaSHA256: String
    let sampleRate: UInt32
    let frameCount: Int64

    enum Failure: Error { case invalidDomain, invalidPosition, overflow, incompatibleCheckpoint }
    enum Rounding { case down, up }

    init(passID: UUID, mediaSHA256: String, sampleRate: UInt32, frameCount: Int64) throws {
        guard (1...1_536_000).contains(sampleRate), frameCount > 0,
              mediaSHA256.utf8.count == 64,
              mediaSHA256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw Failure.invalidDomain
        }
        self.passID = passID
        self.mediaSHA256 = mediaSHA256
        self.sampleRate = sampleRate
        self.frameCount = frameCount
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(passID: values.decode(UUID.self, forKey: .passID),
                      mediaSHA256: values.decode(String.self, forKey: .mediaSHA256),
                      sampleRate: values.decode(UInt32.self, forKey: .sampleRate),
                      frameCount: values.decode(Int64.self, forKey: .frameCount))
    }

    // UI projections only. Neither is used for durable coordinates or EOF.
    var durationSeconds: Double { Double(frameCount) / Double(sampleRate) }
    var qualificationFrames: Int64 { frameCount - frameCount / 4 }

    func validate(position: Int64) throws {
        guard (0...frameCount).contains(position) else { throw Failure.invalidPosition }
    }

    /// User requests clamp to the pass; non-finite requests are rejected. The
    /// resulting integer is saved directly, never converted through seconds again.
    func position(seconds: Double) throws -> Int64 {
        guard seconds.isFinite else { throw Failure.invalidPosition }
        if seconds <= 0 { return 0 }
        if seconds >= durationSeconds { return frameCount }
        let value = (seconds * Double(sampleRate)).rounded(.down)
        // Double(Int64.max) rounds up. Check before any integer conversion.
        guard value < Double(Int64.max) else { throw Failure.overflow }
        return min(frameCount, Int64(value))
    }

    /// Bounds for planning at another rate. Always rescale the original pass
    /// endpoint, never a previous rounded result. These are not decoder offsets
    /// or evidence of heard frames after a downstream route conversion.
    func boundaryBounds(_ frame: Int64, atRate rate: UInt32) throws -> ClosedRange<Int64> {
        try validate(position: frame)
        let lower = try Self.rescale(frame, from: sampleRate, to: rate, rounding: .down)
        let upper = try Self.rescale(frame, from: sampleRate, to: rate, rounding: .up)
        return lower...upper
    }

    static func rescale(_ frame: Int64, from: UInt32, to: UInt32, rounding: Rounding) throws -> Int64 {
        guard frame >= 0, from > 0, to > 0 else { throw Failure.invalidPosition }
        let product = UInt64(frame).multipliedFullWidth(by: UInt64(to))
        guard product.high < UInt64(from) else { throw Failure.overflow }
        let result = UInt64(from).dividingFullWidth(product)
        guard result.quotient <= UInt64(Int64.max) else { throw Failure.overflow }
        let floor = Int64(result.quotient)
        if rounding == .up && result.remainder != 0 {
            guard floor < Int64.max else { throw Failure.overflow }
            return floor + 1
        }
        return floor
    }
}
#endif
