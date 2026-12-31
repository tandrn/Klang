#if os(iOS)
import SwiftUI

struct ModernPlayhead: View {
    let playback: Playback
    @Binding var seekFrame: CGRect
    @Environment(\.playbackMotionActive) private var visible
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.displayScale) private var displayScale
    @Environment(\.layoutDirection) private var direction
    @GestureState private var touching = false
    @State private var draft: ScrubPosition?

    var body: some View {
        let duration = playback.duration
        let width = seekFrame.width
        let editing = draft != nil
        let running = visible && phase == .active && playback.playing && !editing
        // Sample about once per physical pixel of travel. Long tracks still
        // update the clock within a quarter second of a change.
        let interval = min(0.25, max(1.0 / 60, duration / max(1, width * displayScale)))
        TimelineView(.animation(minimumInterval: reduced ? 0.25 : interval, paused: !running)) { tick in
            let time = draft?.time ?? playback.elapsed
            let fraction = min(1, max(0, time / max(0.01, duration)))
            VStack(spacing: -6) {
                ZStack {
                    Rectangle().fill(.primary.opacity(editing ? 0.28 : 0.2))
                        .overlay(alignment: .leading) {
                            Rectangle().fill(.primary).frame(width: width * fraction)
                        }
                        .clipShape(Capsule())
                        .animation(reduced ? nil : KlangMotion.scrub) { bar in
                            bar.frame(height: editing ? 10 : 5)
                        }
                    Circle().fill(.primary)
                        .frame(width: 11, height: 11)
                        .animation(reduced ? nil : KlangMotion.scrub) { thumb in
                            thumb.scaleEffect(editing ? 1.6 : 1)
                        }
                        .offset(x: width * (fraction - 0.5))
                }
                .frame(height: 44)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("playerSurface")) } action: {
                    seekFrame = $0
                }
                .contentShape(Rectangle())
                .gesture(scrub(width: width))
                .accessibilityRepresentation {
                    Slider(value: Binding(get: { time }, set: { playback.seek($0) }), in: 0...max(0.01, duration)) {
                        Text("Позиция")
                    }
                    .accessibilityIdentifier("seek")
                    .accessibilityValue(PlaybackTimes.clock(Int(time)))
                    .accessibilityAdjustableAction { direction in
                        playback.seek(playback.elapsed + (direction == .increment ? 10 : -10))
                    }
                    .accessibilityAction(named: "На секунду вперёд") { playback.seek(playback.elapsed + 1) }
                    .accessibilityAction(named: "На секунду назад") { playback.seek(playback.elapsed - 1) }
                }
                PlaybackTimes(time: time, duration: duration, editing: editing, precise: draft?.precise == true,
                              rolling: running && !reduced)
            }
            .task(id: Int(tick.date.timeIntervalSinceReferenceDate / 2)) {
                if running { await playback.synchronize() }
            }
        }
        .onChange(of: touching) { if !touching { draft = nil } }
    }

    private func scrub(width: CGFloat) -> some Gesture {
        func logicalX(_ x: CGFloat) -> CGFloat { direction == .rightToLeft ? width - x : x }
        return DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if draft == nil {
                    draft = ScrubPosition(start: logicalX(value.startLocation.x), width: width,
                                          duration: playback.duration, elapsed: playback.elapsed)
                }
                draft?.move(to: logicalX(value.location.x), verticalDistance: value.translation.height)
            }
            .onEnded { value in
                defer { self.draft = nil }
                guard var draft, visible, phase == .active else { return }
                draft.move(to: logicalX(value.location.x), verticalDistance: value.translation.height)
                playback.seek(draft.time)
            }
    }
}
#endif
