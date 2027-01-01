import Foundation
import Darwin

/// Opt-in lifecycle for the new audio path. The existing app does not construct
/// this actor. One owner per library root must mediate all reads/imports/mutations.
actor StagedMediaDeletion {
    typealias Stage = MediaDeletionIntent.Stage
    typealias Action = @Sendable (String) async throws -> Void
    enum Point: String, Sendable, CaseIterable { case intent, fence, rename, history, settings, unlink, complete }
    enum Fault: Sendable {
        case none, before(Point), after(Point), beforeCommit(Stage), afterCommit(Stage)
        func hit(_ point: Point, after: Bool = false) throws {
            switch self {
            case .before(let p) where p == point && !after: throw History.Failure.injected
            case .after(let p) where p == point && after: throw History.Failure.injected
            default: break
            }
        }
        func commit(_ stage: Stage) -> HistoryStore.CommitFault {
            switch self {
            case .beforeCommit(let s) where s == stage: .beforeCommit
            case .afterCommit(let s) where s == stage: .afterCommit
            default: .none
            }
        }
    }
    struct Report: Sendable {
        let trackID: String
        let intent: MediaDeletionIntent?
        let completed: Bool
        let notice: String?
    }

    let root: URL
    private let store: HistoryStore
    private let removeSettings: Action
    private var ready = false
    private var busy = false
    private var blocked: Set<String> = []
    private var leases: [UUID: MediaReadPermit] = [:]

    init(root: URL, store: HistoryStore, removeSettings: @escaping Action) throws {
        guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw History.Failure.invalid("symlink library root")
        }
        self.root = root.resolvingSymlinksInPath().standardizedFileURL
        self.store = store; self.removeSettings = removeSettings
        try Self.directory(self.root)
        let staging = self.root.appending(path: ".deletions", directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: staging.path) {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
            try Self.sync(self.root)
        }
        try Self.directory(staging)
    }

    /// Must precede any new read admission after launch. A pending operation is
    /// hidden/revoked until explicit resume succeeds, even when its media is live.
    func open() async throws -> [MediaDeletionIntent] {
        guard !busy, leases.isEmpty else { throw History.Failure.invalid("lifecycle busy") }
        ready = false; busy = true
        defer { busy = false }
        let pending = try await store.pendingDeletions()
        blocked = Set(pending.map { $0.trackID })
        ready = true
        return pending
    }

    func acquire(_ trackID: String) async throws -> MediaReadPermit {
        try MediaDeletionIntent.validate(trackID: trackID)
        guard ready, !blocked.contains(trackID), leases.count < 16 else { throw History.Failure.invalid("media admission") }
        let intent = try await store.deletion(trackID)
        // Recheck after await: remove() blocks admission before its first await.
        guard ready, intent == nil, !blocked.contains(trackID), leases.count < 16 else { throw History.Failure.deletedTrack }
        try Self.directory(root.appending(path: trackID, directoryHint: .isDirectory))
        let permit = MediaReadPermit.registered(trackID: trackID)
        leases[permit.id] = permit
        return permit
    }

    /// Call only after stopping supply and dropping decoder/file/borrowed buffers.
    /// Revocation does not pretend those resources have already been released.
    func release(_ permit: MediaReadPermit) { leases.removeValue(forKey: permit.id) }
    var liveLeases: Int { leases.count }

    /// fence must stop queued/current/prepared supply for this track, obtain an
    /// applied confirmed render ACK (or stop a failed graph), and drain its terminal
    /// history successfully. It must be idempotent across an unknown reply/restart.
    func remove(_ trackID: String, fence: @escaping Action, fault: Fault = .none) async throws -> Report {
        try MediaDeletionIntent.validate(trackID: trackID)
        guard ready, !busy else { throw History.Failure.invalid("lifecycle busy") }
        guard blocked.contains(trackID) || blocked.count < 32 else { throw History.Failure.invalid("deletion capacity") }
        busy = true; blocked.insert(trackID)
        defer { busy = false }
        do {
            try fault.hit(.intent)
            var intent = try await store.beginDeletion(trackID: trackID, fault: fault.commit(.requested))
            try fault.hit(.intent, after: true)
            if intent.stage == .requested {
                for permit in leases.values where permit.trackID == trackID { permit.revoke() }
                try fault.hit(.fence)
                try await fence(trackID)
                try fault.hit(.fence, after: true)
                guard !leases.values.contains(where: { $0.trackID == trackID }) else {
                    return Report(trackID: trackID, intent: intent, completed: false, notice: "Ожидается закрытие reader/scan leases.")
                }
                intent = try await store.advanceDeletion(intent, to: .fenced, fault: fault.commit(.fenced))
            }
            if intent.stage == .fenced {
                try fault.hit(.rename)
                try stageMedia(intent)
                try fault.hit(.rename, after: true)
                intent = try await store.advanceDeletion(intent, to: .staged, fault: fault.commit(.staged))
            }
            if intent.stage == .staged {
                try fault.hit(.history)
                intent = try await store.advanceDeletion(intent, to: .historyDeleted, fault: fault.commit(.historyDeleted))
                try fault.hit(.history, after: true)
            }
            if intent.stage == .historyDeleted {
                try fault.hit(.settings)
                try await removeSettings(trackID)
                try fault.hit(.settings, after: true)
                intent = try await store.advanceDeletion(intent, to: .settingsRemoved, fault: fault.commit(.settingsRemoved))
            }
            if intent.stage == .settingsRemoved {
                try fault.hit(.unlink)
                try unlinkMedia(intent)
                try fault.hit(.unlink, after: true)
                intent = try await store.advanceDeletion(intent, to: .filesRemoved, fault: fault.commit(.filesRemoved))
            }
            if intent.stage == .filesRemoved {
                try fault.hit(.complete)
                try verifyAbsent(intent)
                intent = try await store.advanceDeletion(intent, to: .complete, fault: fault.commit(.complete))
                try fault.hit(.complete, after: true)
            }
            try verifyAbsent(intent)
            blocked.remove(trackID) // Completed admission is guarded by SQLite, not an ever-growing RAM set.
            return Report(trackID: trackID, intent: intent, completed: true, notice: nil)
        } catch {
            // Preserve the durable stage even when a commit's reply was lost.
            // A successful readback is diagnostic; only a subsequent verified run
            // reports completion. No automatic retry loop or fallback deletion.
            var intent: MediaDeletionIntent?
            // A confirmed missing row means the request never became durable.
            // If readback itself fails, keep the bounded block until recovery.
            do {
                intent = try await store.deletion(trackID)
                if intent == nil { blocked.remove(trackID) }
            } catch {}
            return Report(trackID: trackID, intent: intent, completed: false,
                          notice: "Удаление не завершено: " + String(describing: error))
        }
    }

    private func paths(_ intent: MediaDeletionIntent) throws -> (live: URL, staged: URL) {
        try MediaDeletionIntent.validate(trackID: intent.trackID)
        try Self.directory(root)
        let staging = root.appending(path: ".deletions", directoryHint: .isDirectory)
        try Self.directory(staging)
        return (root.appending(path: intent.trackID, directoryHint: .isDirectory),
                staging.appending(path: intent.id.uuidString + ".payload", directoryHint: .isDirectory))
    }

    private func stageMedia(_ intent: MediaDeletionIntent) throws {
        let paths = try paths(intent)
        let live = try Self.presentDirectory(paths.live), staged = try Self.presentDirectory(paths.staged)
        guard !(live && staged) else { throw History.Failure.conflict }
        if live { try FileManager.default.moveItem(at: paths.live, to: paths.staged) }
        // Missing media is a recoverable orphan-history removal. Never overwrite a
        // destination or interpret an unrelated staging artifact as this operation.
        try Self.sync(root); try Self.sync(paths.staged.deletingLastPathComponent())
    }

    private func unlinkMedia(_ intent: MediaDeletionIntent) throws {
        let paths = try paths(intent)
        guard try !Self.presentDirectory(paths.live) else { throw History.Failure.conflict }
        if try Self.presentDirectory(paths.staged) { try FileManager.default.removeItem(at: paths.staged) }
        try Self.sync(paths.staged.deletingLastPathComponent())
    }

    private func verifyAbsent(_ intent: MediaDeletionIntent) throws {
        let paths = try paths(intent)
        guard try !Self.presentDirectory(paths.live), try !Self.presentDirectory(paths.staged) else { throw History.Failure.conflict }
    }

    private static func presentDirectory(_ url: URL) throws -> Bool {
        // lstat-like resource lookup also detects dangling symbolic links.
        do {
            let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            guard values.isSymbolicLink != true, values.isDirectory == true,
                  url.resolvingSymlinksInPath().standardizedFileURL.path == url.standardizedFileURL.path else {
                throw History.Failure.invalid("media directory")
            }
            return true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile { return false }
    }

    private static func directory(_ url: URL) throws {
        guard try presentDirectory(url) else { throw History.Failure.invalid("missing media directory") }
    }

    private static func sync(_ url: URL) throws {
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { Darwin.close(descriptor) }
        guard fsync(descriptor) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
