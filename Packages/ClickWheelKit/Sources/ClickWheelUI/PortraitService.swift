#if os(iOS)
import Foundation

actor PortraitService {
    struct Photo: Sendable {
        let bytes: Data
        let credit: URL
    }

    private struct Result: Decodable {
        struct Query: Decodable { let pages: [Page] }
        struct Page: Decodable {
            struct Thumbnail: Decodable { let source: URL }
            struct Terms: Decodable { let description: [String]? }
            let title: String
            let thumbnail: Thumbnail?
            let pageimage: String?
            let terms: Terms?
        }
        let query: Query
    }

    static let shared = PortraitService()
    private var nextRequest = ContinuousClock.now
    private var retry = [String: Date]()
    private let session = URLSession(configuration: .ephemeral)

    static func match(_ data: Data, artist: String) throws -> (URL, URL)? {
        let pages = try JSONDecoder().decode(Result.self, from: data).query.pages
        let candidates = ["", " (band)", " (musician)", " (rapper)", " (singer)", " (group)"]
        for suffix in candidates {
            guard let page = pages.first(where: { $0.title.caseInsensitiveCompare(artist + suffix) == .orderedSame }),
                  let description = page.terms?.description?.joined(separator: " ").lowercased(),
                  ["musician","singer","rapper"," band"," group","composer","songwriter","music producer"," dj","musical duo","rock duo","vocalist"].contains(where: { description.contains($0) }),
                  let url = page.thumbnail?.source, url.scheme == "https",
                  ["upload.wikimedia.org","thumb.wikimedia.org"].contains(url.host ?? ""),
                  let file = page.pageimage, ["jpeg","jpg","png","webp"].contains((file as NSString).pathExtension.lowercased()),
                  !file.lowercased().contains("logo"),
                  let base = URL(string: "https://commons.wikimedia.org/wiki/") else { continue }
            return (url, base.appending(component: "File:" + file))
        }
        return nil
    }

    private func fetch(_ url: URL, maxBytes: Int) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Klang/0.2 (iOS music player; com.danielzanyshov.WheelPrototype)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= maxBytes else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    func lookup(_ name: String) async -> Photo? {
        guard name.count <= 100, !name.contains("|"), !name.isEmpty, name != "Неизвестный исполнитель",
              (retry[name] ?? .distantPast) < .now,
              var query = URLComponents(string: "https://en.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&pilicense=free&piprop=name%7Cthumbnail&pithumbsize=640&wbptterms=description&redirects=1&prop=pageimages%7Cpageterms")
        else { return nil }
        query.queryItems?.append(URLQueryItem(name: "titles", value: [""," (band)"," (musician)"," (rapper)"," (singer)"," (group)"].map { name + $0 }.joined(separator: "|")))
        guard let url = query.url else { return nil }
        do {
            while ContinuousClock.now < nextRequest { try await Task.sleep(until: nextRequest, clock: .continuous) }
            try Task.checkCancellation()
            nextRequest = .now.advanced(by: .milliseconds(750))
            let data = try await fetch(url, maxBytes: 150_000)
            guard let (image, credit) = try Self.match(data, artist: name) else {
                retry[name] = Date.now.addingTimeInterval(86400)
                return nil
            }
            return Photo(bytes: try await fetch(image, maxBytes: 5_000_000), credit: credit)
        } catch {
            if !Task.isCancelled { retry[name] = Date.now.addingTimeInterval(90) }
            return nil
        }
    }
}
#endif
