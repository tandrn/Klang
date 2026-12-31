#if os(iOS)
import XCTest
@testable import ClickWheelUI

@MainActor
final class LibraryConvenienceTests: XCTestCase {
    private func fixture(at root: URL, hashedIDs: Bool = false) async throws -> PrototypeModel {
        for (index, label) in ["a", "b", "c", "d"].enumerated() {
            let id = hashedIDs ? String(repeating: label, count: 64) : label
            let track = Track(id: id, filename: "audio.wav", title: id, artist: index < 3 ? "The Band" : "Guest",
                              album: index < 3 ? "First" : "Other", duration: 60,
                              added: Date(timeIntervalSince1970: Double(index)), metadataVersion: 2)
            let folder = root.appending(path: id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(track).write(to: folder.appending(path: "track.json"))
            try Data().write(to: track.file(in: root))
        }
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: MusicLibrary(root: root))
        await model.load()
        return model
    }

    func testLegacySettingsDecodeAndNewPreferencesRoundTrip() throws {
        let data = Data(#"{"favorites":[],"lists":[],"shuffle":false,"loop":"Выкл."}"#.utf8)
        var settings = try JSONDecoder().decode(LibrarySettings.self, from: data)
        XCTAssertNil(settings.pins)
        XCTAssertNil(settings.lyricsOffsets)
        let list = LibrarySettings.Playlist(name: "Queue")
        settings.lists = [list]
        settings.pins = [.artist("the band"), .playlist(list.id)]
        settings.lyricsOffsets = ["a": -1.2]
        let restored = try JSONDecoder().decode(LibrarySettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(restored.pins, settings.pins)
        XCTAssertEqual(restored.lyricsOffsets, settings.lyricsOffsets)
    }

    func testQueueSnapshotPreservesVisibleOrderAndPlayback() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await fixture(at: root)
        let current = try XCTUnwrap(model.lookup["b"])
        model.playback.start(current, root: root, restoring: 12.25)
        model.settings.shuffle = true
        model.queue.source = .album(AlbumID(current), nil)
        model.queue.rebuild(Array(model.allTracks.prefix(3)), current: "b", shuffle: false)
        model.queue.playNext("d", after: "b")
        model.moveQueued(from: 1, to: 0)
        let order = model.queue.order
        let expected = ["b", "c", "d"]
        XCTAssertEqual(model.queuePlaylistSongs, expected)
        model.present(.queue)
        model.beginQueuePlaylist()
        model.playback.start(try XCTUnwrap(model.lookup["c"]), root: root, restoring: 7)
        model.draft = "  По дороге  "
        model.submit()
        XCTAssertEqual(model.panel, .queue)
        XCTAssertEqual(model.settings.lists.last?.name, "По дороге")
        XCTAssertEqual(model.settings.lists.last?.songs, expected)
        XCTAssertEqual(model.queue.order, order)
        XCTAssertEqual(model.playback.current?.id, "c")
        XCTAssertEqual(model.playback.elapsed, 7)
        XCTAssertFalse(model.playback.playing)
        XCTAssertTrue(model.settings.shuffle)
        XCTAssertEqual(try LibrarySettings.read(from: root).lists.last?.songs, expected)
    }

    func testQueueSnapshotRepeatSingleEmptyCancelAndMissingTracks() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await fixture(at: root)
        model.queue.order = []
        XCTAssertTrue(model.queuePlaylistSongs.isEmpty)
        model.beginQueuePlaylist()
        XCTAssertNil(model.panel)
        model.playback.start(try XCTUnwrap(model.lookup["c"]), root: root, restoring: 2)
        model.queue.order = ["a", "b", "c", "d"]
        model.settings.loop = .all
        XCTAssertEqual(model.queuePlaylistSongs, ["c", "d", "a", "b"])
        model.settings.loop = .one
        XCTAssertEqual(model.queuePlaylistSongs, ["c", "d"])
        model.queue.order = ["c"]
        XCTAssertEqual(model.queuePlaylistSongs, ["c"])
        model.present(.queue)
        model.beginQueuePlaylist()
        model.back()
        XCTAssertEqual(model.panel, .queue)
        XCTAssertTrue(model.settings.lists.isEmpty)
        XCTAssertNil(model.saveQueuePlaylist(name: "  ", songs: ["c"]))
        XCTAssertNil(model.saveQueuePlaylist(name: "Gone", songs: ["missing"]))
        let id = try XCTUnwrap(model.saveQueuePlaylist(name: "Valid", songs: ["missing", "c", "c", "a"]))
        XCTAssertEqual(model.settings.lists.first { $0.id == id }?.songs, ["c", "a"])
    }

