#if os(iOS)
import Foundation

enum LRCLIB {
    struct Record: Decodable {
        let duration: Double?
        let instrumental: Bool?
        let syncedLyrics: String?
        let plainLyrics: String?

        func lines(for seconds: Double) -> [TimedLine] {
            guard instrumental != true, let duration, abs(duration - seconds) <= 2.5 else { return [] }
            if let syncedLyrics {
                let timed = TimedLine.parse(Data(syncedLyrics.utf8))
                if !timed.isEmpty { return timed }
            }
            return (plainLyrics ?? "").split(whereSeparator: \.isNewline).compactMap {
                let text = $0.trimmingCharacters(in: .whitespaces)
                return text.isEmpty ? nil : TimedLine(time: -1, text: text)
            }
        }
    }

    static func request(_ track: Track) throws -> URLRequest {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "lrclib.net"
        url.path = "/api/get"
        url.queryItems = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))
        ].filter { $0.value?.isEmpty == false }
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let endpoint = url.url else { throw URLError(.badURL) }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("Klang/1.0 (iOS; com.danielzanyshov.WheelPrototype)", forHTTPHeaderField: "User-Agent")
        return request
    }
}

extension MusicLibrary {
    func fetchLyrics(_ song: Track, session: URLSession = .shared) async throws -> [TimedLine] {
        let local = lyrics(song.id)
        guard local.isEmpty else { return local }
        try await Task.sleep(for: .milliseconds(350))
        let (data, response) = try await session.data(for: LRCLIB.request(song))
        try Task.checkCancellation()
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { return [] }
        guard status == 200, data.count <= 2_097_152 else { throw URLError(.badServerResponse) }
        let record = try JSONDecoder().decode(LRCLIB.Record.self, from: data)
        let lines = record.lines(for: song.duration)
        let current = lyrics(song.id)
        guard current.isEmpty else { return current }
        guard !lines.isEmpty else { return [] }
        let path = root.appending(path: song.id).appending(path: "lrclib.json")
        try JSONEncoder().encode(lines).write(to: path, options: .atomic)
        return lines
    }
}
#endif
