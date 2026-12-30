#if os(iOS)
import AVFoundation
import ClickWheelCore
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

actor MusicLibrary {
    let root: URL
    private let files = FileManager.default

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
        let parts = stem.components(separatedBy: " - ")
        let split = tags.title == nil && parts.count > 1 && Int(parts[0]) == nil
        return Track(id: id, filename: filename,
                     title: tags.title ?? (split ? parts.dropFirst().joined(separator: " - ") : stem),
                     artist: tags.artist ?? tags.albumArtist ?? (split ? parts[0] : artist ?? "Неизвестный исполнитель"),
                     album: tags.album ?? album ?? "", duration: duration, added: added, metadataVersion: 2,
                     albumArtist: tags.albumArtist, trackNumber: tags.trackNumber, discNumber: tags.discNumber)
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
        let songs = archive.entries.filter { !$0.isImage }
        guard !songs.isEmpty else { throw AlbumArchive.Failure.empty }
        var result = ImportResult()
        var covers: [String: URL] = [:]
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
            } catch { result.errors.append(song.name + " — " + error.localizedDescription) }
        }
        return result
    }
}
#endif
