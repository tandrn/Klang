#if os(iOS)
import Foundation

struct TimedLine: Equatable, Sendable, Codable {
    let time: Double
    let text: String
    var words: [Word]?

    struct Word: Equatable, Codable, Sendable {
        let text: String
        let start: Double
        let end: Double

        func progress(at time: Double) -> Double {
            guard end > start else { return time >= start ? 1 : 0 }
            return min(1, max(0, (time - start) / (end - start)))
        }
    }

    // Accept extra LRC lines only if the entire TTML transcript aligns in order.
    static func paired(ttml: [Self], lrc: [Self]) -> [Self] {
        guard !ttml.isEmpty else { return lrc }
        guard lrc.count > ttml.count else { return ttml }
        var result = lrc
        var next = 0
        for index in lrc.indices where next < ttml.count {
            let cue = ttml[next]
            let delta = lrc[index].time - cue.time
            if delta < -0.02 { continue }
            guard abs(delta) <= 0.02,
                  cue.text.split(whereSeparator: { $0.isWhitespace }) ==
                  lrc[index].text.split(whereSeparator: { $0.isWhitespace }) else { return ttml }
            result[index] = cue
            next += 1
        }
        guard next == ttml.count else { return ttml }
        return result.sorted { $0.time < $1.time }
    }

    static func parse(_ data: Data) -> [Self] {
        guard data.count <= 1_048_576,
              let source = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { return [] }
        var offset = 0.0
        var rows: [Self] = []
        for raw in source.replacing("\u{feff}", with: "").split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)[...]
            var stamps: [Double] = []
            while line.first == "[", let end = line.firstIndex(of: "]") {
                let tag = line[line.index(after: line.startIndex)..<end]
                line = line[line.index(after: end)...]
                let parts = tag.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else { continue }
                if parts[0].lowercased() == "offset", let value = Int(parts[1]) {
                    offset = Double(value) / 1000
                } else if let minute = Int(parts[0]), (0...9999).contains(minute),
                          let second = Double(parts[1]), (0..<60).contains(second) {
                    stamps.append(Double(minute * 60) + second)
                }
                if stamps.count > 64 { return [] }
            }
            let content = line.trimmingCharacters(in: .whitespaces)
            guard !content.isEmpty, content.utf8.count < 4096 else { continue }
            for stamp in stamps { rows.append(Self(time: stamp, text: content)) }
            if rows.count > 10000 { return [] }
        }
        return rows.sorted { $0.time < $1.time }.map { Self(time: max(0, $0.time - offset), text: $0.text) }
    }
}

extension PrototypeModel {
    func requestLyrics() {
        guard let song = playback.current else { return }
        perform(.importLyrics(song.id))
    }

    func importLyrics(_ url: URL, id: String) async {
        do {
            let loaded = try await library.attachLyrics(url, id: id)
            if playback.current?.id == id {
                lines = loaded
                lyricIndex = 0
                browsingLyrics = false
                if panel != .lyrics { present(.lyrics) }
            } else { present(nil) }
        } catch { notice = "Выбери LRC или TTML с метками времени размером до 1 МБ." }
    }
}
#endif
