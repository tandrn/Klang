#if os(iOS)
import AVFoundation

enum GainMode: String, CaseIterable {
    case off = "Выкл."
    case track = "Трек"
    case album = "Альбом"

    func volume(_ tags: [String: [String]]) -> Float {
        guard self != .off else { return 1 }
        func number(_ key: String) -> Double? {
            guard let raw = tags["REPLAYGAIN_" + key]?.first,
                  let value = Double(raw.lowercased().replacingOccurrences(of: "db", with: "")
                    .trimmingCharacters(in: .whitespaces)), value.isFinite else { return nil }
            return value
        }
        let album = self == .album && number("ALBUM_GAIN") != nil
        guard let db = number(album ? "ALBUM_GAIN" : "TRACK_GAIN") else { return 1 }
        let peak = (album ? number("ALBUM_PEAK") : nil) ?? number("TRACK_PEAK") ?? 1
        // AVAudioPlayer supports attenuation only. Keep headroom for intersample peaks.
        return Float(min(1 / max(1, peak), pow(10, db / 20)))
    }
}

extension FLACComments {
    static func transcript(_ tags: [String: [String]]) -> [TimedLine] {
        let keys = ["SYNCEDLYRICS", "SYNCED_LYRICS", "LYRICS", "UNSYNCEDLYRICS", "UNSYNCED_LYRICS"]
        var plain: String?
        for key in keys {
            guard let values = tags[key] else { continue }
            let text = values.joined(separator: "\n")
            let data = Data(text.utf8)
            guard !data.isEmpty, data.count <= 1_048_576 else { continue }
            if text.hasPrefix("<") {
                let lines = TTMLReader.parse(data)
                if !lines.isEmpty { return lines }
                continue
            }
            let lines = TimedLine.parse(data)
            if !lines.isEmpty { return lines }
            if plain == nil { plain = text }
        }
        return plain?.split(whereSeparator: \.isNewline).map { TimedLine(time: -1, text: String($0)) } ?? []
    }
}

extension MusicLibrary {
    func embedded(_ track: Track) throws -> [TimedLine] {
        let url = track.file(in: root)
        guard url.pathExtension.lowercased() == "flac" else { return [] }
        return FLACComments.transcript(try FLACComments.read(url))
    }

    func scanLyrics(_ tracks: [Track]) -> String {
        var found = 0, failed = 0
        for track in tracks where track.filename.lowercased().hasSuffix(".flac") {
            do {
                let lines = try embedded(track)
                guard !lines.isEmpty else { continue }
                let dest = root.appending(path: track.id).appending(path: "embedded.json")
                try JSONEncoder().encode(lines).write(to: dest, options: .atomic)
                found += 1
            } catch { failed += 1 }
        }
        return "FLAC с текстом: \(found)" + (failed > 0 ? " · Ошибок: \(failed)" : "")
    }

    func fileInfo(_ track: Track) -> [String] {
        let url = track.file(in: root)
        let file = try? AVAudioFile(forReading: url)
        let format = file?.fileFormat.streamDescription.pointee
        let code = format?.mFormatID.bigEndian
        let codec = code.map { value in
            withUnsafeBytes(of: value) { String(decoding: $0, as: UTF8.self).uppercased() }
        } ?? url.pathExtension.uppercased()
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let rate = Int(format?.mSampleRate ?? 0)
        var bits = Int(format?.mBitsPerChannel ?? 0)
        if url.pathExtension.lowercased() == "flac", let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            if let data = try? handle.read(upToCount: 26), data.count == 26,
               data.starts(with: "fLaC".utf8), data[4] & 127 == 0 {
                bits = Int((data[20] & 1) << 4 | (data[21] >> 4)) + 1
            }
        }
        let lines = lyrics(track.id)
        let kind = lines.isEmpty ? "Нет" : lines.first?.time == -1 ? "Обычный" :
            lines.contains { $0.words != nil } ? "По словам" : "По строкам"
        return [codec, bytes > 0 && track.duration > 0 ? "≈ \(Int(Double(bytes) * 0.008 / track.duration)) кбит/с" : "—",
                rate > 0 ? "\(rate) Гц" : "—", bits > 0 ? "\(bits) бит" : "—", kind]
    }
}
#endif
