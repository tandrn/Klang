#if os(iOS)
import Foundation
import UIKit

struct Track: Identifiable, Codable, Sendable, Equatable {
    let id: String
    let filename: String
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let added: Date
    var metadataVersion: Int? = nil
    var albumArtist: String?
    var trackNumber: Int?
    var discNumber: Int?
    var artists: [String]?
    @MainActor static func clearArtwork() {
        ArtworkCache.shared.clear()
    }

    func file(in root: URL) -> URL {
        root.appending(path: id).appending(path: filename)
    }

    func artworkURL(in root: URL, small: Bool) -> URL {
        root.appending(path: id).appending(path: small ? "thumb.jpg" : "cover.jpg")
    }

    @MainActor
    func artwork(in root: URL, small: Bool = false) -> UIImage? {
        let url = artworkURL(in: root, small: small)
        let cache = ArtworkCache.shared
        if let image = cache.cached(url) { return image }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.store(image, at: url)
        return image
    }
}
#endif
