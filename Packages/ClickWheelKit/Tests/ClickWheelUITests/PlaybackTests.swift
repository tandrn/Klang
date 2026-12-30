#if os(iOS)
import XCTest
import AVFoundation
@testable import ClickWheelUI

@MainActor
final class PlaybackTests: XCTestCase {
    private func signal(_ url: URL, seconds: Double) throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let count = AVAudioFrameCount(seconds * 44100)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])
        for i in 0..<Int(count) { channel[i] = 0.001 * sin(Float(i) * 0.05) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }

    func testM4AWithEmbeddedTagsAndArtwork() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let input = root.appending(path: "source.wav")
        let output = root.appending(path: "output.m4a")
        try signal(input, seconds: 1)
        let session = try XCTUnwrap(AVAssetExportSession(asset: AVURLAsset(url: input),
                                                        presetName: AVAssetExportPresetAppleM4A))
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = "Проверка" as NSString
        let image = AVMutableMetadataItem()
        image.identifier = .commonIdentifierArtwork
        image.dataType = kCMMetadataBaseDataType_JPEG as String
        let cover = try XCTUnwrap(DemoTrack(.init(id: 1)).image(thumbnail: true))
        image.value = try XCTUnwrap(cover.jpegData(compressionQuality: 0.9)) as NSData
        session.metadata = [title, image]
        try await session.export(to: output, as: .m4a)
        let library = MusicLibrary(root: root.appending(path: "Tracks"))
        let imported = try await library.add(output)
        let track = try XCTUnwrap(imported)
        XCTAssertEqual(track.title, "Проверка")
        XCTAssertNotNil(track.artwork(in: root.appending(path: "Tracks")))
        XCTAssertNotNil(track.artwork(in: root.appending(path: "Tracks"), small: true))

        // Simulate an existing 0.2 installation that missed the embedded cover.
        let folder = root.appending(path: "Tracks").appending(path: track.id)
        var legacy = track
        legacy.metadataVersion = nil
        try JSONEncoder().encode(legacy).write(to: folder.appending(path: "track.json"))
        for name in ["thumb.jpg", "cover.jpg"] {
            try FileManager.default.removeItem(at: folder.appending(path: name))
        }
        Track.clearArtwork()
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await model.load()
        XCTAssertNotNil(model.selected?.artwork(in: root.appending(path: "Tracks")))
        XCTAssertEqual(model.selected?.metadataVersion, 2)
    }

    func testImportDuplicateInvalidOfflineSeekAndQueue() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MusicLibrary(root: root.appending(path: "Music"))
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: library)
        await model.load()
        let files = ["One", "Two", "Broken"].map { root.appending(path: $0 + ".wav") }
        try signal(files[0], seconds: 1.5)
        try signal(files[1], seconds: 4)
        try Data([1, 2, 3]).write(to: files[2])
        await model.add(files + [files[0]])
        XCTAssertEqual(model.tracks.map(\.title), ["One", "Two"])
        XCTAssertTrue(model.notice?.contains("Broken") == true)
        XCTAssertTrue(model.notice?.contains("Уже") == true)
        for file in files { try FileManager.default.removeItem(at: file) }
        let restored = try await MusicLibrary(root: library.root).read()
        XCTAssertEqual(restored, model.tracks)
        model.apply(.select)
        defer { model.playback.pause() }
        XCTAssertTrue(model.playback.playing)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertGreaterThan(model.playback.elapsed, 0)
        model.apply(.playPause)
        XCTAssertFalse(model.playback.playing)
        model.playback.seek(1.25)
        XCTAssertEqual(model.playback.elapsed, 1.25, accuracy: 0.02)
        model.apply(.playPause)
        for _ in 0..<30 where model.playback.current?.title == "One" {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.playback.current?.title, "Two")
        model.apply(.previous)
        XCTAssertEqual(model.playback.current?.title, "One")
        model.apply(.next)
        XCTAssertEqual(model.playback.current?.title, "Two")
        for target in [0.2, 0.7, 1.0, 1.8] { model.playback.seek(target, continuous: true) }
        try await Task.sleep(for: .milliseconds(340))
        await model.playback.synchronize()
        XCTAssertGreaterThan(model.playback.elapsed, 1.8)
        XCTAssertLessThan(model.playback.elapsed, 2.5)
        model.apply(.menu)
        XCTAssertTrue(model.playback.playing)
        XCTAssertFalse(model.inPlayer)
    }
}
#endif
