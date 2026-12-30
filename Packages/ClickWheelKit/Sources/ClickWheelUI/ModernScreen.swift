#if os(iOS)
import SwiftUI

struct ModernScreen<Backdrop: View>: View {
    let model: PrototypeModel
    let wide: Bool
    @ViewBuilder let backdrop: () -> Backdrop
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = MiniMotion()
    @State private var large = CGRect.zero
    @GestureState private var dragging = false
    @State private var pulling: Bool?

    var body: some View {
        GeometryReader { proxy in
            let reading = model.panel == .lyrics && !model.closingLyrics
            let progress = motion.progress(expanded: model.inPlayer)
            let origin = proxy.frame(in: .global).origin
            let bar = motion.bar.offsetBy(dx: proxy.safeAreaInsets.leading - origin.x,
                                          dy: proxy.safeAreaInsets.top - origin.y)
            let morph = !reduced && !bar.isEmpty && !motion.cover.isEmpty && !large.isEmpty
            let small = morph ? motion.cover.offsetBy(dx: -origin.x, dy: -origin.y) : large
            ZStack {
                ModernLibrary(model: model)
                    .environment(motion)
                    .onChange(of: model.playback.playing) {
                        if model.playback.playing { model.miniHidden = false }
                    }
                    .allowsHitTesting(!model.inPlayer)
                    .accessibilityHidden(true, isEnabled: model.inPlayer)
                if let track = model.playback.current {
                    ModernPlayer(model: model, track: track, wide: wide, coverFrame: $large,
                                 source: small, progress: progress)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .coordinateSpace(name: "playerSurface")
                        .environment(\.playbackMotionActive, (model.inPlayer || progress > 0) && !reading)
                        .modifier(FlightOpacity(progress: reading ? 0 : 1, range: reduced ? 0...1 : 0.32...1))
                        .background {
                            Color(uiColor: .systemBackground)
                                .overlay { backdrop() }
                                .clipShape(PlayerOutline(bar: bar, progress: morph ? progress : 1))
                                .ignoresSafeArea()
                        }
                        .contentShape(Rectangle())
                        .simultaneousGesture(dismissal(bar.isEmpty ? proxy.size.height : bar.minY))
                        .onChange(of: dragging) {
                            if !dragging, pulling != nil { finishPull() }
                        }
                        .modifier(FlightOpacity(progress: progress, range: morph ? 0...0.12 : 0...1))
                        .accessibilityHidden(true, isEnabled: !model.inPlayer)
                        .allowsHitTesting(model.inPlayer)
                    if large.width > 0 {
                        ZStack {
                            CoverView(track: track, root: model.library.root)
                                .id(track.id)
                                .transition(.opacity)
                        }
                        .animation(reduced ? nil : .easeInOut(duration: 0.26), value: track.id)
                        .modifier(PlayerCoverFlight(source: small, target: large, progress: morph ? progress : 1))
                        .modifier(FlightOpacity(progress: progress, range: morph ? 0...0.015 : 0...1))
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
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                let delta = value.translation
                if pulling == nil { pulling = delta.height > abs(delta.width) * 1.15 }
                guard !reduced, pulling == true else { return }
                motion.drag(up: -delta.height, expanded: true)
            }
            .onEnded { value in
                defer { finishPull() }
                let delta = value.translation
                guard pulling == true, delta.height > abs(delta.width), delta.height > 24 else { return }
                if delta.height > travel * 0.25 || value.predictedEndTranslation.height > travel * 0.42 {
                    model.apply(.menu)
                }
            }
    }

    private func finishPull() {
        pulling = nil
        motion.settle()
    }
}
#endif
