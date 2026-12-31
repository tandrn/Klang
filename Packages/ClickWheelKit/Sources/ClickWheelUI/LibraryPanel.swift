#if os(iOS)
import Foundation

enum LibraryPanel: Hashable {
    case appearance
    case queue, nextSong, catalog, playback, more, lyrics, pins, details(String)
    case artists, albums(String?), collection(LibraryPin)
    case home, playlists, track(String), assign(String), manage(UUID), pick(UUID)
    case deleteTrack(String), deleteList(UUID), edit(Editor)

    enum Editor: Hashable {
        case search, create(String?), rename(UUID), queue([String])
    }
}

struct LibraryChoice {
    enum Action {
        case setModern(Bool), palette, pin(LibraryPin)
        case playNext(String)
        case show(LibraryPanel), filter(CollectionFilter), favorite(String), membership(UUID, String)
        case shuffle, loop, remove(String), removeList(UUID), chooseCover(String), refresh(String)
        case back, portraits, download, importFiles, layout, current, wrapping, importLyrics(String)
    }
    let text: String
    let icon: String
    let action: Action
    var destructive = false

    init(_ text: String, _ icon: String, _ action: Action, destructive: Bool = false) {
        self.text = text
        self.icon = icon
        self.action = action
        self.destructive = destructive
    }
}

extension PrototypeModel {
    var visibleAlbums: [AlbumIndex.Album]? {
        if case .albums(let artist) = panel { return catalog.albums(for: artist) }
        return nil
    }

    var panelCount: Int {
        // Called for every wheel sample, including those between detents.
        // Don't build all menu rows or copy the queue just to find the end.
        switch panel {
        case .edit: return symbols.count
        case .lyrics: return lines.count
        case .queue: return queue.upcomingCount(after: playback.current?.id, settings: settings)
        case .artists: return catalog.artists.count
        case .albums(let artist): return catalog.albums(for: artist).count
        case .pick: return allTracks.count
        case .nextSong:
            let hasCurrent = playback.current.map { lookup[$0.id] != nil } ?? false
            return allTracks.count - (hasCurrent ? 1 : 0)
        case .playlists, .assign: return settings.lists.count + 1
        default: return choices.count
        }
    }

    var insideAlbum: Bool {
        if case .album = filter { return !inPlayer }
        return false
    }

    func returnToAlbums(_ id: AlbumID, artist: String?) {
        present(.home)
        present(.catalog)
        cursor = artist == nil ? 1 : 2
        if let artist, let index = catalog.artists.firstIndex(of: artist),
           catalog.albums(for: artist).contains(where: { $0.id == id }) {
            present(.artists)
            cursor = index
            present(.albums(artist))
        } else { present(.albums(nil)) }
        cursor = visibleAlbums?.firstIndex { $0.id == id } ?? 0
    }

    var wheelValue: String {
        if panel == .lyrics, lines.indices.contains(lyricIndex) { return lines[lyricIndex].text }
        if panel == .queue {
            let ids = upcoming
            return ids.indices.contains(cursor) ? lookup[ids[cursor]]?.title ?? "" : "Очередь пуста"
        }
        if let records = visibleAlbums, records.indices.contains(cursor) {
            let item = records[cursor].cover
            return item.albumTitle + " · " + item.credit
        }
        if editor != nil { return String(symbols[cursor]) }
        if panel == .artists, catalog.artists.indices.contains(cursor) { return catalog.artists[cursor] }
        if case .pick = panel, allTracks.indices.contains(cursor) {
            let track = allTracks[cursor]
            return track.title + " · " + track.artist
        }
        if panel != nil {
            let rows = choices
            if rows.indices.contains(cursor) { return rows[cursor].text }
        }
        return actionTrack?.title ?? "Добавить музыку"
    }

    var panelTitle: String {
        switch panel {
        case .catalog: "Музыка"
        case .playback: "Воспроизведение"
        case .more: "Настройки"
        case .appearance: "Интерфейс"
        case .details: "Файлы песни"
        case .lyrics: "Текст песни"
        case .queue: movingSong == nil ? "Далее" : "Перемещение"
        case .nextSong: "Играть следующей"
        case .pins: "Закреплено"
        case .collection(let pin): pinTitle(pin)
        case .artists: "Исполнители"
        case .albums(let artist): artist ?? "Альбомы"
        case .home: "Меню"
        case .playlists: "Плейлисты"
        case .track(let id), .deleteTrack(let id): allTracks.first { $0.id == id }?.title ?? "Песня"
        case .assign: "В плейлист"
        case .pick: "Выбор песен"
        case .manage(let id), .deleteList(let id): listName(id)
        case .edit(.search): "Поиск"
        case .edit(.create), .edit(.queue): "Новый плейлист"
        case .edit(.rename): "Название"
        case nil: inPlayer ? "Плеер" : collectionTitle
        }
    }

