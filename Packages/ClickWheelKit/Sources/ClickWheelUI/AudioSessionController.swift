#if os(iOS)
import AVFAudio

/// The decoder and all session operations run serially off the UI thread.
/// Revisions discard obsolete requests from rapid taps and track changes.
actor AudioSessionController {
    private var latest = 0
    private var player: AVAudioPlayer?
    private var tags: [String: [String]] = [:]
    private var mode = GainMode.off
    func updateGain(_ value: GainMode) {
        mode = value
        player?.setVolume(mode.volume(tags), fadeDuration: 0.25)
    }
    private var lastSeek = 0

    func play(url: URL, delegate: Playback, from seconds: Double, revision: Int) throws -> ObjectIdentifier? {
        guard revision > latest else { return nil }
        latest = revision
        player?.stop()
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .default)
        try audio.setActive(true)
        let next = try AVAudioPlayer(contentsOf: url)
        tags = url.pathExtension.lowercased() == "flac" ? (try? FLACComments.read(url)) ?? [:] : [:]
        mode = GainMode(rawValue: UserDefaults.standard.string(forKey: "gainMode") ?? "") ?? .off
        next.volume = mode.volume(tags)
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

    func seek(_ time: Double, revision: Int, sequence: Int, continuous: Bool) async -> Double? {
        guard revision == latest, sequence > lastSeek, let player else { return nil }
        lastSeek = sequence
        if player.isPlaying {
            player.setVolume(0, fadeDuration: 0.015)
            try? await Task.sleep(for: .milliseconds(24))
            guard revision == latest, sequence == lastSeek else { return nil }
            player.pause()
        }
        // Keep the decoder silent between successive wheel ticks.
        if continuous { try? await Task.sleep(for: .milliseconds(145)) }
        guard revision == latest, sequence == lastSeek else { return nil }
        player.volume = 0
        player.currentTime = time
        player.prepareToPlay()
        guard player.play() else { return nil }
        player.setVolume(mode.volume(tags), fadeDuration: 0.024)
        return player.currentTime
    }

    func time(revision: Int) -> Double? {
        guard latest == revision else { return nil }
        return player?.currentTime
    }
}
#endif
