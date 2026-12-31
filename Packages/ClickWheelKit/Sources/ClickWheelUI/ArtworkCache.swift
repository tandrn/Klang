#if os(iOS)
import SwiftUI
import Observation
import UIKit

@MainActor @Observable
final class ArtworkCache {
    static let shared = ArtworkCache()
    private let decoder = ArtworkDecoder()
    private let images = NSCache<NSURL, UIImage>()
    var generation = 0

    init() { images.totalCostLimit = 32 * 1024 * 1024 }

    func clear() {
        images.removeAllObjects()
        generation += 1
    }

    func cached(_ url: URL) -> UIImage? {
        _ = generation
        return images.object(forKey: url as NSURL)
    }

    func store(_ image: UIImage, at url: URL) {
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        images.setObject(image, forKey: url as NSURL, cost: cost)
    }

    func load(_ url: URL, generation: Int) async -> UIImage? {
        guard generation == self.generation, !Task.isCancelled else { return nil }
        if let image = cached(url) { return image }
        guard let image = await decoder.decode(url), generation == self.generation,
              !Task.isCancelled else { return nil }
        store(image, at: url)
        return image
    }
}

// Serialize cold JPEG decodes and discard work for cells that have scrolled away.
private actor ArtworkDecoder {
    func decode(_ url: URL) -> UIImage? {
        guard !Task.isCancelled, let image = UIImage(contentsOfFile: url.path) else { return nil }
        return image.preparingForDisplay() ?? image
    }
}

// Rasterize the soft background before enlarging it. Only artwork belongs in
// this small offscreen pass, never glass, text, controls or the sharp cover.
struct ArtworkWash: View {
    let image: UIImage
    let saturation: Double
    var zoom: CGFloat = 1.45

    var body: some View {
        GeometryReader { proxy in
            let side = max(proxy.size.width, proxy.size.height, 1) * zoom
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 96, height: 96)
                .clipped()
                .saturation(saturation)
                .blur(radius: 42 * 96 / side, opaque: true)
                .drawingGroup()
                .scaleEffect(side / 96)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
