#if os(iOS)
import Foundation

struct LibrarySearch {
    let phrase: String
    private let terms: [Substring]

    init(_ query: String) {
        phrase = Self.normalize(query)
        terms = phrase.split(separator: " ")
    }

    private static func normalize(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    func matches(_ text: String) -> Bool {
        let field = Self.normalize(text)
        return terms.allSatisfy { field.contains($0) }
    }

    func songs(_ tracks: [Track]) -> [Track] {
        guard !terms.isEmpty else { return tracks }
        var groups = Array(repeating: [Track](), count: 5)
        for song in tracks {
            let title = Self.normalize(song.title)
            if title == phrase { groups[0].append(song) }
            else if title.hasPrefix(phrase) { groups[1].append(song) }
            else if terms.allSatisfy({ title.contains($0) }) { groups[2].append(song) }
            else {
                let artist = [song.artist, song.albumArtist ?? "", song.artists?.joined(separator: " ") ?? ""].joined(separator: " ")
                if matches(artist) { groups[3].append(song) }
                else if matches([title, artist, song.album].joined(separator: " ")) { groups[4].append(song) }
            }
        }
        return groups.flatMap { $0 }
    }
}
#endif
