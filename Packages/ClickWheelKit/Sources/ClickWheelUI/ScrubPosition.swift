#if os(iOS)
import Foundation

/// A local preview for one touch. Only the horizontal distance since the
/// previous sample is scaled, so moving vertically never changes the time.
struct ScrubPosition {
    private let duration: Double
    private let width: CGFloat
    private let secondsPerPoint: Double
    private var lastX: CGFloat
    private(set) var time: Double
    private(set) var precise = false

    init?(start: CGFloat, width: CGFloat, duration: Double, elapsed: Double) {
        guard width > 0, duration > 0, duration.isFinite else { return nil }
        self.duration = duration
        self.width = width
        secondsPerPoint = duration / width
        lastX = min(width, max(0, start))
        // Let the user pick up the thumb off-center without skipping a beat.
        let nearThumb = lastX > 0 && lastX < width && abs(lastX - elapsed / secondsPerPoint) <= 12
        time = min(nearThumb ? elapsed : lastX * secondsPerPoint, max(0, duration - 0.01))
    }

    mutating func move(to x: CGFloat, verticalDistance: CGFloat) {
        let x = min(width, max(0, x))
        let depth = min(1, max(0, (abs(verticalDistance) - 40) / 90))
        precise = depth > 0
        // At full precision a tenth of a second takes at least four points,
        // even for a very long recording.
        let rate = secondsPerPoint * pow(min(0.1, 0.025 / secondsPerPoint), depth)
        time += (x - lastX) * rate
        if x != lastX && !precise && (x == 0 || x == width) { time = x == 0 ? 0 : duration }
        time = min(max(0, time), max(0, duration - 0.01))
        lastX = x
    }
}
#endif
