#if os(iOS)
import SwiftUI
import Observation
import ClickWheelCore

@MainActor @Observable
final class PrototypeModel {
    var configuration = WheelConfiguration()
    private(set) var state = WheelState(count: 0)
    private(set) var tracks: [Track] = []
    private(set) var importing = false
    private(set) var loaded = false
    private(set) var allTracks: [Track] = []
    let download = DownloadState()
    let folder = ImportFolder()
    var avatarRevision = 0
    var photoRevision = 0
    var settings = LibrarySettings()
    private(set) var catalog = AlbumIndex()

    private func indexAlbums() {
        lookup = Dictionary(uniqueKeysWithValues: allTracks.map { ($0.id, $0) })
        catalog = AlbumIndex(allTracks, root: library.root)
        if case .album(let id, _) = filter, !catalog.albums.contains(where: { $0.id == id }) {
            filter = .all
        }
        if case .album(let id, _) = queue.source, !catalog.albums.contains(where: { $0.id == id }) {
            queue.source = .all
        }
        if panel != nil && editor == nil { cursor = min(cursor, max(0, panelCount - 1)) }
    }
    var closingLyrics = false
    var miniHidden = false
    var pickingSongs: LibrarySettings.Playlist?
    var catalogTab: LibraryTab?
    var catalogPaths: [LibraryTab: [CatalogRoute]] = [:]
    var filter = CollectionFilter.all
    #if KLANG_DEVICE_AUDIO
    @ObservationIgnored var queueRevision: UInt64 = 0
    @ObservationIgnored var deviceStore: HistoryStore?
    @ObservationIgnored var beforeDeviceMutation: (@MainActor () async -> Void)?
    @ObservationIgnored var deviceDeletionFault: StagedMediaDeletion.Fault = .none
    #endif
    var queue = PlayQueue() {
        didSet {
            #if KLANG_DEVICE_AUDIO
            if oldValue != queue { queueRevision &+= 1 }
            #endif
            scheduleCheckpoint()
        }
    }
    @ObservationIgnored var deferredSave: Task<Void, Never>?
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    private(set) var seekDirection = 0

    var lyricsTarget: String?
    var lyricsTimingSong: Track?
    var lines: [TimedLine] = []
    var lyricIndex = 0
    var browsingLyrics = false
    var lyricsExpanded = false
    func toggleLyricsSize() {
        guard panel == .lyrics else { return }
        lyricsExpanded.toggle()
    }
    var fullLyrics: Bool { panel == .lyrics && lyricsExpanded }
    var showsHeart: Bool { inPlayer && panel == nil }
    var isFavorite: Bool { playback.current.map { settings.favorites.contains($0.id) } ?? false }
    var movingSong: String?
    private(set) var lookup = [String: Track]()
    var playerVisible = false
    var panel: LibraryPanel?
    var history: [(LibraryPanel, Int)] = []
    var cursor = 0
    var alphabet = 0
    var draft = ""
    var coverTarget: String?
    var filePicker = false
    var listMode = false
    var notice: String?
    let library: MusicLibrary
    let playback = Playback()
    let sleepTimer = SleepTimer()
    var listening: Listening { settings.listening ?? Listening() }

    var selected: Track? { tracks.indices.contains(state.selection) ? tracks[state.selection] : nil }
    var inPlayer: Bool { playerVisible && playback.current != nil }
    var actionTrack: Track? { inPlayer ? playback.current : selected }
    private(set) var pressedZone: WheelPressZone?
    private(set) var hapticCount = 0
    @ObservationIgnored private var session = WheelTouchSession()
    @ObservationIgnored private let haptics: any WheelHaptics

    init(haptics: any WheelHaptics, library: MusicLibrary = MusicLibrary()) {
        self.haptics = haptics
        self.library = library
        #if KLANG_DEVICE_AUDIO
        playback.session.model = self
        #endif
        playback.onQualified = { [weak self] id in
            guard let self else { return }
            if self.settings.listening == nil { self.settings.listening = Listening() }
            self.settings.listening?.record(id)
            self.save()
            self.scheduleCheckpoint()
        }
        playback.onCheckpoint = { [weak self] in self?.checkpoint() }
        playback.onSeek = { [weak self] in self?.scheduleCheckpoint() }
        playback.onAdvance = { [weak self] step, automatic in self?.advance(step, automatic: automatic) }
    }

