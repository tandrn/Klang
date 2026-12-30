import Foundation
import zlib

/// Classic single-volume ZIP. Entry names are metadata only, never output paths.
public struct AlbumArchive {
    public enum Failure: LocalizedError {
        case invalid, unsupported, limit, empty
        public var errorDescription: String? {
            switch self {
            case .invalid: "Повреждён ZIP или не совпадает контрольная сумма."
            case .unsupported: "Нужен обычный ZIP без пароля, сжатый Deflate или без сжатия."
            case .limit: "Архив слишком большой. Разделите его на несколько альбомов."
            case .empty: "В ZIP нет поддерживаемых аудиофайлов."
            }
        }
    }

    public struct Entry {
        public let name: String
        public let isImage: Bool
        public var isLyrics: Bool { ["lrc","ttml"].contains((name as NSString).pathExtension.lowercased()) }
        fileprivate let method: Int
        fileprivate let checksum: Int
        fileprivate let size: Int
        fileprivate let payload: Range<Int>
        public var folder: String { (name as NSString).deletingLastPathComponent }
        public var stem: String { ((name as NSString).lastPathComponent as NSString).deletingPathExtension }
    }

    private let bytes: Data
    public let entries: [Entry]

    public init(url: URL) throws {
        let bytes = try Data(contentsOf: url, options: .alwaysMapped)
        self.bytes = bytes
        guard bytes.count >= 22 else { throw Failure.invalid }
        func word(_ i: Int) -> Int { Int(bytes[i]) | (Int(bytes[i+1]) << 8) }
        func long(_ i: Int) -> Int { word(i) | (word(i+2) << 16) }
        guard let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 65557), by: -1)
            .first(where: { long($0) == 0x06054b50 && $0 + 22 + word($0+20) == bytes.count })
        else { throw Failure.invalid }
        guard long(end+4) == 0, word(end+8) == word(end+10), word(end+10) < 65535 else { throw Failure.unsupported }
        guard word(end+10) <= 4096 else { throw Failure.limit }
        let directory = long(end+16)
        guard directory + long(end+12) <= end else { throw Failure.invalid }
        var offset = directory
        var items: [Entry] = []
        var total = 0
        for _ in 0..<word(end+10) {
            guard offset + 46 <= end, long(offset) == 0x02014b50 else { throw Failure.invalid }
            let start = offset + 46
            let stop = start + word(offset+28)
            let next = stop + word(offset+30) + word(offset+32)
            guard next <= end else { throw Failure.invalid }
            defer { offset = next }
            let raw = bytes[start..<stop]
            let name = (String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .windowsCP1251) ?? "")
                .replacing("\\", with: "/")
            let parts = name.split(separator: "/")
            guard !name.hasPrefix("/"), !name.hasSuffix("/"), !name.contains("\0"),
                  !parts.contains(where: { $0.hasPrefix(".") || $0 == "__MACOSX" }),
                  (word(offset+40) & 0xf000) != 0xa000 else { continue }
            let ext = (name as NSString).pathExtension.lowercased()
            let image = ["jpg","jpeg","png","heic","webp"].contains(ext)
            let lyrics = ["lrc","ttml"].contains(ext)
            guard image || lyrics || ["mp3","m4a","aac","flac","wav","aiff","aif","caf","alac","mp4"].contains(ext) else { continue }
            let method = word(offset+10)
            guard word(offset+8) & 1 == 0, method == 0 || method == 8 else { throw Failure.unsupported }
            let size = long(offset+24)
            let compressed = long(offset+20)
            total += size
            guard size <= (lyrics ? 1 : image ? 32 : 1024) * 1_048_576, total <= 3_221_225_472 else { throw Failure.limit }
            let local = long(offset+42)
            guard local + 30 <= directory, long(local) == 0x04034b50, word(local+8) == method,
                  word(local+6) & 1 == 0 else { throw Failure.invalid }
            let dataStart = local + 30 + word(local+26) + word(local+28)
            guard dataStart + compressed <= directory, method != 0 || size == compressed else { throw Failure.invalid }
            items.append(Entry(name: name, isImage: image, method: method, checksum: long(offset+16),
                               size: size, payload: dataStart..<(dataStart + compressed)))
        }
        entries = items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func cover(for track: Entry) -> Entry? {
        var folder = track.folder
        while true {
            let candidates = entries.filter { $0.isImage && $0.folder == folder && $0.stem.lowercased() != "artist" }
            for key in [track.stem.lowercased(), "cover", "folder", "front", "album", "artwork", "обложка"] {
                if let match = candidates.first(where: { $0.stem.lowercased() == key }) { return match }
            }
            if candidates.count == 1 { return candidates.first }
            if folder.isEmpty { break }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return nil
    }

    public func extract(_ item: Entry, to target: URL) throws {
        guard item.payload.upperBound <= bytes.count else { throw Failure.invalid }
        try Data().write(to: target, options: .withoutOverwriting)
        let file = try FileHandle(forWritingTo: target)
        defer { try? file.close() }
        var count = 0
        var crc: uLong = 0
        func write(_ data: Data) throws {
            try Task.checkCancellation()
            count += data.count
            guard count <= item.size else { throw Failure.invalid }
            crc = data.withUnsafeBytes { crc32(crc, $0.bindMemory(to: Bytef.self).baseAddress, uInt(data.count)) }
            try file.write(contentsOf: data)
        }
        let block = 131072
        if item.method == 0 {
            for i in stride(from: item.payload.lowerBound, to: item.payload.upperBound, by: block) {
                try write(bytes[i..<min(i + block, item.payload.upperBound)])
            }
        } else {
            var stream = z_stream()
            guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
            else { throw Failure.invalid }
            defer { inflateEnd(&stream) }
            try bytes.withUnsafeBytes { raw in
                guard let input = raw.bindMemory(to: Bytef.self).baseAddress else { throw Failure.invalid }
                stream.next_in = UnsafeMutablePointer(mutating: input.advanced(by: item.payload.lowerBound))
                stream.avail_in = uInt(item.payload.count)
                var buffer = [UInt8](repeating: 0, count: block)
                while true {
                    let result = buffer.withUnsafeMutableBufferPointer { output in
                        stream.next_out = output.baseAddress
                        stream.avail_out = uInt(block)
                        return inflate(&stream, Z_NO_FLUSH)
                    }
                    guard result == Z_OK || result == Z_STREAM_END else { throw Failure.invalid }
                    let n = block - Int(stream.avail_out)
                    if n > 0 { try write(Data(buffer.prefix(n))) }
                    if result == Z_STREAM_END { break }
                }
            }
        }
        guard count == item.size, Int(crc) == item.checksum else { throw Failure.invalid }
    }
}
