import Foundation
import CryptoKit

/// Sole durable authority for new qualifications. Never opens settings or audio files.
/// Creation is explicit: an absent/damaged existing store cannot silently re-import legacy.
actor HistoryStore {
    enum OpenMode { case create, existing }
    enum CommitFault: Sendable { case none, beforeCommit, afterCommit }
    private let db: HistoryDatabase

    init(url: URL, libraryID: UUID, mode: OpenMode = .existing, maximumPages: Int? = nil) throws {
        let exists = FileManager.default.fileExists(atPath: url.path)
        if mode == .create && exists { throw History.Failure.existingStore }
        if mode == .existing && !exists { throw History.Failure.missingStore }
        let db = try HistoryDatabase(url: url, create: mode == .create)
        try db.query("PRAGMA foreign_keys=ON")
        let version = try db.query("PRAGMA user_version").first?.first?.integer ?? 0
        if mode == .create {
            try db.executeScript(Self.schema)
            try db.query("INSERT INTO meta VALUES(1, ?, NULL, NULL, 0, NULL)", [.text(libraryID.uuidString)])
        } else {
            guard version == 1 || version == 2 else { throw History.Failure.schema(Int(version)) }
            guard try db.query("PRAGMA quick_check").first?.first?.text == "ok" else {
                throw History.Failure.invalid("corrupt store")
            }
            guard try db.query("SELECT library FROM meta WHERE id=1").first?.first?.text == libraryID.uuidString else {
                throw History.Failure.wrongLibrary
            }
            if version == 1 {
                try db.executeScript("""
                    BEGIN IMMEDIATE;
                    \(Self.deletionTable);
                    PRAGMA user_version=2;
                    COMMIT;
                    """)
            }
        }
        // DELETE journaling bounds sidecar disk use; FULL sync keeps checkpoint semantics.
        try db.query("PRAGMA synchronous=FULL")
        if let maximumPages {
            guard maximumPages > 0 else { throw History.Failure.invalid("page limit") }
            try db.query("PRAGMA max_page_count=\(maximumPages)")
        }
        self.db = db
    }

    /// Caller first serializes/stops the legacy writer. Marker, baseline and coverageStart
    /// commit together. Once imported, even a different migrationID cannot rebase counts.
    func migrateLegacy(_ entries: [History.Legacy], migrationID: UUID, coverageStart: Date,
                       fault: CommitFault = .none) throws {
        if try migrated() { return }
        guard coverageStart.timeIntervalSince1970.isFinite,
              Set(entries.map(\.trackID)).count == entries.count else { throw History.Failure.invalid("legacy") }
        try transaction(fault: fault) {
            for entry in entries {
                guard entry.count >= 0, !entry.trackID.isEmpty, entry.last.timeIntervalSince1970.isFinite else {
                    throw History.Failure.invalid("legacy entry")
                }
                try db.query("INSERT INTO baseline VALUES(?, ?, ?)", [
                    .text(entry.trackID), .integer(entry.count), .real(entry.last.timeIntervalSince1970)])
            }
            try db.query("UPDATE meta SET migration=?, coverage=?, revision=revision+1 WHERE id=1", [
                .text(migrationID.uuidString), .real(coverageStart.timeIntervalSince1970)])
        }
    }

    /// Fully synchronous within this actor: no actor reentrancy inside a transaction.
    /// Repeating an acknowledged or unacknowledged batch is an idempotent lookup.
    @discardableResult
    func write(_ batch: History.Batch, fault: CommitFault = .none) throws -> Int64 {
        try batch.validateSize()
        guard try migrated() else { throw History.Failure.notMigrated }
        let payload = try db.encode(batch).data
        guard payload.count <= 1_000_000 else { throw History.Failure.invalid("batch bytes") }
        let fingerprint = Data(SHA256.hash(data: payload))
        if let old = try db.query("SELECT revision, fingerprint FROM batches WHERE id=?", [.text(batch.id.uuidString)]).first {
            guard old[1].data == fingerprint else { throw History.Failure.conflict }
            return old[0].integer
        }
        var committedRevision: Int64 = 0
        try transaction(fault: fault) {
            for pass in batch.passes {
                guard !pass.track.id.isEmpty, pass.durationFrames > 0, pass.sampleRate.isFinite,
                      pass.sampleRate >= 1, pass.sampleRate <= 1_536_000 else { throw History.Failure.invalid("pass") }
                if let hash = pass.mediaSHA256 {
                    guard hash.utf8.count == 64, hash.utf8.allSatisfy({
                        (48...57).contains($0) || (97...102).contains($0)
                    }) else { throw History.Failure.invalid("media fingerprint") }
                }
                guard try db.query("SELECT id FROM deleted WHERE id=?", [.text(pass.track.id)]).isEmpty else {
                    throw History.Failure.deletedTrack
                }
                if let old = try progress(pass.id) {
                    guard old.pass == pass else { throw History.Failure.conflict }
                } else {
                    try db.query("INSERT INTO passes VALUES(?, ?, ?)", [
                        .text(pass.id.uuidString), .text(pass.track.id), try db.encode(History.Progress(pass: pass))])
                }
            }
            for timeline in batch.timelines {
                guard timeline.ticksPerSecond > 0 else { throw History.Failure.invalid("timeline") }
                try immutable(timeline, id: timeline.id, table: "timelines", insert: {
                    try db.query("INSERT INTO timelines VALUES(?, ?, ?, 0)", [
                        .text(timeline.id.uuidString), .text(timeline.sessionID.uuidString), try db.encode(timeline)])
                })
            }
            for anchor in batch.anchors {
                guard anchor.tick >= 0, anchor.utc.timeIntervalSince1970.isFinite,
                      (-86400...86400).contains(anchor.timezoneOffset) else { throw History.Failure.invalid("anchor") }
                _ = try timeline(anchor.timelineID)
                try immutable(anchor, id: anchor.id, table: "anchors", insert: {
                    // A new wall-clock anchor cannot retroactively split an interval.
                    guard try db.query("SELECT id FROM intervals WHERE timeline=? AND lo<? AND hi>? LIMIT 1", [
                        .text(anchor.timelineID.uuidString), .integer(anchor.tick), .integer(anchor.tick)]).isEmpty else {
                        throw History.Failure.conflict
                    }
                    try db.query("INSERT INTO anchors VALUES(?, ?, ?, ?)", [
                        .text(anchor.id.uuidString), .text(anchor.timelineID.uuidString),
                        .integer(anchor.tick), try db.encode(anchor)])
                })
            }
            committedRevision = try revision() + 1
            if let id = batch.intervals.first?.timelineID ?? batch.events.first?.timelineID {
                try activate(id)
            }
            // Intervals describe their end boundary; same-tick commands follow that
            // boundary. A seek inside an unsplit interval is rejected by the cursor.
            let records = batch.intervals.map(Record.interval) + batch.events.map(Record.event)
            for item in records.sorted(by: { ($0.tick, $0.tie) < ($1.tick, $1.tie) }) {
                switch item {
                case .interval(let interval): try record(interval, revision: committedRevision)
                case .event(let event): try record(event, revision: committedRevision)
                }
            }
            for gap in batch.gaps {
                guard gap.at.timeIntervalSince1970.isFinite else { throw History.Failure.invalid("gap") }
                try immutable(gap, id: gap.id, table: "gaps", insert: {
                    try db.query("INSERT INTO gaps VALUES(?, ?)", [.text(gap.id.uuidString), try db.encode(gap)])
                })
            }
            try db.query("UPDATE meta SET revision=? WHERE id=1", [.integer(committedRevision)])
            try db.query("INSERT INTO batches VALUES(?, ?, ?)", [
                .text(batch.id.uuidString), .integer(committedRevision), .blob(fingerprint)])
        }
        return committedRevision
    }

    func progress(_ passID: UUID) throws -> History.Progress? {
        guard let row = try db.query("SELECT data FROM passes WHERE id=?", [.text(passID.uuidString)]).first else { return nil }
        return try db.decode(History.Progress.self, row[0])
    }

    func revision() throws -> Int64 { try db.query("SELECT revision FROM meta WHERE id=1")[0][0].integer }

    // A single snapshot for launch, including the immutable imported baseline.
    func listeningSnapshot() throws -> [History.Legacy] {
        let rows = try db.query("""
            SELECT track, sum(n), max(stamp) FROM (
                SELECT track, count AS n, last AS stamp FROM baseline
                UNION ALL
                SELECT p.track, count(*), max(q.at)
                FROM qualifications q JOIN passes p ON p.id=q.pass GROUP BY p.track
            ) GROUP BY track HAVING sum(n)>0
            """)
        return rows.map { History.Legacy(trackID: $0[0].text, count: $0[1].integer,
                                         last: Date(timeIntervalSince1970: $0[2].real)) }
    }

    // Only after the writer is stopped. Preserve the migration marker so that
    // old JSON cannot restore cleared counters on the next launch.
    func clearListening(trackID: String? = nil) throws {
        try transaction(fault: .none) {
            if let trackID {
                try db.query("DELETE FROM baseline WHERE track=?", [.text(trackID)])
                try db.query("DELETE FROM passes WHERE track=?", [.text(trackID)])
            } else {
                for table in ["baseline", "passes", "anchors", "timelines", "gaps", "batches"] {
                    try db.query("DELETE FROM " + table)
                }
                try db.query("UPDATE meta SET activeTimeline=NULL, coverage=? WHERE id=1",
                             [.real(Date().timeIntervalSince1970)])
            }
            try db.query("UPDATE meta SET revision=revision+1 WHERE id=1")
        }
    }

    func counter(_ trackID: String) throws -> History.Counter {
        var result = History.Counter()
        if let row = try db.query("SELECT count, last FROM baseline WHERE track=?", [.text(trackID)]).first {
            result.count = row[0].integer
            result.last = Date(timeIntervalSince1970: row[1].real)
        }
        let row = try db.query("SELECT count(*), max(at) FROM qualifications q JOIN passes p ON p.id=q.pass WHERE p.track=?", [.text(trackID)])[0]
        let sum = result.count.addingReportingOverflow(row[0].integer)
        guard !sum.overflow else { throw History.Failure.invalid("counter overflow") }
        result.count = sum.partialValue
        if case .null = row[1] {} else {
            result.last = max(result.last ?? .distantPast, Date(timeIntervalSince1970: row[1].real))
        }
        return result
    }

    /// A tombstone prevents an in-flight old checkpoint from resurrecting deleted rows.
    /// Library/media deletion must coordinate separately and report its own failures.
    func delete(trackID: String, fault: CommitFault = .none) throws {
        try transaction(fault: fault) {
            try db.query("INSERT OR IGNORE INTO deleted VALUES(?)", [.text(trackID)])
            try db.query("DELETE FROM baseline WHERE track=?", [.text(trackID)])
            try db.query("DELETE FROM passes WHERE track=?", [.text(trackID)])
            try db.query("UPDATE meta SET revision=revision+1 WHERE id=1")
        }
    }

    func deletion(_ trackID: String) throws -> MediaDeletionIntent? {
        guard let row = try db.query("SELECT operation, stage, data FROM media_deletions WHERE track=?", [.text(trackID)]).first else { return nil }
        let intent = try db.decode(MediaDeletionIntent.self, row[2])
        try MediaDeletionIntent.validate(trackID: intent.trackID)
        guard intent.trackID == trackID, intent.id.uuidString == row[0].text,
              intent.stage.rawValue == row[1].integer, intent.revision > 0 else {
            throw History.Failure.invalid("deletion intent")
        }
        return intent
    }

    /// At most 32 unfinished operations per library; recovery never loads an
    /// unbounded backlog. Completed rows also guard against late re-admission.
    func pendingDeletions() throws -> [MediaDeletionIntent] {
        let ids = try db.query("SELECT track FROM media_deletions WHERE stage<>? ORDER BY track LIMIT 33",
                              [.integer(Int64(MediaDeletionIntent.Stage.complete.rawValue))])
        guard ids.count <= 32 else { throw History.Failure.invalid("deletion capacity") }
        return try ids.map {
            guard let intent = try deletion($0[0].text) else { throw History.Failure.conflict }
            return intent
        }
    }

    /// Explicit re-import only, after the application has joined every old writer
    /// and resolved its terminal history. An unfinished deletion is never reset.
    func readmitCompletedDeletion(_ trackID: String) throws {
        guard let intent = try deletion(trackID) else { return }
        guard intent.stage == .complete else { throw History.Failure.deletedTrack }
        try transaction(fault: .none) {
            try db.query("DELETE FROM media_deletions WHERE track=?", [.text(trackID)])
            try db.query("DELETE FROM deleted WHERE id=?", [.text(trackID)])
            try db.query("UPDATE meta SET revision=revision+1 WHERE id=1")
        }
    }

    func beginDeletion(trackID: String, fault: CommitFault = .none) throws -> MediaDeletionIntent {
        try MediaDeletionIntent.validate(trackID: trackID)
        guard try migrated() else { throw History.Failure.notMigrated }
        if let existing = try deletion(trackID) { return existing }
        guard try pendingDeletions().count < 32 else { throw History.Failure.invalid("deletion capacity") }
        var intent = MediaDeletionIntent(id: UUID(), trackID: trackID)
        try transaction(fault: fault) {
            intent.revision = try revision() + 1
            try db.query("INSERT INTO media_deletions VALUES(?, ?, ?, ?)", [
                .text(trackID), .text(intent.id.uuidString), .integer(0), try db.encode(intent)])
            try db.query("UPDATE meta SET revision=? WHERE id=1", [.integer(intent.revision)])
        }
        return intent
    }

    /// Monotonic CAS. History purge and the durable stage advance commit together.
    /// Repeating a committed transition returns its existing revision unchanged.
    func advanceDeletion(_ previous: MediaDeletionIntent, to stage: MediaDeletionIntent.Stage,
                         fault: CommitFault = .none) throws -> MediaDeletionIntent {
        guard var intent = try deletion(previous.trackID), intent.id == previous.id else { throw History.Failure.conflict }
        if intent.stage == stage { return intent }
        guard intent == previous, stage.rawValue == previous.stage.rawValue + 1 else { throw History.Failure.conflict }
        try transaction(fault: fault) {
            if stage == .historyDeleted {
                try db.query("INSERT OR IGNORE INTO deleted VALUES(?)", [.text(intent.trackID)])
                try db.query("DELETE FROM baseline WHERE track=?", [.text(intent.trackID)])
                try db.query("DELETE FROM passes WHERE track=?", [.text(intent.trackID)])
            }
            intent.stage = stage; intent.revision = try revision() + 1
            try db.query("UPDATE media_deletions SET stage=?, data=? WHERE track=?", [
                .integer(Int64(stage.rawValue)), try db.encode(intent), .text(intent.trackID)])
            try db.query("UPDATE meta SET revision=? WHERE id=1", [.integer(intent.revision)])
        }
        return intent
    }

    /// Calendar/timezone defines the caller's DateInterval (e.g. Calendar.dateInterval).
    /// Clip each anchor mapping to that period before union, never union wall-clock dates.
    func summary(in period: DateInterval? = nil) throws -> History.Summary {
        var result = History.Summary()
        let meta = try db.query("SELECT coverage FROM meta WHERE id=1")[0][0]
        if case .null = meta {} else { result.coverageStart = Date(timeIntervalSince1970: meta.real) }
        result.gaps = try db.query("SELECT data FROM gaps").map { try db.decode(History.Gap.self, $0[0]) }
        let lower = period?.start.timeIntervalSince1970 ?? -Double.greatestFiniteMagnitude
        let upper = period?.end.timeIntervalSince1970 ?? Double.greatestFiniteMagnitude
        var offset = 0
        var last: [String: Range<Double>] = [:]
        while true {
            let rows = try db.query("""
                SELECT i.data, t.data, a.data, p.track FROM intervals i
                JOIN timelines t ON t.id=i.timeline JOIN anchors a ON a.id=i.anchor
                JOIN passes p ON p.id=i.pass WHERE i.utcEnd>? AND i.utcStart<?
                ORDER BY i.timeline, i.lo, i.id LIMIT 256 OFFSET ?
                """, [.real(lower), .real(upper), .integer(Int64(offset))])
            if rows.isEmpty { break }
            for row in rows {
                let interval = try db.decode(History.Interval.self, row[0])
                let timeline = try db.decode(History.Timeline.self, row[1])
                let anchor = try db.decode(History.Anchor.self, row[2])
                let rate = Double(timeline.ticksPerSecond)
                let utc = anchor.utc.timeIntervalSince1970
                let start = max(Double(interval.ticks.lowerBound), Double(anchor.tick) + (lower - utc) * rate)
                let end = min(Double(interval.ticks.upperBound), Double(anchor.tick) + (upper - utc) * rate)
                guard end > start else { continue }
                let key = timeline.sessionID.uuidString + timeline.id.uuidString
                result.totalSeconds += Self.add(start..<end, key: key, last: &last) / rate
                result.trackSeconds[row[3].text, default: 0] += Self.add(start..<end, key: key + row[3].text, last: &last) / rate
                result.ambiguousClock = result.ambiguousClock || anchor.ambiguous
            }
            offset += rows.count
        }
        return result
    }

    private static func add(_ range: Range<Double>, key: String, last: inout [String: Range<Double>]) -> Double {
        let previous = last[key]
        let added = range.upperBound - max(range.lowerBound, previous?.upperBound ?? range.lowerBound)
        last[key] = min(range.lowerBound, previous?.lowerBound ?? range.lowerBound)..<max(range.upperBound, previous?.upperBound ?? range.upperBound)
        return max(0, added)
    }

    private func migrated() throws -> Bool {
        let value = try db.query("SELECT migration FROM meta WHERE id=1")[0][0]
        if case .null = value { return false }; return true
    }

    private func timeline(_ id: UUID) throws -> History.Timeline {
        guard let row = try db.query("SELECT data FROM timelines WHERE id=?", [.text(id.uuidString)]).first else {
            throw History.Failure.invalid("missing timeline")
        }
        return try db.decode(History.Timeline.self, row[0])
    }

    private func anchor(_ id: UUID) throws -> History.Anchor {
        guard let row = try db.query("SELECT data FROM anchors WHERE id=?", [.text(id.uuidString)]).first else {
            throw History.Failure.invalid("missing anchor")
        }
        return try db.decode(History.Anchor.self, row[0])
    }

    private enum Record {
        case interval(History.Interval), event(History.Event)
        var tick: Int64 {
            switch self { case .interval(let i): i.ticks.upperBound; case .event(let e): e.tick }
        }
        var tie: Int64 {
            switch self { case .interval: -1; case .event(let e): e.sequence }
        }
    }

    private func activate(_ id: UUID) throws {
        let key = id.uuidString
        let active = try db.query("SELECT activeTimeline FROM meta WHERE id=1")[0][0].text
        guard let row = try db.query("SELECT closed FROM timelines WHERE id=?", [.text(key)]).first,
              row[0].integer == 0 else { throw History.Failure.invalid("closed timeline") }
        if active != key {
            try db.query("UPDATE timelines SET closed=1 WHERE id=?", [.text(active)])
            try db.query("UPDATE meta SET activeTimeline=? WHERE id=1", [.text(key)])
        }
    }

    private func advance(_ progress: inout History.Progress, timeline: UUID, tick: Int64) throws {
        if progress.lastTimelineID == timeline, let previous = progress.lastTick, tick < previous {
            throw History.Failure.invalid("out of order checkpoint")
        }
        progress.lastTimelineID = timeline
        progress.lastTick = tick
    }

    private func immutable<T: Codable & Equatable>(_ value: T, id: UUID, table: String,
                                                   insert: () throws -> Void) throws {
        if let row = try db.query("SELECT data FROM \(table) WHERE id=?", [.text(id.uuidString)]).first {
            guard try db.decode(T.self, row[0]) == value else { throw History.Failure.conflict }
        } else { try insert() }
    }

    private func record(_ interval: History.Interval, revision: Int64) throws {
        if let row = try db.query("SELECT data FROM intervals WHERE id=?", [.text(interval.id.uuidString)]).first {
            guard try db.decode(History.Interval.self, row[0]) == interval else { throw History.Failure.conflict }
            return
        }
        guard var progress = try progress(interval.passID) else { throw History.Failure.invalid("missing pass") }
        let timeline = try timeline(interval.timelineID), anchor = try anchor(interval.anchorID)
        guard interval.sessionID == timeline.sessionID, anchor.timelineID == timeline.id,
              interval.source.lowerBound >= 0, interval.source.upperBound <= progress.pass.durationFrames,
              !interval.source.isEmpty, interval.ticks.lowerBound >= anchor.tick, !interval.ticks.isEmpty else {
            throw History.Failure.invalid("interval")
        }
        guard try db.query("SELECT id FROM anchors WHERE timeline=? AND tick<=? ORDER BY tick DESC LIMIT 1", [
            .text(timeline.id.uuidString), .integer(interval.ticks.lowerBound)]).first?.first?.text == anchor.id.uuidString else {
            throw History.Failure.invalid("stale anchor")
        }
        guard try db.query("SELECT id FROM intervals WHERE pass=? AND timeline=? AND hi>? LIMIT 1", [
            .text(interval.passID.uuidString), .text(timeline.id.uuidString), .integer(interval.ticks.lowerBound)]).isEmpty else {
            throw History.Failure.invalid("out of order interval")
        }
        if progress.lastTimelineID == timeline.id, let tick = progress.lastTick,
           interval.ticks.lowerBound < tick { throw History.Failure.invalid("unsplit interval") }
        try advance(&progress, timeline: timeline.id, tick: interval.ticks.upperBound)
        guard try db.query("SELECT id FROM anchors WHERE timeline=? AND tick>? AND tick<? LIMIT 1", [
            .text(timeline.id.uuidString), .integer(interval.ticks.lowerBound), .integer(interval.ticks.upperBound)]).isEmpty else {
            throw History.Failure.invalid("anchor boundary")
        }
        let duration = Double(interval.source.upperBound - interval.source.lowerBound) / progress.pass.sampleRate
        let tickDuration = Double(interval.ticks.upperBound - interval.ticks.lowerBound) / Double(timeline.ticksPerSecond)
        guard abs(duration - tickDuration) <= 1 / progress.pass.sampleRate + 1 / Double(timeline.ticksPerSecond) else {
            throw History.Failure.invalid("frame mapping")
        }
        let start = anchor.utc.addingTimeInterval(Double(interval.ticks.lowerBound - anchor.tick) / Double(timeline.ticksPerSecond))
        if let offset = History.qualificationOffset(source: interval.source, progress: progress) {
            let qualified = start.addingTimeInterval(Double(offset) / progress.pass.sampleRate)
            try db.query("INSERT INTO qualifications VALUES(?, ?)", [.text(interval.passID.uuidString), .real(qualified.timeIntervalSince1970)])
            progress.qualifiedAt = qualified
        }
        progress.ranges = History.union(progress.ranges + [interval.source])
        progress.lastFrame = interval.source.upperBound
        progress.revision = revision
        try db.query("UPDATE passes SET data=? WHERE id=?", [try db.encode(progress), .text(interval.passID.uuidString)])
        try db.query("INSERT INTO intervals VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)", [
            .text(interval.id.uuidString), .text(interval.passID.uuidString), .text(timeline.id.uuidString),
            .text(anchor.id.uuidString), .integer(interval.ticks.lowerBound), .integer(interval.ticks.upperBound),
            .real(start.timeIntervalSince1970), .real(start.timeIntervalSince1970 + tickDuration), try db.encode(interval)])
    }

    private func record(_ event: History.Event, revision: Int64) throws {
        if let row = try db.query("SELECT data FROM events WHERE id=?", [.text(event.id.uuidString)]).first {
            guard try db.decode(History.Event.self, row[0]) == event else { throw History.Failure.conflict }
            return
        }
        guard var progress = try progress(event.passID) else { throw History.Failure.invalid("missing pass") }
        let timeline = try timeline(event.timelineID), anchor = try anchor(event.anchorID)
        let last = try db.query("SELECT max(sequence) FROM events WHERE session=?", [.text(event.sessionID.uuidString)])[0][0]
        guard event.sessionID == timeline.sessionID, anchor.timelineID == timeline.id,
              event.sequence >= 0, event.tick >= anchor.tick, event.frame >= 0,
              event.frame <= progress.pass.durationFrames else { throw History.Failure.invalid("event") }
        guard try db.query("SELECT id FROM anchors WHERE timeline=? AND tick<=? ORDER BY tick DESC LIMIT 1", [
            .text(timeline.id.uuidString), .integer(event.tick)]).first?.first?.text == anchor.id.uuidString else {
            throw History.Failure.invalid("stale anchor")
        }
        if case .null = last {} else { guard event.sequence > last.integer else { throw History.Failure.conflict } }
        try advance(&progress, timeline: timeline.id, tick: event.tick)
        try db.query("INSERT INTO events VALUES(?, ?, ?, ?, ?)", [.text(event.id.uuidString),
            .text(event.sessionID.uuidString), .integer(event.sequence), .text(event.passID.uuidString), try db.encode(event)])
        progress.lastKind = event.kind
        progress.lastFrame = event.frame
        progress.revision = revision
        try db.query("UPDATE passes SET data=? WHERE id=?", [try db.encode(progress), .text(event.passID.uuidString)])
    }

    private func transaction(fault: CommitFault, _ body: () throws -> Void) throws {
        try db.query("BEGIN IMMEDIATE")
        do {
            try body()
            if fault == .beforeCommit { throw History.Failure.injected }
            try db.query("COMMIT")
        } catch {
            _ = try? db.query("ROLLBACK")
            throw error
        }
        // Emulates a lost acknowledgement, not a failed commit. Retry must discover it.
        if fault == .afterCommit { throw History.Failure.injected }
    }

    private static let deletionTable = "CREATE TABLE media_deletions(track TEXT PRIMARY KEY, operation TEXT NOT NULL UNIQUE, stage INTEGER NOT NULL CHECK(stage BETWEEN 0 AND 6), data BLOB NOT NULL)"

    private static let schema = """
        BEGIN IMMEDIATE;
        CREATE TABLE meta(id INTEGER PRIMARY KEY CHECK(id=1), library TEXT NOT NULL, migration TEXT, coverage REAL, revision INTEGER NOT NULL, activeTimeline TEXT);
        CREATE TABLE baseline(track TEXT PRIMARY KEY, count INTEGER NOT NULL CHECK(count>=0), last REAL NOT NULL);
        CREATE TABLE deleted(id TEXT PRIMARY KEY);
        CREATE TABLE passes(id TEXT PRIMARY KEY, track TEXT NOT NULL, data BLOB NOT NULL);
        CREATE INDEX passTrack ON passes(track);
        CREATE TABLE timelines(id TEXT PRIMARY KEY, session TEXT NOT NULL, data BLOB NOT NULL, closed INTEGER NOT NULL);
        CREATE TABLE anchors(id TEXT PRIMARY KEY, timeline TEXT NOT NULL REFERENCES timelines(id), tick INTEGER NOT NULL, data BLOB NOT NULL, UNIQUE(timeline,tick));
        CREATE TABLE intervals(id TEXT PRIMARY KEY, pass TEXT NOT NULL REFERENCES passes(id) ON DELETE CASCADE, timeline TEXT NOT NULL REFERENCES timelines(id), anchor TEXT NOT NULL REFERENCES anchors(id), lo INTEGER NOT NULL, hi INTEGER NOT NULL, utcStart REAL NOT NULL, utcEnd REAL NOT NULL, data BLOB NOT NULL);
        CREATE INDEX intervalTimeline ON intervals(timeline,lo);
        CREATE INDEX intervalPass ON intervals(pass);
        CREATE INDEX intervalUTC ON intervals(utcStart,utcEnd);
        CREATE TABLE events(id TEXT PRIMARY KEY, session TEXT NOT NULL, sequence INTEGER NOT NULL, pass TEXT NOT NULL REFERENCES passes(id) ON DELETE CASCADE, data BLOB NOT NULL, UNIQUE(session,sequence));
        CREATE TABLE qualifications(pass TEXT PRIMARY KEY REFERENCES passes(id) ON DELETE CASCADE, at REAL NOT NULL);
        CREATE TABLE batches(id TEXT PRIMARY KEY, revision INTEGER NOT NULL, fingerprint BLOB NOT NULL);
        CREATE TABLE gaps(id TEXT PRIMARY KEY, data BLOB NOT NULL);
        \(deletionTable);
        PRAGMA user_version=2;
        COMMIT;
        """
}
