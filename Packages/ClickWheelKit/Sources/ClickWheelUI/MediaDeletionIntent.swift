import Foundation

struct MediaDeletionIntent: Codable, Equatable, Sendable {
    enum Stage: Int, Codable, Sendable, CaseIterable {
        case requested, fenced, staged, historyDeleted, settingsRemoved, filesRemoved, complete
    }
    let id: UUID
    let trackID: String
    var stage: Stage = .requested
    var revision: Int64 = 0

    static func validate(trackID: String) throws {
        guard trackID.utf8.count == 64, trackID.utf8.allSatisfy({
            (48...57).contains($0) || (97...102).contains($0)
        }) else { throw History.Failure.invalid("media track ID") }
    }
}
