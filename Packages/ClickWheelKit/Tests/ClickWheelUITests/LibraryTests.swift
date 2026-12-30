#if os(iOS)
import XCTest
import ClickWheelCore
@testable import ClickWheelUI

@MainActor
final class LibraryTests: XCTestCase {
    // Two deflated silent WAVs, uncompressed Folder.JPG, hidden/traversal entries, a matching LRC and a text file.
    private let fixture = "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"

    func testZIPArtworkSettingsFiltersAndDeletion() async throws {
        let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let root = temp.appending(path: "Music")
        let library = MusicLibrary(root: root)
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await model.load()
        let url = temp.appending(path: "My Album.zip")
        try XCTUnwrap(Data(base64Encoded: fixture)).write(to: url)
        let archive = try AlbumArchive(url: url)
        XCTAssertEqual(archive.entries.count, 4)
        await model.add([url, url])
        XCTAssertNil(model.notice)
        XCTAssertEqual(model.tracks.map(\.title), ["2", "10"])
        XCTAssertEqual(model.settings.lists.count, 1)
        XCTAssertEqual(model.settings.lists.first?.songs, model.tracks.map(\.id))
        let song = try XCTUnwrap(model.selected)
        let lyrics = await library.lyrics(song.id)
        XCTAssertEqual(lyrics.map(\.time), [0.01, 0.25])
        XCTAssertEqual(song.album, "Альбом")
        XCTAssertEqual(song.artwork(in: root)?.size.width, 8)
        XCTAssertNotNil(song.artwork(in: root, small: true))
        let jpeg = temp.appending(path: "art.jpg")
        try XCTUnwrap(DemoTrack(.init(id: 1)).image(thumbnail: true)?.jpegData(compressionQuality: 0.8)).write(to: jpeg)
        await model.refresh(song.id, image: jpeg)
        XCTAssertEqual(song.artwork(in: root)?.size.width, 144)
        model.perform(.favorite(song.id))
        model.present(.edit(.create(song.id)))
        model.draft = "Weekend"
        model.submit()
        model.perform(.shuffle)
        model.perform(.loop)
        let restored = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await restored.load()
        XCTAssertTrue(restored.settings.shuffle)
        XCTAssertEqual(restored.settings.loop, .all)
        XCTAssertEqual(restored.settings.lists.last?.name, "Weekend")
        restored.browse(.search("альбом 10"))
        XCTAssertEqual(restored.tracks.map(\.title), ["10"])
        restored.browse(.favorites)
        XCTAssertEqual(restored.tracks.map(\.id), [song.id])
        restored.apply(.select)
        await restored.delete(song.id)
        XCTAssertNil(restored.playback.current)
        XCTAssertTrue(restored.tracks.isEmpty)
        XCTAssertTrue(restored.settings.lists.allSatisfy { !$0.songs.contains(song.id) })
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let left = try await library.read()
        XCTAssertEqual(left.map(\.title), ["10"])
        XCTAssertTrue(try LibrarySettings.read(from: root).favorites.isEmpty)
    }

    func testMalformedArchiveAndModes() throws {
        let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        try Data([1, 2, 3]).write(to: temp)
        XCTAssertThrowsError(try AlbumArchive(url: temp))
        var queue = PlayQueue()
        queue.order = ["a","b","c"]
        var settings = LibrarySettings()
        XCTAssertNil(queue.target(current: "c", step: 1, automatic: true, settings: settings))
        settings.loop = .all
        XCTAssertEqual(queue.target(current: "c", step: 1, automatic: true, settings: settings), "a")
        settings.loop = .one
        XCTAssertEqual(queue.target(current: "b", step: 1, automatic: true, settings: settings), "b")
        XCTAssertEqual(queue.target(current: "b", step: 1, automatic: false, settings: settings), "c")
        settings.loop = .all
        settings.shuffle = true
        XCTAssertNotEqual(queue.target(current: "c", step: 1, automatic: true, settings: settings), "c")
        XCTAssertEqual(Set(queue.order), ["a","b","c"])
    }
}
#endif
