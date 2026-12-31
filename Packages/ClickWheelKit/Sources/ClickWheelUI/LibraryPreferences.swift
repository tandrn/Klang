#if os(iOS)
import Foundation

extension PrototypeModel {
    /// Publish preferences only after the atomic write succeeds.
    @discardableResult
    func updateSettings(_ change: (inout LibrarySettings) -> Void) -> Bool {
        var updated = settings
        change(&updated)
        do {
            try updated.write(to: library.root)
            settings = updated
            return true
        } catch {
            notice = "Не удалось сохранить изменения. " + error.localizedDescription
            return false
        }
    }

    var pinnedCollections: [LibraryPin] {
        var seen = Set<LibraryPin>()
        return (settings.pins ?? []).filter { pin in
            guard seen.insert(pin).inserted else { return false }
            switch pin {
            case .album(let id): return catalog.albums.contains { $0.id == id }
            case .artist(let name): return catalog.artists.contains { LibraryPin.artistKey($0) == name }
            case .playlist(let id): return settings.lists.contains { $0.id == id }
            }
        }
    }

    func pinTitle(_ pin: LibraryPin) -> String {
        switch pin {
        case .album(let id): catalog.albums.first { $0.id == id }?.cover.albumTitle ?? "Альбом"
        case .artist(let name): catalog.artists.first { LibraryPin.artistKey($0) == name } ?? name
        case .playlist(let id): listName(id)
        }
    }

    func isPinned(_ pin: LibraryPin) -> Bool { settings.pins?.contains(pin) == true }

    func pinSource(_ pin: LibraryPin) -> CollectionFilter {
        if case .artist = pin { return .artist(pinTitle(pin)) }
        return pin.source
    }

    func pinRoute(_ pin: LibraryPin) -> CatalogRoute {
        if case .artist = pin { return .artist(pinTitle(pin)) }
        return pin.route
    }

    var selectedCollectionPin: LibraryPin? {
        if let records = visibleAlbums, records.indices.contains(cursor) { return .album(records[cursor].id) }
        if panel == .artists, catalog.artists.indices.contains(cursor) {
            return .artist(LibraryPin.artistKey(catalog.artists[cursor]))
        }
        if panel == .playlists, settings.lists.indices.contains(cursor - 1) {
            return .playlist(settings.lists[cursor - 1].id)
        }
        if panel == .pins, pinnedCollections.indices.contains(cursor) { return pinnedCollections[cursor] }
        return nil
    }

    func togglePin(_ pin: LibraryPin) {
        updateSettings { settings in
            var pins = settings.pins ?? []
            if pins.contains(pin) { pins.removeAll { $0 == pin } }
            else { pins.append(pin) }
            settings.pins = pins.isEmpty ? nil : pins
        }
    }

    func lyricsOffset(for id: String) -> Double {
        LyricsTiming.normalizedOffset(settings.lyricsOffsets?[id] ?? 0)
    }

    @discardableResult
    func setLyricsOffset(_ seconds: Double, for id: String) -> Bool {
        guard lookup[id] != nil else { return false }
        let value = LyricsTiming.normalizedOffset(seconds)
        guard lyricsOffset(for: id) != value else { return true }
        return updateSettings { settings in
            var offsets = settings.lyricsOffsets ?? [:]
            offsets[id] = value == 0 ? nil : value
            settings.lyricsOffsets = offsets.isEmpty ? nil : offsets
        }
    }

    var queuePlaylistSongs: [String] {
        var seen = Set<String>()
        let current = playback.current.map { [$0.id] } ?? []
        return (current + upcoming).filter { lookup[$0] != nil && seen.insert($0).inserted }
    }

    func beginQueuePlaylist() {
        let ids = queuePlaylistSongs
        guard !ids.isEmpty else { return }
        present(.edit(.queue(ids)))
    }

    @discardableResult
    func saveQueuePlaylist(name: String, songs: [String]) -> UUID? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        let available = songs.filter { lookup[$0] != nil && seen.insert($0).inserted }
        guard !title.isEmpty, !available.isEmpty else { return nil }
        let list = LibrarySettings.Playlist(name: title, songs: available)
        guard updateSettings({ $0.lists.append(list) }) else { return nil }
        return list.id
    }
}
#endif
