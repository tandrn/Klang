#if os(iOS)
import SwiftUI

struct ModernScreen<Backdrop: View>: View {
    let model: PrototypeModel
    let wide: Bool
    @ViewBuilder let backdrop: () -> Backdrop
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = MiniMotion()
    @State private var swipe = CoverSwipe()
    @State private var large = CGRect.zero
    @State private var seekFrame = CGRect.zero
    @GestureState private var dragging = false
    @State private var intent: DragIntent?

    private enum DragIntent: Equatable {
        case dismiss, queue, page(String), ignored
    }

    var body: some View {
        // Resolve the queue once per selection, outside the interactive layout.
        let current = model.playback.current
        let paging = !reduced && model.inPlayer && model.queue.order.count > 1
        let index = paging ? current.flatMap { model.queue.order.firstIndex(of: $0.id) } : nil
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
                if let track = current {
                    ModernPlayer(model: model, track: track, wide: wide, coverFrame: $large, seekFrame: $seekFrame,
                                 source: small, progress: progress, swipe: swipe)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .environment(\.playbackMotionActive, (model.inPlayer || progress > 0) && !reading)
                        .modifier(FlightOpacity(progress: reading ? 0 : 1, range: KlangMotion.lyricsReveal))
                        .background {
                            Color(uiColor: .systemBackground)
                                .overlay { backdrop() }
                                .clipShape(PlayerOutline(bar: bar, progress: morph ? progress : 1))
                                .ignoresSafeArea()
                        }
                        .contentShape(Rectangle())
                        .simultaneousGesture(playerDrag(travel: bar.isEmpty ? proxy.size.height : bar.minY))
                        .coordinateSpace(.named("playerSurface"))
                        .onChange(of: dragging) {
                            if !dragging, intent != nil { finishDrag() }
                        }
                        .onChange(of: track.id) {
                            if case .page = intent {
                                intent = .ignored
                                swipe.settle()
                            }
                        }
                        .modifier(FlightOpacity(progress: progress, range: morph ? 0...0.12 : 0...1))
                        .accessibilityElement(children: .contain)
                        .accessibilityHidden(true, isEnabled: !model.inPlayer)
                        .allowsHitTesting(model.inPlayer)
                    if large.width > 0 {
                        PlayerCovers(model: model, track: track, queueIndex: index, swipe: swipe, source: small,
                                     target: large, progress: morph ? progress : 1)
                            .modifier(FlightOpacity(progress: progress, range: morph ? 0...0.015 : 0...1))
                            .modifier(FlightOpacity(progress: reading ? 0 : 1, range: KlangMotion.lyricsReveal))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .animation(reduced ? KlangMotion.fade : KlangMotion.player, value: model.inPlayer)
        }
    }

    private func playerDrag(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                let delta = value.translation
                if intent == nil {
                    // A vertical drag starting on the time slider adjusts precision.
                    if seekFrame.contains(value.startLocation) {
                        intent = .ignored
                    } else if delta.height > abs(delta.width) * 1.15 {
                        intent = .dismiss
                    } else if large.contains(value.startLocation), let track = model.playback.current {
                        intent = abs(delta.width) > abs(delta.height) ? .page(track.id) : .queue
                    } else {
                        intent = .ignored
                    }
                }
                guard !reduced else { return }
                switch intent {
                case .dismiss: motion.drag(up: -delta.height, expanded: true)
                case .page where model.queue.order.count > 1: swipe.translation = delta.width
                default: break
                }
            }
            .onEnded { value in
                defer { finishDrag() }
                let delta = value.translation
                let projected = value.predictedEndTranslation
                guard model.inPlayer, model.panel == nil else { return }
                switch intent {
                case .dismiss where delta.height > max(24, abs(delta.width)):
                    if delta.height > travel * 0.25 || projected.height > travel * 0.42 { model.apply(.menu) }
                case .queue where -delta.height > max(55, abs(delta.width)):
                    model.present(.queue)
                case .page(let id) where id == model.playback.current?.id && abs(delta.width) > abs(delta.height):
                    if let action = CoverSwipe.action(distance: delta.width, projected: projected.width, width: large.width) {
                        swipe.turn(action, in: model)
                    }
                default: break
                }
            }
    }

    private func finishDrag() {
        intent = nil
        swipe.settle()
        motion.settle()
    }
}
#endif
