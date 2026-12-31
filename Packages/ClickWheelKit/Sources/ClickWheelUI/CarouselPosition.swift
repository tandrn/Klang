import Foundation

/// The label, visible window and transforms follow one interpolated position.
/// Limit work to the nearest nine covers, even for a multi-step wheel event.
struct CarouselPosition {
    let value: CGFloat
    let center: Int
    let visible: Range<Int>

    init?(_ position: CGFloat, count: Int) {
        guard count > 0, position.isFinite else { return nil }
        value = min(max(position, 0), CGFloat(count - 1))
        center = Int(value.rounded())
        visible = max(0, center - 4)..<min(count, center + 5)
    }
}
