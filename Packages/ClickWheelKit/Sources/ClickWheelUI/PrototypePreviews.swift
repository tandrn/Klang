#if os(iOS) && DEBUG
import SwiftUI
import ClickWheelCore

#Preview("Interactive prototype") {
    PrototypeScreen(haptics: SilentWheelHaptics())
}

#Preview("Wheel surface") {
    WheelSurface(configuration: WheelConfiguration(), pressedZone: nil)
        .frame(width: 300, height: 300)
        .padding(24)
        .background(WheelPalette(.dark).body)
        .preferredColorScheme(.dark)
}

#endif
