#if os(iOS)
import SwiftUI

struct WheelCenterButton: View {
    let pressed: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Circle()
            .fill(WheelPalette(scheme).body.shadow(.inner(
                color: .black.opacity(scheme == .dark ? 0.55 : 0.2),
                radius: pressed ? 5 : 2, y: pressed ? 3 : 1
            )))
            .overlay {
                Circle().strokeBorder(.linearGradient(
                    colors: [.black.opacity(0.16), .white.opacity(0.35)],
                    startPoint: .top, endPoint: .bottom
                ), lineWidth: 0.7)
            }
    }
}
#endif