    func load() async {
        guard !loaded else { return }
        do {
            allTracks = try await library.read()
            settings = try LibrarySettings.read(from: library.root)
            #if KLANG_DEVICE_AUDIO
            try await loadListeningStore()
            #endif
            for i in allTracks.indices where (allTracks[i].metadataVersion ?? 0) < 2 {
                if let updated = try? await library.refresh(allTracks[i]) { allTracks[i] = updated }
            }
        } catch { notice = error.localizedDescription }
        indexAlbums()
        rebuild()
        restoreSession()
        loaded = true
    }

    func save() {
        do { try settings.write(to: library.root) }
        catch { notice = "Не удалось сохранить изменения. " + error.localizedDescription }
    }

    func rebuild(keep: Bool = true) {
        let id = keep ? selected?.id : nil
        let previous = keep ? state.selection : 0
        tracks = filter.songs(in: allTracks, settings: settings)
        state = WheelState(count: tracks.count)
        state.scroll(by: tracks.firstIndex { $0.id == id } ?? previous)
        let source = queue.source == filter ? tracks : queue.source.songs(in: allTracks, settings: settings)
        queue.sync(source, library: allTracks, current: playback.current?.id, shuffle: settings.shuffle)
        clampQueueSelection()
    }

    func restoreSelection(_ song: Track) {
        tracks = filter.songs(in: allTracks, settings: settings)
        state = WheelState(count: tracks.count)
        state.scroll(by: tracks.firstIndex { $0.id == song.id } ?? 0)
    }

    func browse(_ next: CollectionFilter) {
        present(nil)
        playerVisible = false
        catalogTab = nil
        if !modern { catalogPaths.removeAll() }
        filter = next
        if next != .all { listMode = true }
        rebuild(keep: false)
    }

    func delete(_ id: String) async {
        guard !importing, let track = allTracks.first(where: { $0.id == id }) else { return }
        importing = true
        defer { importing = false }
        do {
            #if KLANG_DEVICE_AUDIO
            try await deleteDeviceTrack(id)
            #else
            try await library.remove(track)
            #endif
            if playback.current?.id == id {
                sleepTimer.set(.off, playback: playback)
                playback.clear()
                playerVisible = false
            }
            allTracks.removeAll { $0.id == id }
            settings.remove(id)
            save()
            Track.clearArtwork()
            indexAlbums()
            rebuild()
        } catch { notice = "Не удалось удалить песню. " + error.localizedDescription }
    }

    func refresh(_ id: String, image: URL?) async {
        guard !importing, let i = allTracks.firstIndex(where: { $0.id == id }) else { return }
        importing = true
        defer { importing = false }
        do {
            let item = allTracks[i]
            if let image { try await library.assignArtwork(image, to: item) }
            allTracks[i] = try await library.refresh(item)
            Track.clearArtwork()
            indexAlbums()
            playback.updateMetadata(allTracks[i], root: library.root)
            rebuild()
            if allTracks[i].artwork(in: library.root) == nil {
                notice = "В файле нет доступной обложки. Выбери изображение через меню песни."
            }
        } catch { notice = error.localizedDescription }
    }

    @discardableResult
    func add(_ urls: [URL], fromLink: Bool = false, onSuccess: () -> Void = {}) async -> String {
        guard !importing, loaded else { return "Медиатека занята" }
        importing = true
        defer { importing = false }
        var errors: [String] = []
        var duplicates = 0
        var added: [Track] = []
        for url in urls {
            do {
                if url.pathExtension.lowercased() == "zip" {
                    let result = try await library.importArchive(url)
                    added += result.tracks
                    if fromLink { duplicates += result.ids.count - result.tracks.count }
                    avatarRevision += 1
                    errors += result.errors
                    var seen = Set<String>()
                    let ids = result.ids.filter { seen.insert($0).inserted }
                    if !ids.isEmpty {
                        let name = url.deletingPathExtension().lastPathComponent
                        if !settings.lists.contains(where: { $0.name == name && $0.songs == ids }) {
                            settings.lists.append(.init(name: name, songs: ids))
                            save()
                        }
                    }
                    Track.clearArtwork()
                    if let playing = playback.current { playback.updateMetadata(playing, root: library.root) }
                    continue
                }
                guard let track = try await library.add(url) else { duplicates += 1; continue }
                added.append(track)
            } catch { errors.append("«\(url.lastPathComponent)» — \(error.localizedDescription)") }
        }
        allTracks.append(contentsOf: added)
        indexAlbums()
        if !fromLink && !added.isEmpty && filter != .all { browse(.all) }
        else { rebuild() }
        if errors.isEmpty { onSuccess() }
        if duplicates > 0 { errors.append("Уже в медиатеке: \(duplicates)") }
        let summary = errors.prefix(4).joined(separator: "\n")
        if !fromLink && !errors.isEmpty { notice = summary }
        return "Добавлено треков: \(added.count)" + (summary.isEmpty ? "" : "\n" + summary)
    }