    func listName(_ id: UUID) -> String { settings.lists.first { $0.id == id }?.name ?? "Плейлист" }

    var collectionTitle: String {
        switch filter {
        case .artist(let name): name
        case .album: tracks.first?.albumTitle ?? "Альбом"
        case .all: "Медиатека"
        case .favorites: "Избранное"
        case .snapshot: "Подборка"
        case .playlist(let id): listName(id)
        case .search(let query): "«\(query)»"
        }
    }

    var choices: [LibraryChoice] {
        let mix = LibraryChoice(settings.shuffle ? "Перемешивание вкл." : "Перемешивание выкл.", "shuffle", .shuffle)
        let loop = LibraryChoice("Повтор · " + settings.loop.rawValue, settings.loop == .one ? "repeat.1" : "repeat", .loop)
        switch panel {
        case .collection(let pin):
            return [.init(isPinned(pin) ? "Открепить" : "Закрепить", "pin", .pin(pin)),
                    .init("Открыть", pin.icon, .filter(pinSource(pin)))]
        case .pins:
            return pinnedCollections.map { .init(pinTitle($0), $0.icon, .filter(pinSource($0))) }
        case .nextSong:
            return allTracks.filter { $0.id != playback.current?.id }.map {
                .init($0.title + " · " + $0.artist, "text.insert", .playNext($0.id))
            }
        case .artists:
            return catalog.artists.map { .init($0, "music.mic", .show(.albums($0))) }
        case .catalog:
            return [.init("Все песни", "music.note.list", .filter(.all)),
                    .init("Альбомы", "square.stack", .show(.albums(nil))),
                    .init("Исполнители", "music.mic", .show(.artists))]
        case .home:
            var rows: [LibraryChoice] = [
                .init("Музыка", "music.note.list", .show(.catalog)),
                .init("Поиск", "magnifyingglass", .show(.edit(.search))),
                .init("Избранное", "heart", .filter(.favorites)),
                .init("Плейлисты", "music.note.square.stack", .show(.playlists))
            ]
            if !pinnedCollections.isEmpty { rows.insert(.init("Закреплено", "pin", .show(.pins)), at: 1) }
            if let pin = LibraryPin(filter) {
                rows.append(.init(isPinned(pin) ? "Открепить" : "Закрепить", "pin", .pin(pin)))
            }
            rows.append(.init("Воспроизведение", "play.circle", .show(.playback)))
            rows.append(.init("Настройки", "gearshape", .show(.more)))
            if case .playlist(let id) = filter { rows.append(.init("Добавить песни", "plus", .show(.pick(id)))) }
            if case .playlist(let id) = filter { rows.append(.init("Изменить плейлист", "pencil", .show(.manage(id)))) }
            return rows
        case .playback:
            var rows: [LibraryChoice] = []
            if playback.current != nil {
                rows += [.init("Текущий трек", "waveform", .current),
                         .init("Далее", "list.bullet", .show(.queue)),
                         .init("Текст песни", "quote.bubble", .show(.lyrics))]
            }
            return rows + [mix, loop]
        case .appearance:
            return [.init("Classic", modern ? "circle" : "checkmark.circle.fill", .setModern(false)),
                    .init("Modern", modern ? "checkmark.circle.fill" : "circle", .setModern(true))]
        case .more:
            let style = LibraryChoice("Интерфейс", "rectangle.2.swap", .show(.appearance))
            let files = LibraryChoice("Импорт из «Файлов»", "plus", .importFiles)
            let link = LibraryChoice("По ссылке", "arrow.down.circle", .download)
            if modern { return [style, paletteChoice, .init("Фото из Википедии", "person.crop.circle", .portraits), files, link] }
            return [style, .init(listMode ? "Карусель" : "Список", "rectangle.stack", .layout),
                    .init(settings.compactTitles == true ? "Переносить названия" : "Бегущая строка", "textformat", .wrapping),
                    files, link]
        case .details(let id):
            return [.init("Выбрать обложку", "photo", .chooseCover(id)),
                    .init("Загрузить LRC или TTML", "quote.bubble", .importLyrics(id)),
                    .init("Перечитать теги", "arrow.clockwise", .refresh(id))]
        case .playlists:
            return [LibraryChoice("Создать плейлист", "plus", .show(.edit(.create(nil))))] +
                settings.lists.map { .init($0.name, "music.note.list", .filter(.playlist($0.id))) }
        case .pick(let id):
            let ids = Set(settings.lists.first { $0.id == id }?.songs ?? [])
            return allTracks.map { song in
                .init(song.title + " · " + song.artist, ids.contains(song.id) ? "checkmark.circle.fill" : "circle",
                      .membership(id, song.id))
            }
        case .manage(let id):
            let pin = LibraryPin.playlist(id)
            return [.init(isPinned(pin) ? "Открепить" : "Закрепить", "pin", .pin(pin)),
                    .init("Переименовать", "pencil", .show(.edit(.rename(id)))),
                    .init("Удалить плейлист", "trash", .show(.deleteList(id)), destructive: true)]
        case .track(let id):
            let favorite = settings.favorites.contains(id)
            var rows: [LibraryChoice] = [
                .init(favorite ? "Убрать из избранного" : "В избранное", favorite ? "heart.fill" : "heart", .favorite(id)),
                .init("В плейлист", "text.badge.plus", .show(.assign(id))),
                .init("Файлы песни", "folder", .show(.details(id))),
                .init("Удалить песню", "trash", .show(.deleteTrack(id)), destructive: true)
            ]
            if let current = playback.current {
                if current.id == id {
                    if modern { rows.insert(paletteChoice, at: 2) }
                    rows.append(.init("Настройки", "gearshape", .show(.more)))
                    rows.insert(.init("Текст песни", "quote.bubble", .show(.lyrics)), at: 2)
                    rows.insert(.init("Воспроизведение", "play.circle", .show(.playback)), at: 3)
                }
                else { rows.insert(.init("Играть следующей", "text.insert", .playNext(id)), at: 1) }
            }
            if case .playlist(let list) = filter, settings.lists.contains(where: { $0.id == list && $0.songs.contains(id) }) {
                rows.insert(.init("Убрать из плейлиста", "minus.circle", .membership(list, id)), at: 2)
            }
            return rows
        case .assign(let id):
            return [LibraryChoice("Новый плейлист", "plus", .show(.edit(.create(id))))] +
                settings.lists.map { .init($0.name, $0.songs.contains(id) ? "checkmark.circle.fill" : "circle", .membership($0.id, id)) }
        case .deleteTrack(let id):
            return [.init("Отмена", "xmark", .back), .init("Удалить из медиатеки", "trash", .remove(id), destructive: true)]
        case .deleteList(let id):
            return [.init("Отмена", "xmark", .back), .init("Удалить только плейлист", "trash", .removeList(id), destructive: true)]
        default: return []
        }
    }

