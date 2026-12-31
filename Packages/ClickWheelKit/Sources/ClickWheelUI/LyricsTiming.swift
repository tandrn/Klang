#if os(iOS)
import Foundation

enum LyricsTiming {
    static let limits = -30.0...30.0

    /// Positive values delay lyrics relative to the audio. Source timestamps stay intact.
    static func normalizedOffset(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return (min(limits.upperBound, max(limits.lowerBound, value)) * 10).rounded() / 10
    }

    static func activeLine(in lines: [TimedLine], elapsed: Double, offset: Double) -> Int? {
        guard let first = lines.first, first.time >= 0 else { return nil }
        let time = lyricsTime(elapsed: elapsed, offset: offset)
        var low = 0, high = lines.count
        while low < high {
            let mid = low + (high - low) / 2
            if lines[mid].time <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    static func lyricsTime(elapsed: Double, offset: Double) -> Double {
        elapsed - normalizedOffset(offset)
    }

    static func seekTime(for line: TimedLine, offset: Double) -> Double {
        max(0, line.time + normalizedOffset(offset))
    }
}
#endif
