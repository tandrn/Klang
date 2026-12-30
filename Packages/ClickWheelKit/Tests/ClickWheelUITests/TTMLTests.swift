#if os(iOS)
import XCTest
@testable import ClickWheelUI

@MainActor
final class TTMLTests: XCTestCase {
    // Two single-channel silent FLAC fixtures with repeated ARTIST tags and matching TTML/LRC.
    private let archive = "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"

    func testMultiDiscLyrics() async throws {
        let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let library = MusicLibrary(root: temp.appending(path: "Music"))
        let zip = temp.appending(path: "Demo.zip")
        try XCTUnwrap(Data(base64Encoded: archive)).write(to: zip)
        let result = try await library.importArchive(zip)
        XCTAssertTrue(result.errors.isEmpty, result.errors.description)
        XCTAssertEqual(result.tracks.map(\.discNumber), [1, 2])
        let first = try XCTUnwrap(result.tracks.first)
        let second = try XCTUnwrap(result.tracks.last)
        XCTAssertNotNil(first.artwork(in: temp.appending(path: "Music")))
        XCTAssertEqual(first.title, "Test")
        XCTAssertEqual(first.artists, ["One", "Two"])
        XCTAssertEqual(AlbumIndex(result.tracks).albums(for: "Two").count, 1)
        let lines = await library.lyrics(first.id)
        XCTAssertEqual(lines.map(\.text), ["Intro", "First line", "Middle", "Next"])
        XCTAssertEqual(lines.map(\.time), [0.01, 0.05, 0.20, 0.35])
        let cached = temp.appending(path: "Music").appending(path: first.id).appending(path: "lyrics.json")
        try JSONEncoder().encode([lines[1], lines[3]]).write(to: cached)
        _ = try await library.importArchive(zip)
        let updated = await library.lyrics(first.id)
        XCTAssertEqual(updated, lines)
        let fallback = await library.lyrics(second.id)
        XCTAssertEqual(fallback.first?.text, "Backup")
    }

    func testPairPreservesWordsAndRejectsMismatchedVersions() {
        let xml = #"<tt><p begin=" 2.005 "><span begin="2.005">A</span> <span begin="3s">B</span></p></tt>"#
        let cues = TTMLReader.parse(Data(xml.utf8))
        let lrc = TimedLine.parse(Data("[00:01]Intro\n[00:02]A B\n[00:04]End".utf8))
        let paired = TimedLine.paired(ttml: cues, lrc: lrc)
        XCTAssertEqual(paired.map(\.time), [1, 2.005, 4])
        XCTAssertEqual(paired.first(where: { $0.text == "A B" })?.words?.count, 2)
        var wrong = lrc
        wrong[1] = TimedLine(time: 2, text: "Other")
        XCTAssertEqual(TimedLine.paired(ttml: cues, lrc: wrong), cues)
        wrong[1] = TimedLine(time: 2.5, text: "A B")
        XCTAssertEqual(TimedLine.paired(ttml: cues, lrc: wrong), cues)
    }

    func testWordTimingAndFallback() throws {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
        <p begin="0s" end="3s"><span begin="0s" end="1s">Раз</span>, <span begin="1.5s">два</span>!</p>
        <p begin="4s">Обычная строка</p>
        <p begin="6s"><span begin="6s">Одна общая метка</span></p>
        <p begin="7s"><span begin="7s">Один</span> <span begin="8s" dur="500ms">два</span></p>
        <p begin="9s"><span begin="9s">Нет</span> разметки <span begin="10s">здесь</span></p>
        </div></body></tt>
        """
        let lines = TTMLReader.parse(Data(xml.utf8))
        XCTAssertEqual(lines.count, 5)
        guard lines.count == 5 else { return }
        let words = try XCTUnwrap(lines[0].words)
        XCTAssertEqual(words.map(\.text).joined(), "Раз, два!")
        XCTAssertEqual(words.map(\.start), [0, 1.5])
        XCTAssertEqual(words.map(\.end), [1, 3])
        XCTAssertEqual(words[0].progress(at: 0.5), 0.5)
        XCTAssertEqual(words[1].progress(at: 1), 0)
        XCTAssertEqual(words[1].progress(at: 4), 1)
        XCTAssertNil(lines[1].words)
        XCTAssertNil(lines[2].words)
        XCTAssertEqual(lines[3].words?.map(\.end), [8, 8.5])
        XCTAssertNil(lines[4].words)
        XCTAssertEqual(try JSONDecoder().decode([TimedLine].self, from: JSONEncoder().encode(lines)), lines)
    }

    func testUpgradeKeepsOtherLyrics() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let folder = root.appending(path: "song")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MusicLibrary(root: root)
        let file = root.appending(path: "line.ttml")
        let json = folder.appending(path: "lyrics.json")
        let xml = #"<tt><p begin="0s"><span begin="0s">Один</span> <span begin="1s">два</span></p></tt>"#
        try Data(xml.utf8).write(to: file)
        try Data(#"[{"text":"Один два","time":0}]"#.utf8).write(to: json)
        try await library.attachLyrics(file, id: "song", upgrading: true)
        let updated = await library.lyrics("song")
        XCTAssertEqual(updated.first?.words?.count, 2)
        try Data(#"[{"text":"Другой текст","time":0}]"#.utf8).write(to: json)
        try await library.attachLyrics(file, id: "song", upgrading: true)
        let preserved = await library.lyrics("song")
        XCTAssertEqual(preserved.first?.text, "Другой текст")
    }

    func testBareSecondsAndTruncatedCacheRecovery() async throws {
        let xml = """
        <tt><body><div begin="22.000">
        <p begin="22.000"><span begin="22.000" end="23.916">A</span> <span begin="24.385" end="26.082">B</span></p>
        <p begin="59.488"><span begin="59.488" end="1:00.501">C</span> <span begin="1:00.501" end="1:04.900">D</span></p>
        <p begin="1:06.571">E</p></div></body></tt>
        """
        let data = Data(xml.utf8)
        let old = TTMLReader.parse(data, bareSeconds: false)
        XCTAssertEqual(old.first?.time, 60.501)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let folder = root.appending(path: "track")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "input.ttml")
        try data.write(to: source)
        let legacy = old.map { TimedLine(time: $0.time, text: $0.text) }
        try JSONEncoder().encode(legacy).write(to: folder.appending(path: "lyrics.json"))
        let library = MusicLibrary(root: root)
        try await library.attachLyrics(source, id: "track", upgrading: true)
        let restored = await library.lyrics("track")
        XCTAssertEqual(restored.map(\.time), [22, 59.488, 66.571])
        XCTAssertEqual(restored.first?.words?.map(\.start), [22, 24.385])
        XCTAssertEqual(restored.dropFirst().first?.words?.map(\.end), [60.501, 64.9])
    }

    func testTimesAndInvalidXML() {
        let xml = #"<tt><body><p begin="1:02.30">Second</p><p begin="1.25s">First</p></body></tt>"#
        XCTAssertEqual(TTMLReader.parse(Data(xml.utf8)).map(\.time), [1.25, 62.3])
        XCTAssertTrue(TTMLReader.parse(Data("<!DOCTYPE tt><tt/>".utf8)).isEmpty)
    }
}
#endif
