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
        cache.images.removeAllObjects()
        cache.generation += 1
    }

    func file(in root: URL) -> URL {
        root.appending(path: id).appending(path: filename)
    }

    @MainActor private static let cache = ArtworkCache()

    @MainActor
    func artwork(in root: URL, small: Bool = false) -> UIImage? {
        _ = Self.cache.generation
        let url = root.appending(path: id).appending(path: small ? "thumb.jpg" : "cover.jpg")
        if let image = Self.cache.images.object(forKey: url as NSURL) { return image }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        Self.cache.images.setObject(image, forKey: url as NSURL, cost: Int(image.size.width * image.size.height * 4))
        return image
    }
}
#endif
