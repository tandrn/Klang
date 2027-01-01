import Foundation

/// Cancellation is read synchronously inside bounded decoder/hash work. The lock
/// protects only one boolean; no I/O, waiting, or audio callback runs under it.
final class MediaReadPermit: @unchecked Sendable {
    let id = UUID()
    let trackID: String
    private let lock = NSLock()
    private var revoked = false

    fileprivate init(trackID: String) { self.trackID = trackID }

    func check() throws {
        try lock.withLock { if revoked { throw CancellationError() } }
        try Task.checkCancellation()
    }

    func revoke() { lock.withLock { revoked = true } }

    // Only the lifecycle owner allocates registered permits.
    static func registered(trackID: String) -> MediaReadPermit { MediaReadPermit(trackID: trackID) }
}
