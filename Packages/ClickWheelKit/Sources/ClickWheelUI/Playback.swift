#if os(iOS)
import AVFoundation
import MediaPlayer
import Observation

@MainActor @Observable
final class Playback: NSObject, AVAudioPlayerDelegate {
    private(set) var current: Track?
    private(set) var playing = false
    private(set) var position = 0.0
    var error: String?
    var onQualified: ((String) -> Void)?
    @ObservationIgnored private(set) var progress = ListenProgress()
    @ObservationIgnored private var segmentStart: Double?
    @ObservationIgnored private var thresholdTask: Task<Void, Never>?
    var gainMode = GainMode(rawValue: UserDefaults.standard.string(forKey: "gainMode") ?? "") ?? .off {
        didSet {
            UserDefaults.standard.set(gainMode.rawValue, forKey: "gainMode")
            Task { await session.updateGain(gainMode) }
        }
    }
    var onSeek: (() -> Void)?
    var onCheckpoint: (() -> Void)?
    var onAdvance: ((Int, Bool) -> Void)?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var activeID: ObjectIdentifier?
    @ObservationIgnored private var seekSequence = 0
    @ObservationIgnored private var clockAnchor: TimeInterval?
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var registered = false
    @ObservationIgnored private var artwork: MPMediaItemArtwork?
    #if KLANG_DEVICE_AUDIO
    @ObservationIgnored let session = DevicePlaybackSession()
    @ObservationIgnored var passID: UUID?
    @ObservationIgnored private(set) var libraryEditing = false

    func beginLibraryEdit(pausing: Bool = true) throws -> Int {
        guard !libraryEditing else { throw History.Failure.invalid("library edit in progress") }
        libraryEditing = true
        if pausing { pause() }
        return revision
    }

    func endLibraryEdit(_ admittedRevision: Int, resume: Bool) {
        libraryEditing = false
        if resume && revision == admittedRevision { play() }
    }

    func deviceBoundary(_ track: Track, root: URL, frame: Int64, pass: UUID, revision: Int) {
        guard self.revision == revision, playing else { return }
        endSegment(at: nil)
        progress = ListenProgress()
        passID = pass
        file = track.file(in: root)
        current = track
        position = Double(frame) / 48000
        clockAnchor = ProcessInfo.processInfo.systemUptime
        updateMetadata(track, root: root)
        onCheckpoint?()
    }

    func deviceEnded(revision: Int, success: Bool) {
        guard revision == self.revision, playing else { return }
        endSegment(at: success ? duration : nil)
        activeID = nil
        clockAnchor = nil
        playing = false
        if success {
            position = duration
            passID = nil
            if let model = session.model {
                _ = model.sleepTimer.consumeEnd(playback: self)
            } else { onAdvance?(1, true) }
        } else {
            error = "Не удалось дочитать аудиофайл."
        }
        if !playing { pause() }
    }
    #else
    @ObservationIgnored private let session = AudioSessionController()
    #endif
    @ObservationIgnored private var revision = 0

    var duration: Double { current?.duration ?? 0 }
    var elapsed: Double {
        #if KLANG_DEVICE_AUDIO
        if clockAnchor != nil, let actual = session.currentTime(revision: revision) { return actual }
        #endif
        guard let clockAnchor, playing else { return position }
        return min(duration, position + ProcessInfo.processInfo.systemUptime - clockAnchor)
    }

    func start(_ track: Track, root: URL, restoring seconds: Double? = nil,
               progress: ListenProgress = ListenProgress()) {
        #if KLANG_DEVICE_AUDIO
        guard !libraryEditing else { return }
        #endif
        endSegment(at: elapsed)
        #if KLANG_DEVICE_AUDIO
        passID = nil
        #endif
        self.progress = progress
        clockAnchor = nil
        file = track.file(in: root)
        activeID = nil
        playing = false
        current = track
        position = 0
        artwork = track.artwork(in: root).map { image in
            MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
        }
        if let seconds {
            position = min(max(seconds, 0), duration)
        } else {
            play()
            onCheckpoint?()
        }
    }

    func clear() {
        pause()
        file = nil
        current = nil
        position = 0
        artwork = nil
        onCheckpoint?()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func updateMetadata(_ track: Track, root: URL) {
        guard current?.id == track.id else { return }
        current = track
        artwork = track.artwork(in: root).map { image in
            MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
        }
        publish()
    }

    func play() {
        #if KLANG_DEVICE_AUDIO
        guard !libraryEditing else { return }
        #endif
        guard let file, !playing else { return }
        if !registered { registerControls() }
        if position >= duration { position = 0; progress = ListenProgress() }
        playing = true
        clockAnchor = nil
        revision += 1
        let request = revision
        let start = position
        let sequence = seekSequence
        Task {
            do {
                let id = try await session.play(url: file, delegate: self, from: start, revision: request)
                guard revision == request, let id else { return }
                activeID = id
                clockAnchor = ProcessInfo.processInfo.systemUptime
                if sequence != seekSequence { seek(position) }
                else { beginSegment(at: start) }
                publish()
            } catch {
                guard revision == request else { return }
                pause()
                self.error = "Не удалось начать воспроизведение. \(error.localizedDescription)"
            }
        }
    }

    // Sleep until the earliest possible threshold, then verify the decoder position.
    private func beginSegment(at start: Double) {
        #if KLANG_DEVICE_AUDIO
        if session.model != nil { return } // SQLite qualifies unique confirmed frames.
        #endif
        guard !progress.counted, duration.isFinite, duration > 0 else { return }
        segmentStart = start
        let request = revision, sequence = seekSequence
        let delay = max(0.1, progress.remaining(duration))
        thresholdTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, let time = await self.session.time(revision: request),
                  self.revision == request, self.seekSequence == sequence,
                  !Task.isCancelled else { return }
            self.sampleProgress(at: time)
            self.beginSegment(at: time)
        }
    }

