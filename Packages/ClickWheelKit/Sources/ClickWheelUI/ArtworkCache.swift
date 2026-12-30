#if os(iOS)
import SwiftUI
import Observation
import UIKit

@MainActor @Observable
final class ArtworkCache {
    let images = NSCache<NSURL, UIImage>()
    var generation = 0

    init() { images.totalCostLimit = 32 * 1024 * 1024 }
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
