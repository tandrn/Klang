#if os(iOS)
import XCTest
@testable import ClickWheelUI

@MainActor
final class ResumeTests: XCTestCase {
    func testMultipleTimestampsAndOffset() {
        let data = Data("[ar:Test]\r\n[offset:+200]\r\n[00:10.20][00:01.200]Один\n[00:62]Invalid\n[00:02.5]Два".utf8)
        let lines = TimedLine.parse(data)
        XCTAssertEqual(lines.map(\.time), [1, 2.3, 10])
        XCTAssertEqual(lines.map(\.text), ["Один", "Два", "Один"])
        XCTAssertTrue(TimedLine.parse(Data("Без времени".utf8)).isEmpty)
    }

    func testRestoredQueueWithMissingFiles() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MusicLibrary(root: root)
        let tracks = ["a","b","c","d"].map {
            Track(id: $0, filename: "audio.wav", title: $0, artist: "Name", album: "Album",
                  duration: 60, added: .now, metadataVersion: 2)
        }
        for track in tracks {
            let folder = root.appending(path: track.id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(track).write(to: folder.appending(path: "track.json"))
            try Data().write(to: track.file(in: root))
        }
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await model.load()
        model.queue.source = .album(AlbumID(tracks[0]), nil)
        model.queue.order = ["b","a","d","c"]
        model.playback.start(tracks[0], root: root, restoring: 12.25)
        model.checkpoint()
        try FileManager.default.removeItem(at: root.appending(path: "b"))
        let restored = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await restored.load()
        XCTAssertEqual(restored.playback.current?.id, "a")
        XCTAssertFalse(restored.playback.playing)
        XCTAssertEqual(restored.playback.elapsed, 12.25)
        XCTAssertEqual(restored.queue.order, ["a","d","c"])
        XCTAssertEqual(restored.queue.source, model.queue.source)
        XCTAssertTrue(restored.inPlayer)
    }
}
#endif
