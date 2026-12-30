#if os(iOS)
import XCTest
import SwiftUI
import ClickWheelCore
@testable import ClickWheelUI

@MainActor
final class LibraryTests: XCTestCase {
    // Two deflated silent WAVs, uncompressed Folder.JPG, hidden/traversal entries, a matching LRC and a text file.
    nonisolated static let archiveString = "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"

    func testScanOldFLACAndKeepExternalLyrics() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let folder = root.appending(path: "a")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let song = Track(id: "a", filename: "audio.flac", title: "Test", artist: "A", album: "B", duration: 60, added: .now)
        try JSONEncoder().encode(song).write(to: folder.appending(path: "track.json"))
        let field = Data(("lyrics=" + String(repeating: "[00:02.30]Test\n", count: 700)).utf8)
        var block = Data([0,0,0,0,1,0,0,0,UInt8(field.count % 256),UInt8(field.count / 256),0,0])
        block.append(field)
        var flac = Data("fLaC".utf8)
        flac.append(contentsOf: [132,0,UInt8(block.count / 256),UInt8(block.count % 256)])
        flac.append(block)
        try flac.write(to: song.file(in: root))
        let library = MusicLibrary(root: root)
        let original = await library.lyrics("a")
        XCTAssertEqual(original.count, 700)
        _ = await library.scanLyrics([song])
        let scanned = await library.lyrics("a")
        XCTAssertEqual(scanned, original)
        try Data("[00:05]External".utf8).write(to: folder.appending(path: "lyrics.lrc"))
        let external = await library.lyrics("a")
        XCTAssertEqual(external.first?.text, "External")
    }

    func testEmbeddedAndGain() throws {
        let tags = ["LYRICS": ["First\nSecond"], "SYNCEDLYRICS": ["[00:02.30]Test"]]
        XCTAssertEqual(FLACComments.transcript(tags), [TimedLine(time: 2.3, text: "Test")])
        XCTAssertEqual(FLACComments.transcript(["UNSYNCEDLYRICS": ["First\nSecond"]]).map(\.time), [-1, -1])
        let gain = ["REPLAYGAIN_TRACK_GAIN": ["-6.02 dB"], "REPLAYGAIN_ALBUM_GAIN": ["-12.04 dB"]]
        XCTAssertEqual(GainMode.track.volume(gain), 0.5, accuracy: 0.001)
        XCTAssertEqual(GainMode.album.volume(gain), 0.25, accuracy: 0.001)
        XCTAssertEqual(GainMode.off.volume(gain), 1)
        XCTAssertEqual(GainMode.track.volume(["REPLAYGAIN_TRACK_GAIN": ["nan"]]), 1)
    }

    func testListeningRulesAndStorage() throws {
        let a = Track(id: "a", filename: "a", title: "A", artist: "B", album: "Y", duration: 60, added: .distantPast)
        let b = Track(id: "b", filename: "b", title: "B", artist: "B", album: "Y", duration: 60, added: .now)
        let songs = [a, b]
        var stats = Listening()
        stats.record(a.id, at: .distantPast)
        stats.record(b.id)
        stats.record(b.id)
        XCTAssertEqual(stats.songs(nil, in: songs), [b, a])
        XCTAssertEqual(stats.songs(.recent, in: songs), [b])
        XCTAssertEqual(stats.songs(.forgotten, in: songs), [a])
        XCTAssertEqual(stats.songs(.favorites, in: songs), [b])
        var settings = LibrarySettings()
        settings.listening = stats
        let restored = try JSONDecoder().decode(LibrarySettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(restored.listening?.entries[b.id]?.count, 2)
        settings.remove(b.id)
        XCTAssertNil(settings.listening?.entries[b.id])
        XCTAssertEqual(CollectionFilter.snapshot(["b", "missing", "a"]).songs(in: songs, settings: settings), [b, a])
    }

    func testSleepTimerModes() async throws {
        let timer = SleepTimer()
        let playback = Playback()
        var pauses = 0
        playback.onCheckpoint = { pauses += 1 }
        timer.set(.until(.now), playback: playback)
        timer.set(.end, playback: playback)
        XCTAssertTrue(timer.consumeEnd(playback: playback))
        XCTAssertFalse(timer.consumeEnd(playback: playback))
        timer.set(.until(.now.addingTimeInterval(0.02)), playback: playback)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(pauses, 1)
        XCTAssertEqual(timer.mode, .off)
    }

    func testModernLibrarySort() throws {
        let a = Track(id: "a", filename: "a", title: "Track 10", artist: "B", album: "Y",
                      duration: 60, added: .distantPast, trackNumber: 2)
        let b = Track(id: "b", filename: "b", title: "Track 2", artist: "B", album: "Y",
                      duration: 120, added: .now, trackNumber: 1)
        let c = Track(id: "c", filename: "c", title: "Track 3", artist: "A", album: "Z",
                      duration: 30, added: .distantFuture)
        let songs = [a, b, c]
        var settings = LibrarySettings()
        settings.modern = true
        for (sort, expected) in [(LibrarySort.title, "bca"), (.artist, "cba"), (.album, "bac"),
                                 (.duration, "cab"), (.added, "abc")] {
            settings.librarySort = sort
            XCTAssertEqual(CollectionFilter.all.songs(in: songs, settings: settings).map(\.id).joined(), expected)
        }
        settings.descending = true
        settings.librarySort = .album
        let restored = try JSONDecoder().decode(LibrarySettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(CollectionFilter.all.songs(in: songs, settings: restored), [c, b, a])
        settings.librarySort = .random
        settings.randomOrder = ["c", "a", "missing", "a"]
        let randomized = try JSONDecoder().decode(LibrarySettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(CollectionFilter.all.songs(in: songs, settings: randomized), [c, a, b])
        XCTAssertEqual(CollectionFilter.all.songs(in: [b, c], settings: randomized), [c, b])
        settings.librarySort = .original
        XCTAssertEqual(CollectionFilter.all.songs(in: songs, settings: settings), songs)
        settings.modern = false
        XCTAssertEqual(CollectionFilter.all.songs(in: songs, settings: settings), songs)
    }

    func testPlaylistEditingAndCoverPersistence() async throws {
        let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let library = MusicLibrary(root: temp.appending(path: "Music"))
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await model.load()
        let url = temp.appending(path: "Test.zip")
        try XCTUnwrap(Data(base64Encoded: Self.archiveString)).write(to: url)
        await model.add([url])
        let list = try XCTUnwrap(model.settings.lists.first)
        let first = try XCTUnwrap(model.allTracks.first)
        let second = try XCTUnwrap(model.allTracks.last)
        model.changePlaylist(list.id) { $0.move(fromOffsets: IndexSet(integer: 1), toOffset: 0) }
        let cover = try XCTUnwrap(first.artwork(in: temp.appending(path: "Music"))?.jpegData(compressionQuality: 1))
        await model.setPlaylistCover(cover, id: list.id)
        let restored = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await restored.load()
        let updated = try XCTUnwrap(restored.settings.lists.first)
        XCTAssertEqual(updated.songs, [second.id, first.id])
        let key = try XCTUnwrap(updated.coverKey)
        for small in [true, false] {
            let bytes = await library.playlistImage(key, small: small)
            XCTAssertNotNil(bytes)
        }
        restored.changePlaylist(list.id) { $0.removeAll { $0 == first.id } }
        let saved = try LibrarySettings.read(from: temp.appending(path: "Music"))
        XCTAssertEqual(saved.lists.first?.songs, [second.id])
        let libraryTracks = try await library.read()
        XCTAssertEqual(libraryTracks.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.file(in: temp.appending(path: "Music")).path))
        restored.changePlaylist(list.id) { $0.append(contentsOf: [first.id, second.id]) }
        XCTAssertEqual(restored.settings.lists.first?.songs, [second.id, first.id])
        await restored.setPlaylistCover(nil, id: list.id)
        let removed = await library.playlistImage(key, small: false)
        XCTAssertNil(removed)
        XCTAssertNil(try LibrarySettings.read(from: temp.appending(path: "Music")).lists.first?.coverKey)
    }

    func testAutomaticFolderTracksChangesAndRespectsDeletion() async throws {
        let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let folder = temp.appending(path: "Imports", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Album.zip")
        try XCTUnwrap(Data(base64Encoded: Self.archiveString)).write(to: file)
        let library = MusicLibrary(root: temp.appending(path: "Music"))
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await model.load()
        await model.folder.connect(folder, model: model)
        XCTAssertEqual(model.allTracks.count, 2, model.folder.status)
        let track = try XCTUnwrap(model.allTracks.first)
        await model.delete(track.id)
        let restored = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await restored.load()
        await restored.folder.scan(restored)
        XCTAssertEqual(restored.allTracks.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        try FileManager.default.copyItem(at: file, to: folder.appending(path: "Second.zip"))
        await restored.folder.scan(restored)
        XCTAssertEqual(restored.allTracks.count, 2)
    }

    func testArtistMatchRejectsUnrelatedResults() throws {
        let data = Data(#"""
        {"query":{"pages":[
          {"title":"Echo","pageimage":"Myth.jpg","terms":{"description":["mythological figure"]},"thumbnail":{"source":"https://upload.wikimedia.org/myth.jpg"}},
          {"title":"Echo (band)","pageimage":"Show.jpg","terms":{"description":["English rock band"]},"thumbnail":{"source":"https://thumb.wikimedia.org/show.jpg"}}
        ]}}
        """#.utf8)
        let photo = try XCTUnwrap(PortraitService.match(data, artist: "ECHO"))
        XCTAssertEqual(photo.0.lastPathComponent, "show.jpg")
        XCTAssertEqual(photo.1.host, "commons.wikimedia.org")
        XCTAssertNil(try PortraitService.match(data, artist: "Other"))
    }

    func testDownloadedAlbum() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: MusicLibrary(root: root))
        await model.load()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LocalAlbumResponse.self]
        model.download.input = "https://example.invalid/album"
        model.download.start(model, configuration: config)
        for _ in 0..<120 where model.download.active { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(model.download.active)
        XCTAssertEqual(model.download.message, "Добавлено треков: 2")
        XCTAssertEqual(model.allTracks.count, 2)
        let track = try XCTUnwrap(model.allTracks.first)
        XCTAssertNotNil(track.artwork(in: root))
        let lines = await model.library.lyrics(track.id)
        XCTAssertEqual(lines.count, 2)
        let image = try XCTUnwrap(track.artwork(in: root)?.jpegData(compressionQuality: 1))
        try await model.library.storePortrait(image, artist: "Name")
        let persisted = await MusicLibrary(root: root).portrait("NAME")
        XCTAssertNotNil(persisted)
        let restored = try await model.library.read()
        XCTAssertEqual(restored.count, 2)
    }

    func testLinkValidation() throws {
        XCTAssertNil(LinkDownload.link("file:///private/abc.zip"))
        XCTAssertNil(LinkDownload.link("http://example.org/song.wav"))
        let link = try XCTUnwrap(LinkDownload.link(" https://example.org/song.wav "))
        let response = try XCTUnwrap(HTTPURLResponse(url: link, statusCode: 200, httpVersion: nil, headerFields: nil))
        XCTAssertNil(LinkDownload.filename(response, header: Data("<html>".utf8)))
        XCTAssertEqual(LinkDownload.filename(response, header: Data("RIFF".utf8)), "song.wav")
    }

    func testArtistCreditsAndDiscOrdering() {
        let songs = [2, 1, 3].map { index in
            Track(id: String(index), filename: "demo", title: "Test", artist: "Primary",
                  album: "Record", duration: 30, added: Date(), albumArtist: "Group",
                  trackNumber: 1, discNumber: index, artists: index == 3 ? ["Primary"] : ["Primary", "Guest"])
        }
        let settings = LibrarySettings()
        XCTAssertEqual(CollectionFilter.artist("guest").songs(in: songs, settings: settings).map(\.id), ["1", "2"])
        XCTAssertEqual(CollectionFilter.artist("Group").songs(in: songs, settings: settings).count, 3)
        XCTAssertEqual(CollectionFilter.album(AlbumID(songs[0]), nil).songs(in: songs, settings: settings).map(\.id), ["1", "2", "3"])
    }

    func testSearchRankingAndMetadata() {
        func song(_ title: String, _ artist: String = "Other") -> Track {
            Track(id: title, filename: "demo", title: title, artist: artist, album: "День — ночь",
                  duration: 10, added: Date(), artists: ["Guest Artist"])
        }
        let tracks = [song("Night", "Cafe"), song("My Café"), song("Café Noir"), song("Café")]
        XCTAssertEqual(LibrarySearch("cafe").songs(tracks).map(\.title), ["Café", "Café Noir", "My Café", "Night"])
        XCTAssertEqual(LibrarySearch("guest НОЧЬ noir").songs(tracks).map(\.title), ["Café Noir"])
        XCTAssertEqual(LibrarySearch("день-ночь").songs(tracks), tracks)
        XCTAssertEqual(LibrarySearch(" ").songs(tracks), tracks)
    }

    func testZIPArtworkSettingsFiltersAndDeletion() async throws {
        let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let root = temp.appending(path: "Music")
        let library = MusicLibrary(root: root)
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await model.load()
        let url = temp.appending(path: "My Album.zip")
        try XCTUnwrap(Data(base64Encoded: Self.archiveString)).write(to: url)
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

private final class LocalAlbumResponse: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, let bytes = Data(base64Encoded: LibraryTests.archiveString),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                  headerFields: ["Content-Type":"application/zip", "Content-Length":String(bytes.count)]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
}
#endif
