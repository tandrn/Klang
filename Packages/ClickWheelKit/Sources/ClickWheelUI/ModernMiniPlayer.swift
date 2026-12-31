#if os(iOS)
import SwiftUI

struct ModernMiniPlayer: View {
    @Environment(MiniMotion.self) private var motion
    @GestureState private var dragging = false
    @State private var horizontal: Bool?
    @State private var shift = CGSize.zero
    let model: PrototypeModel
    let track: Track
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.verticalSizeClass) private var vertical

    @Environment(\.playbackMotionActive) private var motionActive

    var body: some View {
        let side: CGFloat = vertical == .compact ? 44 : 52
        let favorite = model.settings.favorites.contains(track.id)
        let progress = motion.progress(expanded: model.inPlayer)
        HStack(spacing: 0) {
            Button { model.showCurrent() } label: {
                HStack(spacing: 10) {
                    CoverView(track: track, root: model.library.root, small: true)
                        .frame(width: side, height: side)
                        .onGeometryChange(for: CGRect.self) { active ? $0.frame(in: .global) : .zero } action: {
                            if !$0.isEmpty { motion.cover = $0 }
                        }
                        .modifier(FlightOpacity(progress: reduced ? 1 : 1 - progress, range: 0.97...0.99))
                        .animation(reduced ? nil : KlangMotion.player, value: model.inPlayer)
                    VStack(alignment: .leading, spacing: 3) {
                        label(track.title).font(.body.weight(.semibold))
                        label(track.artist).font(.subheadline).foregroundStyle(.secondary)
                        TimelineView(.periodic(from: .now, by: motionActive && model.playback.playing ? 0.5 : 3600)) { _ in
                            let elapsed = model.playback.elapsed
                            ProgressView(value: min(1, elapsed / max(0.01, track.duration)))
                                .progressViewStyle(.linear).tint(.primary).scaleEffect(x: 1, y: 0.55)
                                .animation(reduced ? nil : .linear(duration: 0.45), value: elapsed)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(track.id).transition(.opacity)
                .offset(x: shift.width)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(track.title), \(track.artist.isEmpty ? track.credit : track.artist)")
            .accessibilityIdentifier("miniPlayer")
            .padding(.trailing, 4)
            Button { model.perform(.favorite(track.id)) } label: {
                icon(favorite ? "heart.fill" : "heart")
            }.accessibilityLabel(favorite ? "Убрать из избранного" : "В избранное")
            Button { model.apply(.playPause) } label: {
                icon(model.playback.playing ? "pause.fill" : "play.fill")
            }.accessibilityLabel(model.playback.playing ? "Пауза" : "Воспроизвести").accessibilityIdentifier("miniToggle")
            Button { model.apply(.next) } label: {
                icon("forward.fill")
            }.accessibilityLabel("Следующий")
            Button { model.present(.queue) } label: {
                icon("list.bullet")
            }.accessibilityLabel("Очередь").accessibilityIdentifier("miniQueue")
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 9)
        .frame(maxWidth: 620)
        .onGeometryChange(for: CGRect.self) { active ? $0.frame(in: .global) : .zero } action: {
            if !$0.isEmpty { motion.bar = $0 }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .contentShape(Rectangle())
        .offset(y: shift.height)
        .opacity(max(0, 1 - shift.height / 95))
        .highPriorityGesture(swipe)
        .onChange(of: dragging) {
            if !dragging, horizontal != nil { settle() }
        }
        .accessibilityAction(named: "Предыдущая песня") { model.apply(.previous) }
        .accessibilityAction(named: "Скрыть мини-плеер") {
            if !model.playback.playing { model.miniHidden = true }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .animation(KlangMotion.content, value: track.id)
        .animation(reduced ? nil : KlangMotion.feedback, value: favorite)
        .animation(reduced ? nil : KlangMotion.feedback, value: model.playback.playing)
    }

    @ViewBuilder private func label(_ text: String) -> some View {
        // Horizontal scrolling inside this button would compete with skipping.
        if reduced { Text(text).lineLimit(1) }
        else { MarqueeText(text) }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                let d = value.translation
                if horizontal == nil { horizontal = abs(d.width) > abs(d.height) }
                guard !reduced else { return }
                if horizontal == true {
                    shift.width = 32 * tanh(d.width / 90)
                } else {
                    motion.drag(up: -d.height, expanded: false)
                    shift.height = max(0, d.height) * (model.playback.playing ? 0.08 : 0.85)
                }
            }
            .onEnded { value in
                let d = value.translation
                let projected = value.predictedEndTranslation
                if horizontal == true {
                    if abs(d.width) > 48 || (abs(d.width) > 18 && abs(projected.width) > 85) {
                        model.apply(d.width < 0 ? .next : .previous)
                    }
                } else if d.height < -85 || (d.height < -20 && projected.height < -130) {
                    model.showCurrent()
                } else if !model.playback.playing && (d.height > 55 || (d.height > 18 && projected.height > 90)) {
                    model.miniHidden = true
                }
                settle()
            }
    }

    private func settle() {
        horizontal = nil
        motion.settle()
        withAnimation(reduced ? nil : KlangMotion.feedback) { shift = .zero }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.title3.weight(.medium))
            .contentTransition(reduced ? .opacity : .symbolEffect(.replace))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

struct TabSurface: ViewModifier {
    let model: PrototypeModel
    let tab: LibraryTab
    @Environment(\.accessibilityReduceMotion) private var reduced

    @State private var entered = false

    func body(content: Content) -> some View {
        let active = model.libraryTab == tab
        let visible = model.playback.current != nil && !model.miniHidden
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .opacity(entered || !active ? 1 : 0.84)
                .onAppear { withAnimation(reduced ? KlangMotion.fade : KlangMotion.content) { entered = true } }
                .onDisappear { entered = false }
            if visible, let track = model.playback.current {
                ModernMiniPlayer(model: model, track: track, active: active)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(reduced ? .opacity : .offset(y: 24).combined(with: .opacity))
            }
        }
        .environment(\.playbackMotionActive, active && !model.inPlayer)
        .animation(reduced ? KlangMotion.fade : KlangMotion.panel, value: visible)
    }
}
#endif
