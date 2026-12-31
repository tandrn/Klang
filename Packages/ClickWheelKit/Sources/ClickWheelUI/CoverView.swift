#if os(iOS)
import SwiftUI

struct CoverView: View {
    let track: Track
    let root: URL
    var small = false

    private struct Request: Equatable {
        let url: URL
        let generation: Int
    }

    @State private var loaded: (request: Request, image: UIImage?)?

    var body: some View {
        let cache = ArtworkCache.shared
        let url = track.artworkURL(in: root, small: small)
        let request = Request(url: url, generation: cache.generation)
        let image = loaded?.request == request ? loaded?.image : cache.cached(url)
        // A tile changes resolution as it moves through the center. Keep the
        // same track visible in either direction until the new image is ready.
        let preview = image ?? cache.cached(track.artworkURL(in: root, small: !small))
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if let preview {
                    Image(uiImage: preview).resizable().scaledToFill()
                } else {
                    RecordView()
                }
            }
            .clipShape(.rect(cornerRadius: small ? 6 : 12))
            .task(id: request) {
                guard loaded?.request != request else { return }
                let result = await cache.load(url, generation: request.generation)
                guard !Task.isCancelled, request.generation == cache.generation else { return }
                loaded = (request, result)
            }
            .onDisappear { loaded = nil }
    }
}

struct RecordView: View {
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func disc(_ radius: CGFloat) -> Path {
                let r = side * radius
                return Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.12)))
            let sheen: [Color] = [0.07, 0.29, 0.09, 0.06, 0.07, 0.28, 0.10, 0.06, 0.07].map { Color(white: $0) }
            context.fill(disc(0.47), with: .conicGradient(Gradient(colors: sheen), center: center, angle: .degrees(12)))
            for i in 0..<33 {
                context.stroke(disc(0.19 + CGFloat(i) * 0.0083),
                               with: .color(.white.opacity(i % 8 == 0 ? 0.20 : 0.08)), lineWidth: side * 0.002)
            }
            context.fill(disc(0.164), with: .color(Color(white: 0.75)))
            context.fill(disc(0.022), with: .color(.black))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
#endif