    var editor: LibraryPanel.Editor? {
        if case .edit(let field) = panel { return field }
        return nil
    }
    var symbols: [Character] {
        let alphabets = ["абвгдеёжзийклмнопрстуфхцчшщъыьэюя", "abcdefghijklmnopqrstuvwxyz", "0123456789-.,&'"]
        return Array(alphabets[alphabet] + " ")
    }

    func present(_ next: LibraryPanel?) {
        if modern, case .pick(let id) = next {
            pickingSongs = settings.lists.first { $0.id == id }
            return
        }
        if next == .lyrics { lyricsExpanded = false; browsingLyrics = false }
        movingSong = nil
        if let old = panel, next != nil { history.append((old, cursor)) }
        if next == nil { history.removeAll() }
        panel = next
        cursor = 0
        if let editor {
            alphabet = 0
            draft = ""
            if case .rename(let id) = editor { draft = listName(id) }
            if case .search = editor, case .search(let old) = filter { draft = old }
        }
    }

    func back() {
        if let last = history.popLast() {
            panel = last.0
            cursor = min(last.1, max(0, panelCount - 1))
        } else { present(nil) }
    }

    func submit() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let editor else { return }
        switch editor {
        case .search: browse(value.isEmpty ? .all : .search(value))
        case .create(let track):
            guard !value.isEmpty else { return }
            let list = LibrarySettings.Playlist(name: value, songs: track.map { [$0] } ?? [])
            settings.lists.append(list)
            save()
            if track == nil && modern {
                present(nil)
                catalogTab = .playlists
                catalogPaths[.playlists] = [.playlist(list.id)]
            } else if track == nil { browse(.playlist(list.id)) } else { present(nil) }
        case .queue(let ids):
            guard saveQueuePlaylist(name: value, songs: ids) != nil else { return }
            back()
        case .rename(let id):
            guard !value.isEmpty, let i = settings.lists.firstIndex(where: { $0.id == id }) else { return }
            settings.lists[i].name = value
            save()
            present(nil)
        }
    }

    private var paletteChoice: LibraryChoice {
        .init("Цвета обложки", "paintpalette", .palette)
    }

    var compactMenu: Bool {
        guard modern else { return false }
        switch panel {
        case .track, .appearance, .more, .details, .playback, .deleteTrack, .deleteList, .manage: return true
        default: return false
        }
    }

    var modernBase: Bool { modern && (panel == nil || compactMenu || panel == .queue) }
    var modern: Bool { settings.modern == true }

    func perform(_ action: LibraryChoice.Action) {
        switch action {
        case .pin(let pin): togglePin(pin)
        case .portraits:
            settings.onlinePortraits = settings.onlinePortraits == false
            save()
        case .palette:
            settings.albumColors = settings.albumColors != true
            save()
        case .setModern(let enabled):
            cancel()
            catalogTab = nil
            catalogPaths.removeAll()
            settings.modern = enabled
            if settings.librarySort != nil { rebuild() }
            save()
            present(nil)
        case .playNext(let id):
            guard let current = playback.current, current.id != id, lookup[id] != nil else { return }
            queue.playNext(id, after: current.id)
            if panel == .nextSong { back() }
            else if panel != .queue { present(nil) }
            cursor = 0
            movingSong = nil
        case .show(let next): present(next)
        case .filter(let next): browse(next)
        case .back: back()
        case .current: present(nil); showCurrent()
        case .importLyrics(let id):
            lyricsTarget = id
            filePicker = true
        case .wrapping:
            settings.compactTitles = settings.compactTitles != true
            save()
        case .layout: present(nil); playerVisible = false; listMode.toggle()
        case .shuffle:
            settings.shuffle.toggle()
            queue.changeShuffle(queue.source.songs(in: allTracks, settings: settings), current: playback.current?.id,
                          shuffle: settings.shuffle)
            save()
        case .loop: settings.loop = settings.loop.next; save()
        case .favorite(let id):
            if !settings.favorites.insert(id).inserted { settings.favorites.remove(id) }
            save()
            rebuild()
            present(nil)
        case .membership(let list, let song):
            guard let index = settings.lists.firstIndex(where: { $0.id == list }) else { return }
            if settings.lists[index].songs.contains(song) { settings.lists[index].songs.removeAll { $0 == song } }
            else { settings.lists[index].songs.append(song) }
            save()
            rebuild()
            if panel != .pick(list) { present(nil) }
        case .removeList(let id):
            let cover = settings.lists.first { $0.id == id }?.coverKey
            settings.lists.removeAll { $0.id == id }
            settings.pins?.removeAll { $0 == .playlist(id) }
            if let cover { Task { await library.discardPlaylistCover(cover) } }
            if queue.source == .playlist(id) { queue.source = .all }
            save()
            if modern {
                present(nil)
                for tab in Array(catalogPaths.keys) {
                    if let path = catalogPaths[tab], let index = path.firstIndex(of: .playlist(id)) {
                        catalogPaths[tab] = Array(path.prefix(index))
                    }
                }
                if filter == .playlist(id) { filter = .all }
                rebuild()
            } else { browse(.all) }
        case .remove(let id):
            present(nil)
            Task { await delete(id) }
        case .chooseCover(let id):
            present(nil)
            coverTarget = id
            filePicker = true
        case .refresh(let id):
            present(nil)
            Task { await refresh(id, image: nil) }
        case .download:
            present(nil)
            download.presented = true
        case .importFiles:
            present(nil)
            if !importing { coverTarget = nil; filePicker = true }
        }
    }
}
#endif
