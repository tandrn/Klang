#if os(iOS)
import Observation
import UIKit

@MainActor @Observable
final class ArtworkCache {
    let images = NSCache<NSURL, UIImage>()
    var generation = 0

    init() { images.totalCostLimit = 32 * 1024 * 1024 }
}
#endif
