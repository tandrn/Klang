#if os(iOS)
import SwiftUI

/// Two halves of a triangle open into the pause bars. A single interpolated
/// path can reverse at any point without shrinking either symbol to zero.
@Animatable
struct PlayPauseGlyph: Shape {
    var progress: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        let t = min(1, max(0, progress))
        let unit = min(rect.width, rect.height) / 36
        let full: CGFloat = 14
        let middle = full * (1 + t) / 2
        var path = Path()
        func half(from x: CGFloat, height left: CGFloat, to end: CGFloat, height right: CGFloat) {
            let a = rect.minX + x * unit, b = rect.minX + end * unit
            path.move(to: CGPoint(x: a, y: rect.midY - left * unit))
            path.addLine(to: CGPoint(x: b, y: rect.midY - right * unit))
            path.addLine(to: CGPoint(x: b, y: rect.midY + right * unit))
            path.addLine(to: CGPoint(x: a, y: rect.midY + left * unit))
            path.closeSubpath()
        }
        half(from: 7, height: full, to: 19.5 - 7 * t, height: middle)
        half(from: 19.5 + 4 * t, height: middle, to: 32 - 3 * t, height: full * t)
        return path
    }
}
#endif