    func testPinsShareOrderAcrossStylesAndSurviveRenameAndReload() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await fixture(at: root)
        let listID = try XCTUnwrap(model.saveQueuePlaylist(name: "List", songs: ["a"]))
        let album = LibraryPin.album(AlbumID(try XCTUnwrap(model.lookup["a"])))
        let artist = try XCTUnwrap(LibraryPin(.artist(" THE   BAND ")))
        let playlist = LibraryPin.playlist(listID)
        model.togglePin(album)
        model.togglePin(artist)
        model.togglePin(playlist)
        model.togglePin(artist)
        model.togglePin(artist)
        XCTAssertEqual(model.pinnedCollections, [album, playlist, artist])
        XCTAssertEqual(model.pinTitle(artist), "The Band")
        XCTAssertEqual(model.pinRoute(artist), .artist("The Band"))
        model.present(.edit(.rename(listID)))
        model.draft = "Renamed"
        model.submit()
        XCTAssertEqual(model.pinTitle(playlist), "Renamed")
        model.perform(.setModern(true))
        model.perform(.setModern(false))
        let restored = PrototypeModel(haptics: SilentWheelHaptics(), library: MusicLibrary(root: root))
        await restored.load()
        XCTAssertEqual(restored.pinnedCollections, [album, playlist, artist])
        restored.perform(.removeList(listID))
        XCTAssertEqual(restored.pinnedCollections, [album, artist])
        XCTAssertFalse(restored.settings.pins?.contains(playlist) == true)
        XCTAssertEqual(restored.allTracks.count, 4)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: "a/audio.wav").path))
    }

    func testUnavailablePinsHiddenAndEmptyPlaylistStillAvailable() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await fixture(at: root, hashedIDs: true)
        let empty = LibrarySettings.Playlist(name: "Empty")
        model.settings.lists.append(empty)
        let album = LibraryPin.album(AlbumID(try XCTUnwrap(model.lookup[String(repeating: "d", count: 64)])))
        model.togglePin(album)
        model.togglePin(.artist("guest"))
        model.togglePin(.playlist(empty.id))
        await model.delete(String(repeating: "d", count: 64))
        XCTAssertEqual(model.pinnedCollections, [.playlist(empty.id)])
        XCTAssertEqual(model.pinTitle(.playlist(empty.id)), "Empty")
        XCTAssertEqual(model.allTracks.count, 3)
        // Temporary absence hides a pin without discarding its saved identity.
        XCTAssertTrue(model.settings.pins?.contains(album) == true)
    }

    func testLyricsOffsetStorageResetRemovalAndFailedWrites() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await fixture(at: root, hashedIDs: true)
        XCTAssertTrue(model.setLyricsOffset(1.26, for: String(repeating: "a", count: 64)))
        XCTAssertEqual(model.lyricsOffset(for: String(repeating: "a", count: 64)), 1.3)
        XCTAssertEqual(model.lyricsOffset(for: String(repeating: "b", count: 64)), 0)
        let restored = PrototypeModel(haptics: SilentWheelHaptics(), library: MusicLibrary(root: root))
        await restored.load()
        XCTAssertEqual(restored.lyricsOffset(for: String(repeating: "a", count: 64)), 1.3)
        XCTAssertTrue(restored.setLyricsOffset(0, for: String(repeating: "a", count: 64)))
        XCTAssertNil(restored.settings.lyricsOffsets)
        XCTAssertFalse(restored.setLyricsOffset(1, for: "missing"))
        XCTAssertTrue(restored.setLyricsOffset(-2, for: String(repeating: "b", count: 64)))
        await restored.delete(String(repeating: "b", count: 64))
        XCTAssertNil(restored.settings.lyricsOffsets?[String(repeating: "b", count: 64)])
        // A directory at the settings file path forces an atomic-write failure.
        try FileManager.default.removeItem(at: root.appending(path: ".settings.json"))
        try FileManager.default.createDirectory(at: root.appending(path: ".settings.json"), withIntermediateDirectories: false)
        XCTAssertFalse(restored.setLyricsOffset(5, for: String(repeating: "a", count: 64)))
        XCTAssertEqual(restored.lyricsOffset(for: String(repeating: "a", count: 64)), 0)
        restored.togglePin(.artist("the band"))
        XCTAssertNil(restored.settings.pins)
        XCTAssertNil(restored.saveQueuePlaylist(name: "Unwritten", songs: [String(repeating: "a", count: 64)]))
        XCTAssertTrue(restored.settings.lists.isEmpty)
        XCTAssertNotNil(restored.notice)
    }

    func testLyricsTimingOffsetsBoundariesAndUntimedText() {
        let lines = [TimedLine(time: 0, text: "First"), TimedLine(time: 10, text: "Second")]
        XCTAssertNil(LyricsTiming.activeLine(in: lines, elapsed: 0, offset: 1))
        XCTAssertEqual(LyricsTiming.activeLine(in: lines, elapsed: 10.9, offset: 1), 0)
        XCTAssertEqual(LyricsTiming.activeLine(in: lines, elapsed: 11, offset: 1), 1)
        XCTAssertEqual(LyricsTiming.activeLine(in: lines, elapsed: 9, offset: -1), 1)
        XCTAssertEqual(LyricsTiming.seekTime(for: lines[1], offset: 1), 11)
        XCTAssertEqual(LyricsTiming.seekTime(for: lines[0], offset: -2), 0)
        let word = TimedLine.Word(text: "Word", start: 10, end: 12)
        XCTAssertEqual(word.progress(at: LyricsTiming.lyricsTime(elapsed: 12, offset: 2)), 0)
        XCTAssertEqual(word.progress(at: LyricsTiming.lyricsTime(elapsed: 13, offset: 2)), 0.5)
        XCTAssertEqual(word.progress(at: LyricsTiming.lyricsTime(elapsed: 10, offset: -2)), 1)
        XCTAssertEqual(LyricsTiming.normalizedOffset(.infinity), 0)
        XCTAssertEqual(LyricsTiming.normalizedOffset(.nan), 0)
        XCTAssertEqual(LyricsTiming.normalizedOffset(100), 30)
        XCTAssertEqual(LyricsTiming.normalizedOffset(-100), -30)
        XCTAssertNil(LyricsTiming.activeLine(in: [], elapsed: 2, offset: 0))
        XCTAssertNil(LyricsTiming.activeLine(in: [TimedLine(time: -1, text: "Plain")], elapsed: 2, offset: 0))
    }

    func testClassicWheelCollectionActionsAndQueueSnapshot() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await fixture(at: root)
        model.present(.artists)
        model.cursor = try XCTUnwrap(model.catalog.artists.firstIndex(of: "The Band"))
        model.apply(.options)
        XCTAssertEqual(model.panel, .collection(.artist("the band")))
        model.apply(.select)
        XCTAssertTrue(model.isPinned(.artist("the band")))
        model.apply(.menu)
        XCTAssertEqual(model.panel, .artists)
        model.present(.pins)
        model.apply(.select)
        XCTAssertEqual(model.filter, .artist("The Band"))
        XCTAssertEqual(model.tracks.count, 3)
    }
}
#endif
