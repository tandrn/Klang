#if os(iOS)
import SwiftUI

struct ModernPlayButton: View {
    let model: PrototypeModel
    var compact = false
    @ScaledMetric(relativeTo: .title3) private var smallSize = 19.0
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let playing = model.playback.playing
        let side: CGFloat = compact ? smallSize : 36
        Button { model.apply(.playPause) } label: {
            ZStack {
                PlayPauseGlyph(progress: playing ? 1 : 0)
                    .fill(.primary)
                    .stroke(.primary, style: StrokeStyle(lineWidth: side * 0.12, lineJoin: .round))
                    .frame(width: side, height: side)
                    .compositingGroup()
                    .id(reduced && playing)
                    .transition(.opacity)
            }
            .animation(reduced ? KlangMotion.fade : KlangMotion.feedback, value: playing)
            .frame(width: compact ? 44 : 52, height: compact ? 44 : 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(reduced: reduced))
        .accessibilityLabel(playing ? "Пауза" : "Воспроизвести")
        .accessibilityIdentifier(compact ? "miniToggle" : "toggle")
    }

    private struct PressStyle: ButtonStyle {
        let reduced: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduced ? 0.9 : 1)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .animation(KlangMotion.press, value: configuration.isPressed)
        }
    }
}
#endif
