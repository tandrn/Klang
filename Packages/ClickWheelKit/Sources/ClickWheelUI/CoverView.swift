#if os(iOS)
import SwiftUI

struct CoverView: View {
    let track: Track
    let root: URL
    var small = false

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if let cover = track.artwork(in: root, small: small) {
                    Image(uiImage: cover).resizable().scaledToFill()
                } else {
                    RecordView()
                }
            }
            .clipShape(.rect(cornerRadius: small ? 6 : 12))
            .accessibilityHidden(true)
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
            context.fill(disc(0.164), with: .color(Color(red: 0.99, green: 0.32, blue: 0.12)))
            context.fill(disc(0.022), with: .color(.black))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
#endif
