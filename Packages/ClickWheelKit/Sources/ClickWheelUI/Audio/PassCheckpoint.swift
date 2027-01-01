#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import Foundation

/// A candidate position, not a durable History/SQLite commit. Includes the full
/// domain so a restore cannot silently change duration, media, rate or passID.
struct PassCheckpoint: Codable, Equatable {
    let domain: PassFrameDomain
    let frame: Int64

    init(domain: PassFrameDomain, frame: Int64) throws {
        try domain.validate(position: frame)
        self.domain = domain
        self.frame = frame
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(domain: values.decode(PassFrameDomain.self, forKey: .domain),
                      frame: values.decode(Int64.self, forKey: .frame))
    }
}
#endif
