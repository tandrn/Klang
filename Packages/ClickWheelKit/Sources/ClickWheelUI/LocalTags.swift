#if os(iOS)
import AVFoundation
import AudioToolbox

struct LocalTags {
    var title: String?
    var artist: String?
    var artists: [String]?
    var album: String?
    var albumArtist: String?
    var trackNumber: Int?
    var discNumber: Int?

    private static func number(_ value: Any?) -> Int? {
        guard let value, let n = Int(String(describing: value).prefix(while: \.isNumber)), n > 0 else { return nil }
        return n
    }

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
                albumArtist = (fields["album artist"] ?? fields["albumartist"]) as? String
                trackNumber = Self.number(fields["track number"] ?? fields["tracknumber"])
                discNumber = Self.number(fields["disc number"] ?? fields["discnumber"])
            }
            var art: Unmanaged<CFData>?
            size = UInt32(MemoryLayout.size(ofValue: art))
            if AudioFileGetProperty(file, kAudioFilePropertyAlbumArtwork, &size, &art) == noErr,
               let image = art?.takeRetainedValue() { pictures.append(image as Data) }
        }
        if url.pathExtension.lowercased() == "flac", let fields = try? FLACComments.read(url) {
            let credits = fields["ARTIST"] ?? []
            if !credits.isEmpty {
                artists = credits
                artist = credits.joined(separator: ", ")
            }
            album = fields["ALBUM"]?.first ?? album
            title = fields["TITLE"]?.first ?? title
            albumArtist = fields["ALBUMARTIST"]?.first ?? fields["ALBUM ARTIST"]?.first ?? albumArtist
            trackNumber = Self.number(fields["TRACKNUMBER"]?.first) ?? trackNumber
            discNumber = Self.number(fields["DISCNUMBER"]?.first) ?? discNumber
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
            if ["trkn", "disk"].contains(key), let data = try? await item.load(.dataValue), data.count >= 4 {
                let value = Int(data[2]) * 256 + Int(data[3])
                if value > 0 {
                    if key == "trkn" { trackNumber = value } else { discNumber = value }
                }
                continue
            }
            guard let text = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            if item.commonKey == .commonKeyTitle || key == "tit2" { title = text }
            if item.commonKey == .commonKeyArtist || key == "tpe1" { artist = text }
            if item.commonKey == .commonKeyAlbumName || key == "talb" { album = text }
            if ["tpe2", "aart", "albumartist", "album artist"].contains(key) { albumArtist = text }
            if ["trck", "tracknumber"].contains(key) { trackNumber = Self.number(text) ?? trackNumber }
            if ["tpos", "discnumber"].contains(key) { discNumber = Self.number(text) ?? discNumber }
        }
    }
}
#endif
