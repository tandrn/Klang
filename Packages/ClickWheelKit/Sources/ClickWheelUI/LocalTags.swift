#if os(iOS)
import AVFoundation
import AudioToolbox

struct LocalTags {
    var title: String?
    var artist: String?
    var album: String?
    var pictures: [Data] = []

    init(url: URL) async {
        var file: AudioFileID?
        if AudioFileOpenURL(url as CFURL, .readPermission, 0, &file) == noErr, let file {
            defer { AudioFileClose(file) }
            var info: Unmanaged<CFDictionary>?
            var size = UInt32(MemoryLayout.size(ofValue: info))
            if AudioFileGetProperty(file, kAudioFilePropertyInfoDictionary, &size, &info) == noErr,
               let fields = info?.takeRetainedValue() as? [String: Any] {
                title = fields["title"] as? String
                artist = fields["artist"] as? String
                album = fields["album"] as? String
            }
            var art: Unmanaged<CFData>?
            size = UInt32(MemoryLayout.size(ofValue: art))
            if AudioFileGetProperty(file, kAudioFilePropertyAlbumArtwork, &size, &art) == noErr,
               let image = art?.takeRetainedValue() { pictures.append(image as Data) }
        }
        let asset = AVURLAsset(url: url)
        var tags = (try? await asset.load(.commonMetadata)) ?? []
        for format in (try? await asset.load(.availableMetadataFormats)) ?? [] {
            tags += (try? await asset.loadMetadata(for: format)) ?? []
        }
        for item in tags {
            let key = item.identifier?.rawValue.components(separatedBy: "/").last?.lowercased() ?? ""
            if item.commonKey == .commonKeyArtwork || ["apic", "pic", "covr", "artwork"].contains(key) {
                if pictures.count < 4, let data = try? await item.load(.dataValue),
                   !data.isEmpty, !pictures.contains(data) { pictures.append(data) }
                continue
            }
            guard let text = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            if item.commonKey == .commonKeyTitle || key == "tit2" { title = text }
            if item.commonKey == .commonKeyArtist || key == "tpe1" { artist = text }
            if item.commonKey == .commonKeyAlbumName || key == "talb" { album = text }
            if artist == nil && ["tpe2", "aart", "albumartist"].contains(key) { artist = text }
        }
    }
}
#endif
