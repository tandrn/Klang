#if os(iOS)
import SwiftUI

struct PlaybackTimes: View {
    private let elapsed: Int
    private let remaining: Int
    let editing: Bool
    let precise: Bool
    let rolling: Bool

    init(time: Double, duration: Double, editing: Bool, precise: Bool, rolling: Bool) {
        // Round the total once so the two labels always add up. Store whole
        // display units to avoid reformatting on every movement of the thumb.
        let units = precise ? 10.0 : 1.0
        elapsed = Int(time * units)
        remaining = max(0, Int((duration * units).rounded()) - elapsed)
        self.editing = editing
        self.precise = precise
        self.rolling = rolling
    }

    var body: some View {
        HStack {
            Text(Self.clock(elapsed, precise: precise))
                .contentTransition(rolling ? .numericText(value: Double(elapsed)) : .identity)
                .accessibilityIdentifier("elapsed")
                .layoutPriority(1)
            ViewThatFits(in: .horizontal) {
                Text("Точная перемотка")
                Text("Точно")
                Color.clear.frame(width: 0, height: 0)
            }
            .frame(maxWidth: .infinity)
            .opacity(precise ? 0.82 : 0)
            .animation(KlangMotion.fade, value: precise)
            .accessibilityHidden(true)
            Text("−\(Self.clock(remaining, precise: precise))")
                .contentTransition(rolling ? .numericText(value: Double(remaining)) : .identity)
                .accessibilityIdentifier("remaining")
                .layoutPriority(1)
        }
        .font(.caption.monospacedDigit().weight(.medium))
        .lineLimit(1)
        .foregroundStyle(.primary.opacity(editing ? 1 : 0.78))
        .animation(nil, value: rolling)
        .animation(rolling ? KlangMotion.press : nil, value: elapsed)
    }

    static func clock(_ units: Int, precise: Bool = false) -> String {
        let time = precise ? Duration.milliseconds(units * 100) : Duration.seconds(units)
        let digits = precise ? 1 : 0
        let pattern: Duration.TimeFormatStyle.Pattern = time >= .seconds(3600)
            ? .hourMinuteSecond(padHourToLength: 1, fractionalSecondsLength: digits)
            : .minuteSecond(padMinuteToLength: 1, fractionalSecondsLength: digits)
        return time.formatted(.time(pattern: pattern))
    }
}
#endif