    func sampleProgress(at time: Double) {
        guard let segmentStart, let current, time > segmentStart else { return }
        self.segmentStart = time
        if progress.record(from: segmentStart, to: time, duration: duration) {
            thresholdTask?.cancel()
            self.segmentStart = nil
            onQualified?(current.id)
        }
    }

    private func endSegment(at time: Double?) {
        thresholdTask?.cancel()
        thresholdTask = nil
        if let time { sampleProgress(at: time) }
        segmentStart = nil
    }

    func pause() {
        resumeAfterInterruption = false
        position = elapsed
        endSegment(at: position)
        activeID = nil
        playing = false
        clockAnchor = nil
        revision += 1
        let request = revision
        Task { await session.pause(revision: request) }
        publish()
        onCheckpoint?()
    }

    func seek(_ seconds: Double, continuous: Bool = false) {
        guard current != nil, seconds.isFinite else { return }
        endSegment(at: elapsed)
        position = min(max(seconds, 0), max(0, duration - 0.01))
        seekSequence += 1
        onSeek?()
        if activeID != nil {
            clockAnchor = nil
            let request = revision, time = position, sequence = seekSequence
            Task {
                let actual = await session.seek(time, revision: request, sequence: sequence, continuous: continuous)
                guard request == revision, sequence == seekSequence, playing else { return }
                guard let actual else {
                    pause()
                    play()
                    return
                }
                position = actual
                beginSegment(at: actual)
                clockAnchor = ProcessInfo.processInfo.systemUptime
                publish()
            }
        }
        publish()
    }

    // Reconcile the display clock with the decoder after backgrounding or route changes.
    func synchronize() async {
        guard activeID != nil, clockAnchor != nil else { return }
        let request = revision, sequence = seekSequence
        guard let time = await session.time(revision: request),
              revision == request, sequence == seekSequence, playing else { return }
        position = time
        clockAnchor = ProcessInfo.processInfo.systemUptime
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.activeID == id else { return }
            self.endSegment(at: flag ? self.duration : nil)
            self.activeID = nil
            self.playing = false
            self.position = self.duration
            if flag { self.onAdvance?(1, true) }
            else { self.error = "Не удалось дочитать аудиофайл." }
            if !self.playing { self.pause() }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }

    private func publish() {
        guard let current, registered else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: current.title, MPMediaItemPropertyArtist: current.artist,
            MPMediaItemPropertyAlbumTitle: current.album, MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
        info[MPMediaItemPropertyArtwork] = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func registerControls() {
        registered = true
        let center = MPRemoteCommandCenter.shared()
        let commands: [(MPRemoteCommand, @MainActor (Playback) -> Void)] = [
            (center.playCommand, { $0.play() }), (center.pauseCommand, { $0.pause() }),
            (center.togglePlayPauseCommand, { $0.playing ? $0.pause() : $0.play() }),
            (center.nextTrackCommand, { $0.onAdvance?(1, false) }),
            (center.previousTrackCommand, { $0.onAdvance?(-1, false) })
        ]
        for (command, perform) in commands {
            command.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in if let self { perform(self) } }
                return .success
            }
        }
        center.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else {
                return .commandFailed
            }
            Task { @MainActor in self?.seek(seconds) }
            return .success
        }
        let notifications = NotificationCenter.default
        notifications.addObserver(self, selector: #selector(interruption),
                                  name: AVAudioSession.interruptionNotification, object: nil)
        notifications.addObserver(self, selector: #selector(routeChanged),
                                  name: AVAudioSession.routeChangeNotification, object: nil)
    }

    @objc nonisolated private func interruption(_ note: Notification) {
        let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        let flags = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        Task { @MainActor [weak self] in
            guard let self else { return }
            if raw == AVAudioSession.InterruptionType.began.rawValue {
                let wasPlaying = self.playing
                self.pause()
                self.resumeAfterInterruption = wasPlaying
            } else if raw == AVAudioSession.InterruptionType.ended.rawValue {
                let resume = self.resumeAfterInterruption
                self.resumeAfterInterruption = false
                if resume && AVAudioSession.InterruptionOptions(rawValue: flags).contains(.shouldResume) {
                    self.play()
                }
            }
        }
    }

    @objc nonisolated private func routeChanged(_ note: Notification) {
        guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ==
                AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
        Task { @MainActor [weak self] in self?.pause() }
    }
}
#endif
