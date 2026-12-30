#if os(iOS)
import Foundation

/// Read Vorbis fields that may be absent from AudioToolbox's standard info dictionary.
enum FLACComments {
    static func read(_ url: URL) throws -> [String: [String]] {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard try file.read(upToCount: 4) == Data("fLaC".utf8) else { return [:] }
        for _ in 0..<128 {
            guard let header = try file.read(upToCount: 4), header.count == 4 else { break }
            let size = header.dropFirst().reduce(0) { $0 * 256 + Int($1) }
            if header[0] & 127 == 4 {
                guard size <= 2_097_152, let data = try file.read(upToCount: size),
                      data.count == size else { return [:] }
                return parse(data)
            }
            if header[0] & 128 != 0 { break }
            try file.seek(toOffset: file.offset() + UInt64(size))
        }
        return [:]
    }

    static func parse(_ data: Data) -> [String: [String]] {
        var rest = data[...]
        func integer() -> Int? {
            guard rest.count >= 4 else { return nil }
            defer { rest = rest.dropFirst(4) }
            return rest.prefix(4).reversed().reduce(0) { $0 * 256 + Int($1) }
        }
        guard let vendor = integer(), vendor <= rest.count else { return [:] }
        rest = rest.dropFirst(vendor)
        guard let count = integer(), count <= 4096 else { return [:] }
        var values = [String: [String]]()
        for _ in 0..<count {
            guard let length = integer(), length <= rest.count else { break }
            let field = rest.prefix(length)
            rest = rest.dropFirst(length)
            guard length <= 1_048_576, let text = String(data: field, encoding: .utf8) else { continue }
            let pair = text.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { values[String(pair[0]).uppercased(), default: []].append(value) }
        }
        return values
    }
}
#endif
