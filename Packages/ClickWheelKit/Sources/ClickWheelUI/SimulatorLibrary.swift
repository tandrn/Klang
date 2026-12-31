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
        let favorites = ProcessInfo.processInfo.arguments.contains("-LongFavorites")
        for id in 1...(favorites ? 16 : 6) {
            let demo = DemoTrack(MenuItem(id: id))
            let url = root.deletingLastPathComponent().appending(path: "WheelFixture-\(id).wav")
            defer { try? FileManager.default.removeItem(at: url) }
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000) else { continue }
            buffer.frameLength = 8000
            buffer.floatChannelData?[0].update(repeating: 0, count: 8000)
            do {
                let output = try AVAudioFile(forWriting: url, settings: format.settings)
                let short = ProcessInfo.processInfo.arguments.contains("-ShortListen") ||
                    (id == 1 && ProcessInfo.processInfo.arguments.contains("-ShortFirstTrack"))
                let seconds = short ? 16 : 74 + id * 3
                for _ in 0..<seconds { try output.write(from: buffer) }
            }
            guard let track = try await library.add(url) else { continue }
            let folder = root.appending(path: track.id)
            let long = id == 1 && ProcessInfo.processInfo.arguments.contains("-LongLabels")
            if id == 1 && ProcessInfo.processInfo.arguments.contains("-Lyrics") {
                var text = "[00:00.00]Первая строка\n[00:10.00]Вторая строка\n[00:30.00]Третья строка\n[00:35.00]Четвёртая строка\n[00:40.00]Пятая строка\n[00:45.00]Шестая строка\n[00:50.00]Седьмая строка\n[00:55.00]Восьмая строка\n[01:00.00]Девятая строка\n[01:05.00]Последняя строка"
                let veryLong = ProcessInfo.processInfo.arguments.contains("-VeryLongLyrics")
                if veryLong || ProcessInfo.processInfo.arguments.contains("-LongLyrics") {
                    for line in 11...(veryLong ? 180 : 32) {
                        let seconds = 60 + line
                        text += String(format: "\n[%02d:%02d.00]Строка %d для проверки переноса текста при повороте экрана",
                                       seconds / 60, seconds % 60, line)
                    }
                }
                try Data(text.utf8).write(to: folder.appending(path: "lyrics.lrc"))
            }
            if id == 2 && ProcessInfo.processInfo.arguments.contains("-SwitchLyrics") {
                try Data("[00:00.00]Другой трек".utf8).write(to: folder.appending(path: "lyrics.lrc"))
            }
            if id == 1 && ProcessInfo.processInfo.arguments.contains("-Words") {
                let xml = """
                <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
                <p begin="0s" end="12s"><span begin="0s" end="2s">Первая</span> <span begin="2s" end="5s">строка</span> <span begin="5s" end="8s">для</span> <span begin="8s" end="12s">проверки</span></p>
                <p begin="12s">Строка без меток слов</p>
                <p begin="20s">Следующая строка</p>
                </div></body></tt>
                """
                let file = folder.appending(path: "sample.ttml")
                try Data(xml.utf8).write(to: file)
                try await library.attachLyrics(file, id: track.id)
            }
            let fixture = Track(id: track.id, filename: track.filename, title: long ? "До самого последнего маяка" : demo.title, artist: demo.artist,
                                album: long ? "Между берегами и островами" : ["Волны", "Атлас", "Сады", "Город", "Июль", "Снег"][(id - 1) % 6],
                                duration: track.duration, added: track.added, metadataVersion: 2)
            try JSONEncoder().encode(fixture).write(to: folder.appending(path: "track.json"))
            for small in [true, false] {
                let name = small ? "thumb.jpg" : "cover.jpg"
                if let path = Bundle.module.url(forResource: "Album\((id - 1) % 6)" + (small ? "Small" : ""), withExtension: "jpg") {
                    try FileManager.default.copyItem(at: path, to: folder.appending(path: name))
                }
            }
        }
        if ProcessInfo.processInfo.arguments.contains("-Shelf") {
            let ids = try await library.read().map(\.id)
            var settings = LibrarySettings()
            settings.modern = true
            if favorites { settings.favorites = Set(ids) }
            settings.lists = [
                .init(name: "Ночной маршрут", songs: ids),
                .init(name: "Утро у моря", songs: Array(ids.prefix(1))),
                .init(name: "Между городами", songs: Array(ids.suffix(3))),
                .init(name: "В наушниках", songs: Array(ids.prefix(2)))
            ]
            try settings.write(to: root)
        }
    }
}
#endif
