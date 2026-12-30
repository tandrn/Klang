#if os(iOS)
import UIKit

@MainActor
final class WheelTouchSurface: UIView {
    var model: PrototypeModel
    private var recognizer: WheelTouchRecognizer?
    private weak var installedWindow: UIWindow?
    private var previousMultipleTouchEnabled: Bool?

    init(model: PrototypeModel) {
        self.model = model
        super.init(frame: .zero)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { return nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard installedWindow !== window else { return }
        detach()
        guard let window else { return }
        let recognizer = WheelTouchRecognizer(surface: self)
        self.recognizer = recognizer
        installedWindow = window
        previousMultipleTouchEnabled = window.isMultipleTouchEnabled
        window.isMultipleTouchEnabled = true
        window.addGestureRecognizer(recognizer)
    }

    func detach() {
        if let recognizer {
            model.cancel()
            installedWindow?.removeGestureRecognizer(recognizer)
        }
        if let previousMultipleTouchEnabled { installedWindow?.isMultipleTouchEnabled = previousMultipleTouchEnabled }
        previousMultipleTouchEnabled = nil
        recognizer = nil
        installedWindow = nil
    }
}
#endif
