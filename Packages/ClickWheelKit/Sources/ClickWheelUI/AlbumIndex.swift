#if os(iOS)
import Foundation

private extension String {
    var cleaned: String { split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

struct AlbumID: Hashable, Codable {
    let title: String
    let artist: String

    init(_ song: Track) {
        title = song.album.cleaned.lowercased()
        artist = song.credit.lowercased()
    }
}

extension Track {
    var credit: String {
        if let artist = albumArtist?.cleaned, !artist.isEmpty { return artist }
        return artist.cleaned.isEmpty ? "Неизвестный исполнитель" : artist.cleaned
    }
    var albumTitle: String { album.cleaned.isEmpty ? "Без альбома" : album.cleaned }

    var artistNames: [String] {
        let names = (artists ?? []).map { $0.cleaned }.filter { !$0.isEmpty }
        return names.isEmpty ? [artist.cleaned.isEmpty ? credit : artist.cleaned] : names
    }

    func belongs(to name: String) -> Bool {
        (artistNames + [credit]).contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    static func albumOrder(_ lhs: Track, _ rhs: Track) -> Bool {
        let a = (lhs.discNumber ?? 1, lhs.trackNumber ?? Int.max)
        let b = (rhs.discNumber ?? 1, rhs.trackNumber ?? Int.max)
        if a != b { return a < b }
        return lhs.added < rhs.added
    }
}

struct AlbumIndex {
    struct Album {
        let id: AlbumID
        let cover: Track
        let count: Int
    }
    let albums: [Album]
    let artists: [String]
    let byArtist: [String: [Album]]

    init(_ songs: [Track] = [], root: URL? = nil) {
        let groups = Dictionary(grouping: songs, by: AlbumID.init)
        var names = [String: String]()
        var catalog = [String: [Album]]()
        var records = [Album]()
        for (key, tracks) in groups {
            guard let first = tracks.first else { continue }
            let image = tracks.first { track in
                guard let root else { return false }
                return FileManager.default.fileExists(atPath: root.appending(path: track.id).appending(path: "cover.jpg").path)
            }
            records.append(Album(id: key, cover: image ?? first, count: tracks.count))
        }
        records.sort {
            let comparison = $0.cover.albumTitle.localizedStandardCompare($1.cover.albumTitle)
            if comparison == .orderedSame { return $0.id.artist.localizedStandardCompare($1.id.artist) == .orderedAscending }
            return comparison == .orderedAscending
        }
        for record in records {
            var seen = Set<String>()
            for song in groups[record.id] ?? [] {
                let namesOnTrack = song.artistNames
                let credits = song.albumArtist.map { [$0] } ?? []
                for artist in (namesOnTrack + credits).map({ $0.cleaned }) where !artist.isEmpty {
                    let key = artist.lowercased()
                    guard seen.insert(key).inserted else { continue }
                    names[key] = names[key] ?? artist
                    catalog[key, default: []].append(record)
                }
            }
        }
        albums = records
        artists = names.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        byArtist = catalog
    }

    func albums(for artist: String?) -> [Album] {
        guard let artist else { return albums }
        return byArtist[artist.lowercased()] ?? []
    }
}
#endif
