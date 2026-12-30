#if os(iOS)
import Foundation

/// Extract line cues from timed paragraphs or their first timed word.
final class TTMLReader: NSObject, XMLParserDelegate {
    private var bareSeconds = true
    private var rows: [TimedLine] = []
    private var inParagraph = false
    private var begin: Double?
    private struct Cue: Equatable {
        let start: Double
        let end: Double?
    }
    private var spans: [(depth: Int, cue: Cue)] = []
    private var pieces: [(text: String, cue: Cue?)] = []
    private var paragraphEnd: Double?
    private var pendingSpace = false
    private var depth = 0

    static func parse(_ data: Data, bareSeconds: Bool = true) -> [TimedLine] {
        guard data.count <= 1_048_576,
              let source = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16),
              !source.contains("<!DOCTYPE"), !source.contains("<!ENTITY") else { return [] }
        let reader = TTMLReader()
        reader.bareSeconds = bareSeconds
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil else { return [] }
        return reader.rows.sorted { $0.time < $1.time }
    }

    private func timestamp(_ raw: String?) -> Double? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let time: Double
        if raw.hasSuffix("ms"), let value = Double(raw.dropLast(2)) { time = value / 1000 }
        else if raw.hasSuffix("s"), let value = Double(raw.dropLast()) { time = value }
        else if bareSeconds, let value = Double(raw) { time = value }
        else {
            let fields = raw.split(separator: ":", omittingEmptySubsequences: false)
            guard (2...3).contains(fields.count),
                  let minutes = Double(fields[fields.count - 2]), minutes >= 0,
                  let seconds = Double(fields[fields.count - 1]), (0..<60).contains(seconds) else { return nil }
            let hours = fields.count == 3 ? Double(fields[0]) : 0
            guard let hours, hours >= 0 else { return nil }
            time = hours * 3600 + minutes * 60 + seconds
        }
        return (0...604800).contains(time) ? time : nil
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        depth += 1
        guard depth <= 64 else { parser.abortParsing(); return }
        if name == "p" {
            inParagraph = true
            begin = timestamp(attributes["begin"])
            paragraphEnd = timestamp(attributes["end"])
            spans.removeAll(keepingCapacity: true)
            pieces.removeAll(keepingCapacity: true)
            pendingSpace = false
        } else if inParagraph {
            if name == "br" { pendingSpace = true }
            if name == "span", let start = timestamp(attributes["begin"]) {
                if begin == nil { begin = start }
                let end = timestamp(attributes["end"]) ?? timestamp(attributes["dur"]).map { start + $0 }
                spans.append((depth, Cue(start: start, end: end)))
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inParagraph else { return }
        let cue = spans.last?.cue
        for character in string {
            if character.isWhitespace { pendingSpace = !pieces.isEmpty; continue }
            if pieces.isEmpty || pieces.last?.cue != cue {
                guard pieces.count < 512 else { parser.abortParsing(); return }
                pieces.append(("", cue))
            }
            if pendingSpace { pieces[pieces.count - 1].text.append(" "); pendingSpace = false }
            pieces[pieces.count - 1].text.append(character)
        }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        self.parser(parser, foundCharacters: String(decoding: block, as: UTF8.self))
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if spans.last?.depth == depth { spans.removeLast() }
        depth -= 1
        guard name == "p" else { return }
        inParagraph = false
        let text = pieces.map(\.text).joined()
        guard let begin, !text.isEmpty, text.utf8.count < 4096 else { return }
        guard rows.count < 10000 else { parser.abortParsing(); return }
        rows.append(TimedLine(time: begin, text: text, words: wordTiming()))
    }

    private func wordTiming() -> [TimedLine.Word]? {
        var segments: [(text: String, cue: Cue)] = []
        var prefix = ""
        for part in pieces {
            if let cue = part.cue {
                if let previous = segments.last, cue.start < previous.cue.start { return nil }
                segments.append((prefix + part.text, cue))
                prefix = ""
            } else {
                // Untimed punctuation must not change line layout or invent a lyric timestamp.
                guard !part.text.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
                if segments.isEmpty { prefix += part.text }
                else { segments[segments.count - 1].text += part.text }
            }
        }
        guard let first = segments.first, let last = segments.last, last.cue.start > first.cue.start else { return nil }
        return segments.enumerated().map { index, part in
            let start = part.cue.start
            let next = index + 1 < segments.count ? segments[index + 1].cue.start : paragraphEnd
            let end = part.cue.end.flatMap { $0 > start ? $0 : nil } ?? next ?? start + 0.25
            return TimedLine.Word(text: part.text, start: start, end: max(start, end))
        }
    }
}
#endif
