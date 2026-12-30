#if os(iOS)
import SwiftUI

struct ModernScreen<Backdrop: View>: View {
    let model: PrototypeModel
    let wide: Bool
    @ViewBuilder let backdrop: () -> Backdrop
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = MiniMotion()
    @State private var mini = CGRect.zero
    @State private var large = CGRect.zero
    @GestureState(resetTransaction: Transaction(animation: KlangMotion.player)) private var pull: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let reading = model.panel == .lyrics && !model.closingLyrics
            let travel = max(1, proxy.size.height + proxy.safeAreaInsets.top)
            let distance = mini.width > 0 ? max(1, mini.minY - proxy.frame(in: .global).minY + proxy.safeAreaInsets.top - 9) : travel
            let progress = model.inPlayer ? max(0, 1 - pull / distance) : min(1, motion.lift / distance)
            let origin = proxy.frame(in: .global).origin
            let target = mini.offsetBy(dx: -origin.x, dy: -origin.y)
            ZStack {
                ModernLibrary(model: model, miniFrame: $mini)
                    .environment(motion)
                    .onChange(of: model.playback.playing) {
                        if model.playback.playing { model.miniHidden = false }
                    }
                    .allowsHitTesting(!model.inPlayer)
                    .accessibilityHidden(model.inPlayer)
                if let track = model.playback.current {
                    ModernPlayer(model: model, track: track, wide: wide, coverFrame: $large)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .coordinateSpace(name: "playerSurface")
                        .environment(\.playbackMotionActive, model.inPlayer && !reading)
                        .modifier(FlightOpacity(progress: reading ? 0 : 1, range: reduced ? 0...1 : 0.32...1))
                        .background {
                            Color(uiColor: .systemBackground)
                                .overlay { backdrop() }
                                .clipShape(.rect(cornerRadius: 28 * (1 - progress)))
                                .ignoresSafeArea()
                        }
                        .contentShape(Rectangle())
                        .simultaneousGesture(dismissal(distance))
                        .offset(y: reduced ? 0 : (1 - progress) * distance)
                        .modifier(FlightOpacity(progress: progress, range: reduced ? 0...1 : 0...0.2))
                        .accessibilityHidden(!model.inPlayer)
                        .allowsHitTesting(model.inPlayer)
                    if large.width > 0 {
                        let small = target.width > 0 && !reduced ? target : large
                        let side = small.width + (large.width - small.width) * progress
                        ZStack {
                            CoverView(track: track, root: model.library.root)
                                .id(track.id)
                                .transition(.opacity)
                        }
                        .animation(reduced ? nil : .easeInOut(duration: 0.26), value: track.id)
                        .frame(width: large.width, height: large.width)
                        .scaleEffect(side / large.width)
                        .shadow(color: .black.opacity(0.18 * progress), radius: 16 * progress, y: 9 * progress)
                        .position(x: small.midX + (large.midX - small.midX) * progress,
                                  y: small.midY + (large.midY - small.midY) * progress)
                        .modifier(FlightOpacity(progress: progress, range: reduced ? 0...1 : 0...0.035))
                        .modifier(FlightOpacity(progress: reading ? 0 : 1, range: reduced ? 0...1 : 0.32...1))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
            .animation(reduced ? KlangMotion.fade : KlangMotion.player, value: model.inPlayer)
        }
    }

    private func dismissal(_ travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($pull) { value, state, _ in
                let delta = value.translation
                guard !reduced, state > 0 || delta.height > abs(delta.width) * 1.15 else { return }
                state = max(0, min(travel, delta.height))
            }
            .onEnded { value in
                let delta = value.translation
                guard delta.height > abs(delta.width) * 1.15, delta.height > 24 else { return }
                if delta.height > travel * 0.25 || value.predictedEndTranslation.height > travel * 0.42 {
                    model.apply(.menu)
                }
            }
    }
}
#endif
