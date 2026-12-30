#if os(iOS)
import SwiftUI

extension PrototypeModel {
    func changePlaylist(_ id: UUID, _ update: (inout [String]) -> Void) {
        guard let i = settings.lists.firstIndex(where: { $0.id == id }) else { return }
        var songs = settings.lists[i].songs
        update(&songs)
        var seen = Set<String>()
        settings.lists[i].songs = songs.filter { lookup[$0] != nil && seen.insert($0).inserted }
        save()
        rebuild()
    }

    func setPlaylistCover(_ data: Data?, id: UUID) async {
        guard let list = settings.lists.first(where: { $0.id == id }) else { return }
        let previous = list.coverKey
        let key = data == nil ? nil : UUID()
        do {
            if let key, let data { try await library.writePlaylistCover(data, key: key) }
            guard let index = settings.lists.firstIndex(where: { $0.id == id && $0.coverKey == previous }) else {
                if let key { await library.discardPlaylistCover(key) }
                return
            }
            var updated = settings
            updated.lists[index].coverKey = key
            try updated.write(to: library.root)
            settings = updated
            if let previous { await library.discardPlaylistCover(previous) }
        } catch {
            if let key { await library.discardPlaylistCover(key) }
            notice = "Не удалось сохранить обложку плейлиста."
        }
    }
}

extension MusicLibrary {
    func playlistImage(_ key: UUID, small: Bool) -> Data? {
        let folder = root.appending(path: ".playlists").appending(path: key.uuidString)
        return try? Data(contentsOf: folder.appending(path: small ? "thumb.jpg" : "cover.jpg"))
    }

    func discardPlaylistCover(_ key: UUID) {
        try? FileManager.default.removeItem(at: root.appending(path: ".playlists").appending(path: key.uuidString))
    }
}
#endif