    func open(_ index: Int) {
        guard tracks.indices.contains(index) else { return }
        playerVisible = false
        state.scroll(by: index - state.selection)
        apply(.select)
    }

    func showCurrent() {
        guard let current = playback.current else { return }
        if let index = tracks.firstIndex(where: { $0.id == current.id }) {
            state.scroll(by: index - state.selection)
        }
        miniHidden = false
        playerVisible = true
        haptics.buttonPressed()
    }

    func advance(_ step: Int, automatic: Bool = false) {
        if automatic && sleepTimer.consumeEnd(playback: playback) { return }
        if playback.current == nil {
            queue.source = filter
            queue.rebuild(tracks, current: selected?.id, shuffle: settings.shuffle)
        }
        guard let id = queue.target(current: playback.current?.id ?? selected?.id, step: step,
                                    automatic: automatic, settings: settings),
              let track = allTracks.first(where: { $0.id == id }) else { return }
        startQueued(track)
    }

    func selectPlayingTrack(_ id: String) {
        if let index = tracks.firstIndex(where: { $0.id == id }) { state.scroll(by: index - state.selection) }
    }

    #if KLANG_DEVICE_AUDIO
    func hideDeviceTrack(_ id: String) {
        allTracks.removeAll { $0.id == id }
        indexAlbums()
    }
    #endif

    func startQueued(_ track: Track) {
        miniHidden = false
        let id = track.id
        movingSong = nil
        playback.start(track, root: library.root)
        if panel == .queue { cursor = 0 }
        clampQueueSelection()
        selectPlayingTrack(id)
    }

