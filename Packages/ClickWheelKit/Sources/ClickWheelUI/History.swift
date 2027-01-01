import Foundation

/// Inputs describe confirmed positive-gain render frames, never UI elapsed time.
/// IDs are allocated by the recorder before attempting a durable write.
enum History {
    enum Failure: Error, Equatable {
        case invalid(String), conflict, notMigrated, missingStore, existingStore
        case schema(Int), wrongLibrary, deletedTrack, injected
        case sqlite(Int32)
    }

    struct Track: Codable, Equatable, Sendable {
        let id: String
        let title: String
        let artist: String
        let album: String
    }

    struct Pass: Codable, Equatable, Sendable {
        enum Policy: String, Codable, Sendable { case normal, legacyAlreadyCounted }
        let id: UUID
        let track: Track
        let durationFrames: Int64
        let sampleRate: Double
        var policy = Policy.normal
        // Optional for legacy checkpoints; new render delivery requires the exact media.
        var mediaSHA256: String? = nil
    }

    struct Progress: Codable, Equatable, Sendable {
        let pass: Pass
        var ranges: [Range<Int64>] = []
        var qualifiedAt: Date?
        var lastKind: Kind = .started
        var lastFrame: Int64 = 0
        var lastTimelineID: UUID?
        var lastTick: Int64?
        var revision: Int64 = 0
    }

    struct Timeline: Codable, Equatable, Sendable {
        let id: UUID
        let sessionID: UUID
        let ticksPerSecond: Int64
    }

    struct Anchor: Codable, Equatable, Sendable {
        let id: UUID
        let timelineID: UUID
        let tick: Int64
        let utc: Date
        let timezoneOffset: Int
        var ambiguous = false
    }

    struct Interval: Codable, Equatable, Sendable {
        let id: UUID
        let passID: UUID
        let sessionID: UUID
        let timelineID: UUID
        let anchorID: UUID
        let source: Range<Int64>
        let ticks: Range<Int64>
        let transportGeneration: UUID
    }

    enum Kind: String, Codable, Sendable {
        case started, resumed, paused, seeked, completed, skipped, interrupted, failed, routeReset, checkpoint
    }

    struct Event: Codable, Equatable, Sendable {
        let id: UUID
        let sessionID: UUID
        let sequence: Int64
        let passID: UUID
        let timelineID: UUID
        let anchorID: UUID
        let tick: Int64
        let frame: Int64
        let transportGeneration: UUID
        let kind: Kind
    }

    struct Gap: Codable, Equatable, Sendable {
        let id: UUID
        let at: Date
        let reason: String
    }

    struct Legacy: Codable, Equatable, Sendable {
        let trackID: String
        let count: Int64
        let last: Date
    }

    /// A bounded checkpoint, including at most five seconds of confirmed intervals in
    /// the future adapter. Store retries must retain this ID and the item IDs.
    struct Batch: Codable, Sendable {
        var id = UUID()
        var passes: [Pass] = []
        var timelines: [Timeline] = []
        var anchors: [Anchor] = []
        var intervals: [Interval] = []
        var events: [Event] = []
        var gaps: [Gap] = []

        func validateSize() throws {
            let count = passes.count + timelines.count + anchors.count + intervals.count + events.count + gaps.count
            guard count <= 1024 else { throw Failure.invalid("batch size") }
            // Bound retained memory as well as row count; no artwork, media or lyrics.
            guard passes.allSatisfy({ $0.track.id.utf8.count <= 1024 &&
                $0.track.title.utf8.count <= 4096 && $0.track.artist.utf8.count <= 4096 &&
                $0.track.album.utf8.count <= 4096 }),
                  gaps.allSatisfy({ $0.reason.utf8.count <= 1024 }) else { throw Failure.invalid("metadata size") }
            let metadataBytes = passes.reduce(0) { $0 + $1.track.id.utf8.count + $1.track.title.utf8.count +
                $1.track.artist.utf8.count + $1.track.album.utf8.count } + gaps.reduce(0) { $0 + $1.reason.utf8.count }
            guard metadataBytes <= 131_072 else { throw Failure.invalid("metadata total") }
            let declared = Set(passes.map(\.id))
            let referenced = Set(intervals.map(\.passID) + events.map(\.passID))
            guard declared.isSuperset(of: referenced) else { throw Failure.invalid("checkpoint pass snapshots") }
            // A render reset/session boundary closes one checkpoint before opening the
            // next. Ticks cannot order records from incomparable clocks in one batch.
            guard Set(intervals.map(\.timelineID) + events.map(\.timelineID)).count <= 1 else {
                throw Failure.invalid("checkpoint timeline boundary")
            }
        }
    }

    struct Counter: Equatable, Sendable {
        var count: Int64 = 0
        var last: Date?
    }

    struct Summary: Sendable {
        var totalSeconds = 0.0
        var trackSeconds: [String: Double] = [:]
        var coverageStart: Date?
        var gaps: [Gap] = []
        var ambiguousClock = false
    }

    static func union(_ ranges: [Range<Int64>]) -> [Range<Int64>] {
        var result: [Range<Int64>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) where !range.isEmpty {
            if let last = result.last, last.upperBound >= range.lowerBound {
                result[result.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else { result.append(range) }
        }
        return result
    }

    /// First newly-covered frame that reaches ceil(75% of source frames). Replayed
    /// frames add listening time but cannot make the unique-coverage threshold earlier.
    static func qualificationOffset(source: Range<Int64>, progress: Progress) -> Int64? {
        guard progress.qualifiedAt == nil, progress.pass.policy == .normal else { return nil }
        let covered = progress.ranges.reduce(Int64(0)) { $0 + $1.count64 }
        var needed = progress.pass.durationFrames - progress.pass.durationFrames / 4 - covered
        guard needed > 0 else { return nil }
        var cursor = source.lowerBound
        for range in progress.ranges where range.upperBound > cursor && range.lowerBound < source.upperBound {
            let end = min(source.upperBound, range.lowerBound)
            if end > cursor {
                if end - cursor >= needed { return cursor - source.lowerBound + needed }
                needed -= end - cursor
            }
            cursor = max(cursor, range.upperBound)
        }
        return source.upperBound - cursor >= needed ? cursor - source.lowerBound + needed : nil
    }
}

private extension Range where Bound == Int64 {
    var count64: Int64 { upperBound - lowerBound }
}
