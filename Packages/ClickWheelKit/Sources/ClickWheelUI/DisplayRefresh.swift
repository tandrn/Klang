#if os(iOS)
import SwiftUI
import UIKit

/// One passive hint for the entire scene, including presented sheets. UIKit
/// schedules the actual frames. A stationary screen has no display-link loop.
struct DisplayRefresh: UIViewRepresentable {
    let active: Bool

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {
        view.active = active
    }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) {
        view.detach()
    }

    final class Anchor: UIView {
        private var link: UIUpdateLink?
        var active = false {
            didSet { link?.isEnabled = active }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard let scene = window?.windowScene else { return }
            let maximum = Float(min(120, scene.screen.maximumFramesPerSecond))
            guard maximum > 60 else { return }
            let link = UIUpdateLink(windowScene: scene)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maximum, preferred: maximum)
            // Passive by default. Even assigning false invokes UIKit's
            // action-handler requirement and traps on iOS 27.2.1.
            link.isEnabled = active
            self.link = link
        }

        func detach() {
            link?.isEnabled = false
            link = nil
        }
    }
}
#endif
