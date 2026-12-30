#if DEBUG && targetEnvironment(simulator) && os(iOS)
import AVFoundation
import ClickWheelCore
import UIKit

/// Isolated silent fixtures for XCUITest. Never writes to the user's library.
enum SimulatorLibrary {
    static let root = URL.temporaryDirectory.appending(path: "WheelUITestLibrary")

    static func prepare(empty: Bool) async throws {
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard !empty else { return }
        let library = MusicLibrary(root: root)
        for id in 1...6 {
            let demo = DemoTrack(MenuItem(id: id))
            let url = root.deletingLastPathComponent().appending(path: "WheelFixture-\(id).wav")
            defer { try? FileManager.default.removeItem(at: url) }
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000) else { continue }
            buffer.frameLength = 8000
            buffer.floatChannelData?[0].update(repeating: 0, count: 8000)
            do {
                let output = try AVAudioFile(forWriting: url, settings: format.settings)
                for _ in 0..<(74 + id * 3) { try output.write(from: buffer) }
            }
            guard let track = try await library.add(url) else { continue }
            let folder = root.appending(path: track.id)
            let long = id == 1 && ProcessInfo.processInfo.arguments.contains("-LongLabels")
            let fixture = Track(id: track.id, filename: track.filename, title: long ? "До самого последнего маяка" : demo.title, artist: demo.artist,
                                album: long ? "Между берегами и островами" : ["Волны", "Атлас", "Сады", "Город", "Июль", "Снег"][id - 1],
                                duration: track.duration, added: track.added, metadataVersion: 2)
            try JSONEncoder().encode(fixture).write(to: folder.appending(path: "track.json"))
            for small in [true, false] {
                let name = small ? "thumb.jpg" : "cover.jpg"
                if let path = Bundle.module.url(forResource: "Album\(id - 1)" + (small ? "Small" : ""), withExtension: "jpg") {
                    try FileManager.default.copyItem(at: path, to: folder.appending(path: name))
                }
            }
        }
    }
}
#endif
