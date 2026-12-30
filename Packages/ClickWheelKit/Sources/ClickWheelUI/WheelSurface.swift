#if os(iOS)
import SwiftUI
import ClickWheelCore

struct WheelSurface: View {
    let configuration: WheelConfiguration
    let pressedZone: WheelPressZone?
    var playing = false
    var inPlayer = false
    var editing = false
    var favorite: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let radialOffset = side * 0.36
            let palette = WheelPalette(scheme)
            let dark = scheme == .dark
            ZStack {
                Circle()
                    .fill(palette.ring)
                    .overlay {
                        Circle().fill(.linearGradient(
                            colors: [.white.opacity(dark ? 0.045 : 0.4), .black.opacity(0.045)],
                            startPoint: .top, endPoint: .bottom))
                    }
                    .overlay {
                        Circle().strokeBorder(.linearGradient(
                            colors: [.white.opacity(dark ? 0.22 : 0.92), .black.opacity(0.18)],
                            startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(dark ? 0.42 : 0.13), radius: 2, y: 1)
                    .shadow(color: .black.opacity(dark ? 0.32 : 0.10), radius: 11, y: 7)

                Image(systemName: inPlayer ? "chevron.left" : "square.grid.2x2")
                    .fontWeight(.semibold)
                    .opacity(pressedZone == .menu ? 0.45 : 1)
                    .scaleEffect(pressedZone == .menu ? configuration.pressedScale : 1)
                    .offset(y: -radialOffset)
                Image(systemName: editing ? "delete.left" : "backward.end.fill")
                    .opacity(pressedZone == .previous ? 0.42 : 1)
                    .scaleEffect(pressedZone == .previous ? 0.88 : 1)
                    .offset(x: -radialOffset)
                Image(systemName: editing ? "globe" : "forward.end.fill")
                    .opacity(pressedZone == .next ? 0.42 : 1)
                    .scaleEffect(pressedZone == .next ? 0.88 : 1)
                    .offset(x: radialOffset)
                Image(systemName: favorite.map { $0 ? "heart.fill" : "heart" } ?? (editing ? "checkmark" : playing ? "pause.fill" : "play.fill"))
                    .foregroundStyle(favorite == true ? Color.primary : palette.icon)
                    .symbolEffect(.bounce, value: !reduceMotion && favorite == true)
                    .opacity(pressedZone == .playPause ? 0.42 : 1)
                    .scaleEffect(pressedZone == .playPause ? 0.88 : 1)
                    .offset(y: radialOffset)
                WheelCenterButton(pressed: pressedZone == .center)
                    .frame(width: side * configuration.centerHitRatio)
                    .scaleEffect(pressedZone == .center ? configuration.pressedScale : 1)
            }
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(palette.icon)
            .animation(reduceMotion ? nil : .spring(response: configuration.springResponse,
                                                    dampingFraction: configuration.springDamping),
                       value: pressedZone)
            .frame(width: side, height: side)
        }
        .accessibilityHidden(true)
    }
}
#endif
