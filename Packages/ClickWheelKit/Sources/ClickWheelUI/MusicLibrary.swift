#if os(iOS)
import AVFoundation
import ClickWheelCore
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

actor MusicLibrary {
    let root: URL
    private let files = FileManager.default
    private var admission: (@Sendable (String) async throws -> Void)?

    func setAdmission(_ admission: @escaping @Sendable (String) async throws -> Void) { self.admission = admission }

    init(root: URL = URL.applicationSupportDirectory.appending(path: "Music")) {
        self.root = root
    }

    func read() throws -> [Track] {
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        let folders = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                    options: .skipsHiddenFiles)
        return try folders.filter { $0.hasDirectoryPath }.map { folder in
            let data = try Data(contentsOf: folder.appending(path: "track.json"))
            return try JSONDecoder().decode(Track.self, from: data)
        }.sorted { $0.added < $1.added }
    }

    // Only the final directory rename publishes a track. The original stays in Files.
    func add(_ source: URL) async throws -> Track? {
        try await ingest(source, name: nil, album: nil, picture: nil).track
    }

    private func ingest(_ source: URL, name: String?, album: String?, picture: URL?) async throws -> (id: String, track: Track?) {
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        let staging = root.appending(path: ".import-\(UUID().uuidString)")
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }
        let audio = staging.appending(path: "audio").appendingPathExtension(source.pathExtension)
        try copy(source, to: audio)
        let handle = try FileHandle(forReadingFrom: audio)
        defer { try? handle.close() }
        var hash = SHA256()
        while let block = try handle.read(upToCount: 1_048_576), !block.isEmpty {
            try Task.checkCancellation()
            hash.update(data: block)
        }
        let id = hash.finalize().map { String(format: "%02x", $0) }.joined()
        let destination = root.appending(path: id)
        if files.fileExists(atPath: destination.path) {
            if let picture, !files.fileExists(atPath: destination.appending(path: "cover.jpg").path) {
                _ = saveArtwork(try Data(contentsOf: picture), in: destination)
            }
            return (id, nil)
        }
        // The Lab lifecycle must admit a new content generation before publication.
        try await admission?(id)

        let decoder = try AVAudioPlayer(contentsOf: audio)
        let duration = decoder.duration
        guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let tags = await LocalTags(url: audio)
        if !tags.pictures.contains(where: { saveArtwork($0, in: staging) }), let picture {
            _ = saveArtwork(try Data(contentsOf: picture), in: staging)
        }
        let stem = name ?? source.deletingPathExtension().lastPathComponent
        let track = record(tags, id: id, filename: audio.lastPathComponent, stem: stem,
                           artist: nil, album: album, duration: duration, added: .now)
        try JSONEncoder().encode(track).write(to: staging.appending(path: "track.json"))
        try files.moveItem(at: staging, to: destination)
        return (id, track)
    }

    private func copy(_ source: URL, to output: URL) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(readingItemAt: source, options: .withoutChanges, error: &error) { url in
            result = Result {
                guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                try FileManager.default.copyItem(at: url, to: output)
            }
        }
        if let error { throw error }
        try result?.get()
    }

    func writePlaylistCover(_ data: Data, key: UUID) throws {
        let folder = root.appending(path: ".playlists").appending(path: key.uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        guard saveArtwork(data, in: folder) else { throw CocoaError(.fileReadCorruptFile) }
    }

    private func saveArtwork(_ data: Data, in folder: URL) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        for (name, size) in [("cover.jpg", 800), ("thumb.jpg", 160)] {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: size]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  let output = CGImageDestinationCreateWithURL(folder.appending(path: name) as CFURL,
                        UTType.jpeg.identifier as CFString, 1, nil) else { return false }
            CGImageDestinationAddImage(output, image, nil)
            guard CGImageDestinationFinalize(output) else { return false }
        }
        return true
    }

    private func record(_ tags: LocalTags, id: String, filename: String, stem: String, artist: String?,
                        album: String?, duration: Double, added: Date) -> Track {
        var parts = stem.components(separatedBy: " - ")
        let number = parts.count >= 3 ? Int(parts[0]) : nil
        if number != nil { parts.removeFirst() }
        let split = parts.count > 1 && Int(parts[0]) == nil
        return Track(id: id, filename: filename,
                     title: tags.title ?? (split ? parts.dropFirst().joined(separator: " - ") : stem),
                     artist: tags.artists?.joined(separator: ", ") ?? tags.artist ?? tags.albumArtist ?? (split ? parts[0] : artist ?? "Неизвестный исполнитель"),
                     album: tags.album ?? album ?? "", duration: duration, added: added, metadataVersion: 2,
                     albumArtist: tags.albumArtist, trackNumber: tags.trackNumber ?? number, discNumber: tags.discNumber, artists: tags.artists)
    }

    func refresh(_ track: Track) async throws -> Track {
        let folder = root.appending(path: track.id)
        let audio = track.file(in: root)
        guard files.fileExists(atPath: audio.path) else { return track }
        let tags = await LocalTags(url: audio)
        if !files.fileExists(atPath: folder.appending(path: "cover.jpg").path) {
            _ = tags.pictures.contains { saveArtwork($0, in: folder) }
        }
        let updated = record(tags, id: track.id, filename: track.filename, stem: track.title,
                             artist: track.artist, album: track.album, duration: track.duration, added: track.added)
        try JSONEncoder().encode(updated).write(to: folder.appending(path: "track.json"), options: .atomic)
        return updated
    }

    private func portraitURL(_ name: String) -> URL {
        let key = SHA256.hash(data: Data(name.lowercased().precomposedStringWithCanonicalMapping.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return root.appending(path: ".artists").appending(path: key + ".jpg")
    }

    func portrait(_ name: String) -> Data? {
        try? Data(contentsOf: portraitURL(name))
    }

    func portraitCredit(_ name: String) -> URL? {
        guard let text = try? String(contentsOf: portraitURL(name).appendingPathExtension("source"), encoding: .utf8),
              let url = URL(string: text), url.host == "commons.wikimedia.org" else { return nil }
        return url
    }

    func storePortrait(_ data: Data, artist: String, credit: URL? = nil) throws {
        let destination = portraitURL(artist)
        if credit != nil && files.fileExists(atPath: destination.path) { return }
        let staging = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }
        guard saveArtwork(data, in: staging) else { throw CocoaError(.fileReadCorruptFile) }
        try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let source = destination.appendingPathExtension("source")
        if let credit { try credit.absoluteString.write(to: source, atomically: true, encoding: .utf8) }
        else { try? files.removeItem(at: source) }
        try Data(contentsOf: staging.appending(path: "cover.jpg")).write(to: destination, options: .atomic)
    }

    func assignArtwork(_ url: URL, to track: Track) throws {
        let staging = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }
        let image = staging.appending(path: "source")
        try copy(url, to: image)
        guard saveArtwork(try Data(contentsOf: image, options: .mappedIfSafe), in: staging)
        else { throw CocoaError(.fileReadCorruptFile) }
        for name in ["cover.jpg", "thumb.jpg"] {
            try Data(contentsOf: staging.appending(path: name))
                .write(to: root.appending(path: track.id).appending(path: name), options: .atomic)
        }
    }

    func remove(_ track: Track) throws {
        guard track.id.count == 64, track.id.allSatisfy(\.isHexDigit) else { throw CocoaError(.fileWriteInvalidFileName) }
        try files.removeItem(at: root.appending(path: track.id))
    }

    func lyrics(_ id: String) -> [TimedLine] {
        let folder = root.appending(path: id)
        if let data = try? Data(contentsOf: folder.appending(path: "lyrics.json")),
           let lines = try? JSONDecoder().decode([TimedLine].self, from: data) { return lines }
        if let data = try? Data(contentsOf: folder.appending(path: "lyrics.lrc")) {
            let lines = TimedLine.parse(data)
            if !lines.isEmpty { return lines }
        }
        if let data = try? Data(contentsOf: folder.appending(path: "embedded.json")),
           let lines = try? JSONDecoder().decode([TimedLine].self, from: data) { return lines }
        guard let data = try? Data(contentsOf: folder.appending(path: "track.json")),
              let track = try? JSONDecoder().decode(Track.self, from: data) else { return [] }
        if let lines = try? embedded(track), !lines.isEmpty { return lines }
        guard let cached = try? Data(contentsOf: folder.appending(path: "lrclib.json")) else { return [] }
        return (try? JSONDecoder().decode([TimedLine].self, from: cached)) ?? []
    }

    @discardableResult
    func attachLyrics(_ url: URL, id: String, upgrading: Bool = false) throws -> [TimedLine] {
        let ext = url.pathExtension.lowercased()
        guard ["lrc", "ttml"].contains(ext) else { throw CocoaError(.fileReadCorruptFile) }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 1_048_577) ?? Data()
        let ttml = ext == "ttml" ? TTMLReader.parse(data) : []
        let lrc = ext == "lrc" ? TimedLine.parse(data) : []
        return try saveLyrics(ttml: ttml, lrc: lrc, original: data, id: id, upgrading: upgrading)
    }

    private func saveLyrics(ttml: [TimedLine], lrc: [TimedLine], original: Data,
                            id: String, upgrading: Bool) throws -> [TimedLine] {
        let lines = TimedLine.paired(ttml: ttml, lrc: lrc)
        guard !lines.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        if upgrading {
            let previous = lyrics(id)
            guard !previous.isEmpty, !ttml.isEmpty else { return previous }
            // Older caches predate word timing. Never discard different text or custom word times.
            func matches(_ candidate: [TimedLine]) -> Bool {
                previous.count == candidate.count && zip(previous, candidate).allSatisfy {
                    $0.text == $1.text && abs($0.time - $1.time) < 0.001 &&
                    ($0.words == nil || $0.words == $1.words)
                }
            }
            let addsWords = matches(lines) && previous != lines && lines.contains { $0.words != nil }
            let addsLines = previous.count < lines.count &&
                (matches(ttml) || matches(TTMLReader.parse(original, bareSeconds: false)))
            guard addsWords || addsLines else { return previous }
        }
        try JSONEncoder().encode(lines).write(to: root.appending(path: id).appending(path: "lyrics.json"), options: .atomic)
        return lines
    }

    struct ImportResult {
        var tracks: [Track] = []
        var ids: [String] = []
        var errors: [String] = []
    }

    func importArchive(_ source: URL) async throws -> ImportResult {
        let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: temp) }
        let zip = temp.appending(path: "album.zip")
        try copy(source, to: zip)
        let archive = try AlbumArchive(url: zip)
        let songs = archive.entries.filter { !$0.isImage && !$0.isLyrics }
        guard !songs.isEmpty else { throw AlbumArchive.Failure.empty }
        var result = ImportResult()
        var covers: [String: URL] = [:]
        let portraits = archive.entries.filter { $0.isImage && $0.stem.lowercased() == "artist" }
        var assigned = Set<String>()
        for song in songs {
            let local = temp.appending(path: UUID().uuidString)
                .appendingPathExtension((song.name as NSString).pathExtension)
            defer { try? files.removeItem(at: local) }
            do {
                try archive.extract(song, to: local)
                var picture: URL?
                if let entry = archive.cover(for: song) {
                    if covers[entry.name] == nil {
                        let output = temp.appending(path: UUID().uuidString)
                        do {
                            try archive.extract(entry, to: output)
                            covers[entry.name] = output
                        } catch { result.errors.append(entry.name + " — " + error.localizedDescription) }
                    }
                    picture = covers[entry.name]
                }
                let album = song.folder.isEmpty ? source.deletingPathExtension().lastPathComponent :
                    (song.folder as NSString).lastPathComponent
                let imported = try await ingest(local, name: song.stem, album: album, picture: picture)
                if let track = imported.track { result.tracks.append(track) }
                result.ids.append(imported.id)
                if !portraits.isEmpty {
                    let metadata = root.appending(path: imported.id).appending(path: "track.json")
                    if let track = imported.track ?? (try? JSONDecoder().decode(Track.self, from: Data(contentsOf: metadata))),
                       track.credit != "Неизвестный исполнитель",
                       assigned.insert(track.credit).inserted, (!files.fileExists(atPath: portraitURL(track.credit).path) || portraitCredit(track.credit) != nil),
                       let photo = portraits.first(where: { $0.folder == song.folder }) ??
                            portraits.first(where: { $0.folder == (song.folder as NSString).deletingLastPathComponent }) {
                        let output = temp.appending(path: UUID().uuidString)
                        defer { try? files.removeItem(at: output) }
                        do {
                            try archive.extract(photo, to: output)
                            try storePortrait(Data(contentsOf: output), artist: track.credit)
                        } catch { result.errors.append(photo.name + " — ошибка фото") }
                    }
                }
                let folder = root.appending(path: imported.id)
                let existing = files.fileExists(atPath: folder.appending(path: "lyrics.json").path)
                if existing || !files.fileExists(atPath: folder.appending(path: "lyrics.lrc").path) {
                    let matches = archive.entries.filter {
                        $0.isLyrics && $0.folder == song.folder && $0.stem.lowercased() == song.stem.lowercased()
                    }
                    var failure: String?
                    var sources: [String: Data] = [:]
                    for ext in ["ttml", "lrc"] {
                        guard let entry = matches.first(where: { $0.name.lowercased().hasSuffix("." + ext) }) else { continue }
                        let localText = temp.appending(path: UUID().uuidString).appendingPathExtension(ext)
                        defer { try? files.removeItem(at: localText) }
                        do {
                            try archive.extract(entry, to: localText)
                            let handle = try FileHandle(forReadingFrom: localText)
                            defer { try? handle.close() }
                            sources[ext] = try handle.read(upToCount: 1_048_577) ?? Data()
                        } catch { failure = entry.name + " — не удалось прочитать текст" }
                    }
                    if !sources.isEmpty {
                        let xml = sources["ttml"] ?? Data()
                        let ttml = xml.isEmpty ? [] : TTMLReader.parse(xml)
                        let lrc = sources["lrc"].map(TimedLine.parse) ?? []
                        do {
                            _ = try saveLyrics(ttml: ttml, lrc: lrc, original: xml,
                                               id: imported.id, upgrading: existing)
                            failure = nil
                        } catch { failure = song.name + " — не удалось прочитать текст" }
                    }
                    if let failure, !existing { result.errors.append(failure) }
                }
            } catch { result.errors.append(song.name + " — " + error.localizedDescription) }
        }
        return result
    }
}
#endif
