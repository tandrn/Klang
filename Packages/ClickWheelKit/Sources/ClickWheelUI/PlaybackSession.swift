#if os(iOS)
import Foundation

private struct PlaybackSession: Codable {
    let queue: PlayQueue
    let track: String
    let position: Double
    let progress: ListenProgress?
    var passID: UUID? = nil
}

extension PrototypeModel {
    private var sessionURL: URL { library.root.appending(path: ".playback.json") }

    func scheduleCheckpoint() {
        guard loaded else { return }
        deferredSave?.cancel()
        deferredSave = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            self?.checkpoint()
        }
    }

    func checkpoint() {
        guard loaded else { return }
        deferredSave?.cancel()
        deferredSave = nil
        guard let current = playback.current else {
            try? FileManager.default.removeItem(at: sessionURL)
            return
        }
        let position = playback.elapsed
        playback.sampleProgress(at: position)
        var state = PlaybackSession(queue: queue, track: current.id, position: position, progress: playback.progress)
        #if KLANG_DEVICE_AUDIO
        state.passID = playback.passID
        #endif
        do { try JSONEncoder().encode(state).write(to: sessionURL, options: .atomic) }
        catch { notice = "Не удалось сохранить позицию воспроизведения." }
    }

    func restoreSession() {
        guard let data = try? Data(contentsOf: sessionURL),
              let saved = try? JSONDecoder().decode(PlaybackSession.self, from: data),
              let song = lookup[saved.track] else { return }
        var restored = saved.queue
        var seen = Set<String>()
        restored.order = restored.order.filter { lookup[$0] != nil && seen.insert($0).inserted }
        if !seen.contains(song.id) { restored.order.insert(song.id, at: 0) }
        queue = restored
        let source = restored.source.songs(in: allTracks, settings: settings)
        filter = source.contains(where: { $0.id == song.id }) ? restored.source : .all
        if case .snapshot = filter { filter = .all }
        listMode = filter != .all
        restoreSelection(song)
        playback.start(song, root: library.root, restoring: saved.position,
                       progress: saved.progress ?? ListenProgress())
        #if KLANG_DEVICE_AUDIO
        playback.passID = saved.passID
        #endif
        playerVisible = true
    }
}
#endif