    private func armSeek() {
        stopSeek()
        guard showsHeart || panel == .lyrics, let song = playback.current?.id,
              let zone = pressedZone, zone == .previous || zone == .next else { return }
        let delay = configuration.maximumTapDuration
        let direction = zone == .next ? 1 : -1
        let origin = panel
        holdTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            var tick = 0
            while !Task.isCancelled {
                guard let self, self.pressedZone == zone, self.playback.current?.id == song,
                      self.panel == origin, self.showsHeart || self.panel == .lyrics else { return }
                if tick == 0 {
                    self.seekDirection = direction
                    self.browsingLyrics = false
                    self.haptics.buttonPressed()
                }
                let stride = tick < 12 ? 1.0 : tick < 30 ? 2.0 : 4.0
                let time = self.playback.elapsed + Double(direction) * stride
                let end = max(0, self.playback.duration - 0.3)
                self.playback.seek(min(time, end), continuous: true)
                if time <= 0 || time >= end { return }
                tick += 1
                do { try await Task.sleep(for: .milliseconds(130)) } catch { return }
            }
        }
    }

    private func stopSeek() {
        holdTask?.cancel()
        holdTask = nil
        seekDirection = 0
    }

    func begin(_ point: WheelPoint, radius: Double, time: Double) -> Bool {
        guard session.begin(point: point, radius: radius, time: time, configuration: configuration)
        else { return false }
        haptics.prepare()
        pressedZone = session.pressedZone
        armSeek()
        return true
    }

    func move(_ point: WheelPoint, radius: Double, time: Double) {
        let items = panel == nil ? 0 : panelCount
        let action = session.move(point: point, radius: radius, time: time,
                                  selection: panel == .lyrics ? lyricIndex : panel != nil ? cursor : inPlayer ? Int(playback.elapsed) : state.selection,
                                  count: panel != nil ? items : inPlayer ? Int(playback.duration.rounded(.up)) + 1 : tracks.count,
                                  configuration: configuration)
        pressedZone = session.pressedZone
        if seekDirection != 0 {
            if pressedZone == nil { cancel() }
            return
        }
        if pressedZone == nil && holdTask != nil { stopSeek() }
        if action != .none { apply(action) }
    }

    func end(_ point: WheelPoint, radius: Double, time: Double) {
        let seeking = seekDirection != 0
        stopSeek()
        let action = session.end(point: point, radius: radius, time: time, configuration: configuration)
        pressedZone = nil
        if seeking {
            checkpoint()
            haptics.finish()
            return
        }
        if action == .playPause && showsHeart, let id = playback.current?.id {
            perform(.favorite(id))
            haptics.buttonPressed()
        } else { apply(action) }
        haptics.finish()
    }

    func cancel() {
        stopSeek()
        session.cancel()
        pressedZone = nil
        haptics.finish()
    }

    func apply(_ action: WheelAction) {
        guard loaded || action == .none else { return }
        if panel == .lyrics { handleLyrics(action); return }
        if panel != nil { handlePanel(action); return }
        switch action {
        case .options:
            present(actionTrack.map { .track($0.id) } ?? .home)
        case .none: return
        case .scroll(let delta):
            if inPlayer {
                let before = playback.elapsed
                playback.seek(before + Double(delta), continuous: true)
                guard abs(before - playback.position) > 0.001 else { return }
            } else if !state.scroll(by: delta) { return }
            haptics.selectionChanged()
            hapticCount += 1
            return
        case .select:
            guard loaded, !importing || !tracks.isEmpty else { return }
            if inPlayer {
                playback.playing ? playback.pause() : playback.play()
            } else if let selected {
                queue.source = filter
                queue.rebuild(tracks, current: selected.id, shuffle: settings.shuffle)
                if playback.current?.id != selected.id { playback.start(selected, root: library.root) }
                else if !playback.playing { playback.play() }
                miniHidden = false
                playerVisible = !(modern && filter == .all)
            } else if allTracks.isEmpty { coverTarget = nil; filePicker = true }
            else { present(.home) }
        case .menu:
            if inPlayer { playerVisible = false }
            else if case .album(let id, let artist) = filter { returnToAlbums(id, artist: artist) }
            else { present(.home) }
        case .next, .previous:
            guard !allTracks.isEmpty else { return }
            advance(action == .next ? 1 : -1)
        case .playPause:
            if playback.current == nil { apply(.select); return }
            playback.playing ? playback.pause() : playback.play()
        }
        haptics.buttonPressed()
    }

    private func handleLyrics(_ action: WheelAction) {
        switch action {
        case .none: return
        case .scroll(let step):
            guard !lines.isEmpty else { return }
            let next = max(0, min(lines.count - 1, lyricIndex + step))
            guard next != lyricIndex else { return }
            lyricIndex = next
            browsingLyrics = true
            haptics.selectionChanged()
            return
        case .menu: back()
        case .options: toggleLyricsSize()
        case .select where browsingLyrics: browsingLyrics = false
        case .next: advance(1)
        case .previous: advance(-1)
        case .select where lines.isEmpty: requestLyrics()
        case .select, .playPause: playback.playing ? playback.pause() : playback.play()
        }
        haptics.buttonPressed()
    }

    func handlePanel(_ action: WheelAction) {
        switch action {
        case .none: return
        case .scroll(let delta):
            let limit = panelCount
            let next = max(0, min(limit - 1, cursor + delta))
            guard cursor != next else { return }
            if panel == .queue, movingSong != nil { moveQueued(from: cursor, to: next) }
            cursor = next
            haptics.selectionChanged()
            hapticCount += 1
            return
        case .options where panel == .queue:
            let ids = upcoming
            if ids.indices.contains(cursor) { movingSong = movingSong == nil ? ids[cursor] : nil }
        case .options where selectedCollectionPin != nil:
            if let pin = selectedCollectionPin { present(.collection(pin)) }
        case .menu, .options:
            if movingSong != nil { movingSong = nil } else { back() }
        case .select where panel == .queue:
            let ids = upcoming
            if movingSong != nil { movingSong = nil }
            else if ids.indices.contains(cursor), let track = lookup[ids[cursor]] { startQueued(track) }
        case .next where panel == .queue:
            if allTracks.count > 1 { present(.nextSong) }
        case .select:
            if editor != nil { draft.append(symbols[cursor]) }
            else if let albums = visibleAlbums, albums.indices.contains(cursor) {
                if case .albums(let artist) = panel { browse(.album(albums[cursor].id, artist)) }
            } else {
                let rows = choices
                if rows.indices.contains(cursor) { perform(rows[cursor].action) }
            }
        case .playPause:
            if editor != nil { submit() }
            else { playback.playing ? playback.pause() : playback.play() }
        case .previous:
            if editor != nil { if !draft.isEmpty { draft.removeLast() } }
            else if movingSong != nil { movingSong = nil }
            else { back() }
        case .next:
            if editor != nil { alphabet = (alphabet + 1) % 3; cursor = 0 }
            else { apply(.select); return }
        }
        haptics.buttonPressed()
    }

    func resetTuning() {
        cancel()
        configuration = WheelConfiguration()
    }

    func resetTrial() {
        cancel()
        state = WheelState(count: tracks.count)
        playerVisible = false
        hapticCount = 0
    }
}
#endif
