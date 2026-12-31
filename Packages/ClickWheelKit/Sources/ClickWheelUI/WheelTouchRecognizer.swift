#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass
import ClickWheelCore

/// A window recognizer sees an additional finger even outside the wheel.
/// It accepts the first touch only when UIKit hit-tests the wheel surface;
/// it cannot intercept touches on the debug sheet or another screen.
@MainActor
final class WheelTouchRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var surface: WheelTouchSurface?
    private var primary: UITouch?

    init(surface: WheelTouchSurface) {
        self.surface = surface
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let surface else { state = .failed; return }
        if primary != nil {
            terminate()
            return
        }
        guard touches.count == 1, activeCount(event) == 1,
              let touch = touches.first, let hit = touch.view,
              hit === surface || hit.isDescendant(of: surface),
              surface.bounds.width > 0 else { state = .failed; return }
        guard surface.model.begin(point(touch, on: surface), radius: radius(surface), time: touch.timestamp)
        else { state = .failed; return }
        primary = touch
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let primary, let surface else { return }
        guard activeCount(event) == 1 else { terminate(); return }
        guard touches.contains(primary) else { return }
        surface.model.move(point(primary, on: surface), radius: radius(surface), time: primary.timestamp)
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let primary, touches.contains(primary), let surface else { return }
        let p = point(primary, on: surface)
        // The last physical sample may differ from the last move notification.
        surface.model.move(p, radius: radius(surface), time: primary.timestamp)
        surface.model.end(p, radius: radius(surface), time: primary.timestamp)
        self.primary = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        terminate()
    }

    override func reset() {
        if primary != nil { surface?.model.cancel() }
        primary = nil
        super.reset()
    }

    private func terminate() {
        surface?.model.cancel()
        primary = nil
        state = (state == .began || state == .changed) ? .cancelled : .failed
    }

    // Do not block UIKit controls, interactive navigation or system gestures.
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

    private func activeCount(_ event: UIEvent) -> Int {
        event.allTouches?.count(where: { $0.phase != .ended && $0.phase != .cancelled }) ?? 0
    }

    private func radius(_ view: UIView) -> Double {
        Double(min(view.bounds.width, view.bounds.height) / 2)
    }

    private func point(_ touch: UITouch, on view: UIView) -> WheelPoint {
        let location = touch.location(in: view)
        return WheelPoint(x: Double(location.x - view.bounds.midX),
                          y: Double(location.y - view.bounds.midY))
    }
}
#endif
