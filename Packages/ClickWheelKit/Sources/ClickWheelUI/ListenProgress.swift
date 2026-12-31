/// One pass through a recording. Seeking splits the pass into disjoint heard ranges.
struct ListenProgress: Codable {
    private var heard: [Range<Double>] = []
    private(set) var counted = false

    func remaining(_ duration: Double) -> Double {
        max(0, duration * 0.75 - heard.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) })
    }

    mutating func record(from start: Double, to end: Double, duration: Double) -> Bool {
        guard !counted, duration.isFinite, duration > 0, start.isFinite, end.isFinite else { return false }
        var lower = max(0, start)
        var upper = min(duration, end)
        guard upper > lower else { return false }
        let first = heard.firstIndex { $0.upperBound >= lower } ?? heard.endIndex
        var last = first
        while last < heard.endIndex, heard[last].lowerBound <= upper {
            lower = min(lower, heard[last].lowerBound)
            upper = max(upper, heard[last].upperBound)
            last += 1
        }
        heard.replaceSubrange(first..<last, with: [lower..<upper])
        counted = remaining(duration) == 0
        if counted { heard.removeAll() }
        return counted
    }
}
