#if os(iOS)
import SwiftUI

struct Playhead: View {
    let playback: Playback
    @State private var draft: Double?

    @Environment(\.playbackMotionActive) private var motionActive

    var body: some View {
        TimelineView(.periodic(from: .now, by: motionActive && playback.playing ? 0.25 : 3600)) { context in
            let time = draft ?? playback.elapsed
            let duration = max(0.01, playback.duration)
            VStack(spacing: 0) {
                Slider(value: Binding(get: { time }, set: { draft = $0 }),
                       in: 0...duration, onEditingChanged: { editing in
                    if !editing, let draft {
                        playback.seek(draft)
                        self.draft = nil
                    }
                }) { Text("Позиция") }
                .tint(.primary)
                .accessibilityIdentifier("seek")
                .accessibilityValue(clock(time))
                .accessibilityAdjustableAction { direction in
                    playback.seek(time + (direction == .increment ? 10 : -10))
                }
                HStack {
                    Text(clock(time)).accessibilityIdentifier("elapsed")
                    Spacer()
                    Text("−\(clock(duration - time))")
                }
                // A newly sampled time replaces the stale one as the panel opens.
                .contentTransition(.identity)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.primary.opacity(0.8))
            }
            .task(id: Int(context.date.timeIntervalSinceReferenceDate / 2)) {
                if motionActive && draft == nil { await playback.synchronize() }
            }
        }
        .onChange(of: playback.current?.id) { draft = nil }
    }

    private func clock(_ time: Double) -> String {
        let seconds = Int(max(0, time))
        return "\(seconds / 60):" + (seconds % 60).formatted(.number.precision(.integerLength(2)))
    }
}
#endif
