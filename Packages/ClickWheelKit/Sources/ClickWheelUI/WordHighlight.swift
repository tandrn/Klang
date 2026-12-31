#if os(iOS)
import SwiftUI

struct WordHighlight: View {
    private struct Marker: TextAttribute {
        let index: Int
    }

    private struct Sweep: TextRenderer {
        let words: [TimedLine.Word]
        let time: Double
        let reduced: Bool

        func draw(layout: Text.Layout, in context: inout GraphicsContext) {
            for line in layout {
                for run in line {
                    guard let marker = run[Marker.self], words.indices.contains(marker.index) else {
                        context.draw(run)
                        continue
                    }
                    let word = words[marker.index]
                    let fraction = word.progress(at: time)
                    if fraction == 0 || fraction == 1 || reduced {
                        var ink = context
                        ink.opacity = time < word.start ? 0.53 : 1
                        ink.draw(run)
                    } else {
                        let edge = fraction * (Double(run.count) + 2)
                        for (index, glyph) in run.enumerated() {
                            let t = min(1, max(0, (edge - Double(index)) / 3))
                            var ink = context
                            ink.opacity = 0.53 + 0.47 * t * t * (3 - 2 * t)
                            ink.draw(glyph)
                        }
                    }
                }
            }
        }
    }

    let playback: Playback
    let words: [TimedLine.Word]
    var offset: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduced

    @Environment(\.scenePhase) private var phase
    @Environment(\.playbackMotionActive) private var motionActive

    var body: some View {
        let label = words.enumerated().reduce(Text(verbatim: "")) { text, entry in
            let part = Text(verbatim: entry.element.text).customAttribute(Marker(index: entry.offset))
            return Text("\(text)\(part)")
        }
        TimelineView(.animation(minimumInterval: reduced ? 0.1 : nil, paused: phase != .active || !motionActive || !playback.playing)) { _ in
            label.textRenderer(Sweep(words: words, time: LyricsTiming.lyricsTime(elapsed: playback.elapsed, offset: offset), reduced: reduced))
        }
        .accessibilityLabel(words.map(\.text).joined())
    }
}
#endif
