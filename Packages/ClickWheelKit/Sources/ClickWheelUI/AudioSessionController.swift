#if os(iOS)
import AVFAudio

/// The decoder and all session operations run serially off the UI thread.
/// Revisions discard obsolete requests from rapid taps and track changes.
actor AudioSessionController {
    private var latest = 0
    private var player: AVAudioPlayer?
    private var lastSeek = 0

    func play(url: URL, delegate: Playback, from seconds: Double, revision: Int) throws -> ObjectIdentifier? {
        guard revision > latest else { return nil }
        latest = revision
        player?.stop()
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .default)
        try audio.setActive(true)
        let next = try AVAudioPlayer(contentsOf: url)
        next.delegate = delegate
        next.currentTime = seconds
        player = next
        guard next.play() else { throw CocoaError(.fileReadCorruptFile) }
        return ObjectIdentifier(next)
    }

    func pause(revision: Int) {
        guard revision > latest else { return }
        latest = revision
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func seek(_ time: Double, revision: Int, sequence: Int) {
        guard revision == latest, sequence > lastSeek else { return }
        lastSeek = sequence
        player?.currentTime = time
    }

    func time(revision: Int) -> Double? {
        guard latest == revision else { return nil }
        return player?.currentTime
    }
}
#endif
