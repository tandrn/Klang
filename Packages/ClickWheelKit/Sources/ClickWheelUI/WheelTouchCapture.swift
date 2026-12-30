#if os(iOS)
import SwiftUI
import UIKit
import ClickWheelCore

/// UIKit is used only at the input boundary: explicit touch IDs, cancellation,
/// and window-wide second-finger detection are not exposed by DragGesture.
struct WheelTouchCapture: UIViewRepresentable {
    let model: PrototypeModel

    func makeUIView(context: Context) -> WheelTouchSurface {
        WheelTouchSurface(model: model)
    }

    func updateUIView(_ uiView: WheelTouchSurface, context: Context) {
        uiView.model = model
    }

    static func dismantleUIView(_ uiView: WheelTouchSurface, coordinator: ()) {
        uiView.detach()
    }
}
#endif
