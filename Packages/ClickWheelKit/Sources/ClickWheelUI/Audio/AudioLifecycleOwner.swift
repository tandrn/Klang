#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import Foundation

/// One owner per library root mediates
/// queue commands, decoding, confirmed history and deletion. The caller owns and joins the actual callback/engine host.
@MainActor
final class AudioLifecycleOwner {
    enum Failure: Error { case busy, closed, historyPending, startup, blocked }
    typealias StopGraph = @MainActor () throws -> Bool
    let coordinator: DecoderRefillCoordinator
    let media: StagedMediaDeletion
    private let recorder: HistoryRecorder
    private let store: HistoryStore
    private let stopGraph: StopGraph
    private var tracks: [String: Track]
    private let utc: Date
    private let epoch: UInt64
    private let restored: ConfirmedHistoryDelivery.Restored?
    private var history: ConfirmedHistoryDelivery?
    private var opened = false
    private var pumping = false
    private var draining = false
    private var removing = false
    private var stopping = false
    private var closing = false
    private var blocked: Set<String> = []
    private(set) var gaps: [String] = []
    private(set) var starvationFrames: UInt64 = 0
    private(set) var internalStarvationFrames: UInt64 = 0
    private(set) var terminalDrained = false
    var applied: ConfirmedHistoryDelivery.Cursor? { try? history?.applied }
    var durable: ConfirmedHistoryDelivery.Durable? { history?.durable }
    var stagedCheckpoints: Int { history?.stagedCheckpoints ?? 0 }

    init(bridge: OpaquePointer, epoch: UInt64 = 1, maximumFrames: UInt32 = 257, queue: PlayQueue,
         context: RealtimeQueueOwner.Reducer.Context, tracks: [Track], root: URL,
         store: HistoryStore, utc: Date, recorderCapacity: Int = 8, attemptsPerDrain: Int = 3,
         restored: ConfirmedHistoryDelivery.Restored? = nil,
         decoderCheck: @escaping PreparedPass.CancellationCheck = { _ in try Task.checkCancellation() },
         beforeReply: (@Sendable (RefillDecoder.Step) async -> Void)? = nil,
         removeSettings: @escaping StagedMediaDeletion.Action, stopGraph: @escaping StopGraph) throws {
        self.store = store; self.stopGraph = stopGraph; self.utc = utc; self.epoch = epoch; self.restored = restored
        self.tracks = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let media = try StagedMediaDeletion(root: root, store: store, removeSettings: removeSettings)
        self.media = media
        recorder = HistoryRecorder(store: store, capacity: recorderCapacity, attemptsPerDrain: attemptsPerDrain)
        let decoder = RefillDecoder(media: media, check: decoderCheck, beforeReply: beforeReply)
        coordinator = try DecoderRefillCoordinator(bridge: bridge, epoch: epoch, maximumFrames: maximumFrames, queue: queue, context: context,
            tracks: tracks, root: root, outputAnchor: utc, decoder: decoder, restoredPass: restored?.checkpoint)
        coordinator.opened = { [weak self] token, trackID, domain, frame in
            guard let self, let track = self.tracks[trackID], !self.blocked.contains(trackID) else { throw Failure.blocked }
            let metadata = History.Track(id: track.id, title: track.title, artist: track.artist, album: track.album)
            if let history = self.history {
                try history.registerIfNeeded(.init(token: token, domain: domain, track: metadata, frame: frame))
            } else {
                guard token == 1 else { throw Failure.startup }
                self.history = try ConfirmedHistoryDelivery(recorder: self.recorder, epoch: self.epoch,
                    initial: .init(token: token, domain: domain, track: metadata, frame: self.restored?.checkpoint.frame ?? frame),
                    utc: self.utc, restored: self.restored)
            }
        }
        coordinator.published = { [weak self] command, edit in
            guard let history = self?.history else { throw Failure.startup }
            let kind: History.Kind?
            var seek: Int64?
            switch edit {
            case .pause: kind = .paused
            case .seek(let frame): kind = .seeked; seek = frame
            case .resume: kind = .resumed
            case .finishCurrent: kind = .completed
            default: kind = nil
            }
            try history.expect(command, kind: kind, seekFrame: seek)
        }
        coordinator.confirmedReceipt = { [weak self] receipt in
            guard let history = self?.history else { throw Failure.startup }
            let events = withUnsafePointer(to: receipt.events) { pointer in
                pointer.withMemoryRebound(to: KlangFenceEvent.self, capacity: Int(KlangRealtimeMaximumEvents)) {
                    Array(UnsafeBufferPointer(start: $0, count: Int(receipt.eventCount)))
                }
            }
            for event in events {
                if event.kind == 3 && event.status == 2 {
                    self?.starvationFrames += UInt64(event.frames)
                    if let self, self.gaps.count < 12 {
                        self.gaps.append("\(event.outputFrame)+\(event.frames)")
                    }
                } else if event.kind == 1 || event.kind == 2 {
                    self?.internalStarvationFrames = self?.starvationFrames ?? 0
                }
            }
            // Numeric and queue owners have validated the entire same receipt.
            // This is the last synchronous validator before all three commit.
            #if KLANG_LIFECYCLE_NEGATIVE_RECEIPT
            _ = events; _ = history
            #else
            try history.enqueue(.init(epoch: receipt.epoch, sampleRate: 48_000,
                output: receipt.start..<(receipt.start + Int64(receipt.frames)), events: events))
            #endif
        }
    }

    /// No hashing, reads or render admission before durable deletion recovery.
    @discardableResult
    func open() async throws -> [MediaDeletionIntent] {
        guard !opened, !pumping, !removing else { throw Failure.busy }
        removing = true
        defer { removing = false }
        let pending = try await media.open()
        blocked = Set(pending.map { $0.trackID })
        if let restored {
            guard let id = coordinator.snapshot.context.currentID, let track = tracks[id], !blocked.contains(id),
                  let actual = try await ConfirmedHistoryDelivery.restore(store: store, domain: restored.checkpoint.domain,
                    track: .init(id: id, title: track.title, artist: track.artist, album: track.album)),
                  actual.checkpoint == restored.checkpoint, actual.revision == restored.revision,
                  actual.lastKind == restored.lastKind else { throw Failure.startup }
        }
        opened = true
        return pending
    }

    func admitAdditions(_ queue: PlayQueue, lookup: [String: Track]) throws {
        for id in queue.order where tracks[id] == nil {
            guard !blocked.contains(id), let track = lookup[id], track.id == id else { throw Failure.blocked }
            tracks[id] = track
            coordinator.admit(track)
        }
    }

    func request(_ edit: RealtimeQueueOwner.Edit, at frame: Int64? = nil, resume: Bool = true) throws {
        guard opened, !stopping else { throw Failure.closed }
        guard !removing, !draining else { throw Failure.busy }
        // First open establishes the immutable history/media domain. Reject early
        // control synchronously, before it can publish an unregistrable command.
        guard history != nil else { throw Failure.startup }
        switch edit {
        case .playNext(let id): guard !blocked.contains(id) else { throw Failure.blocked }
        case .source(let queue), .configure(let queue, _, _, _): guard blocked.isDisjoint(with: queue.order) else { throw Failure.blocked }
        case .shuffle(_, let tracks): guard blocked.isDisjoint(with: tracks.map { $0.id }) else { throw Failure.blocked }
        default: break
        }
        try coordinator.request(edit, at: frame, resume: resume)
    }

    func pump(fault: HistoryStore.CommitFault = .none) async throws {
        guard opened, !stopping else { throw Failure.closed }
        guard !pumping, !removing, !draining else { throw Failure.busy }
        pumping = true
        defer { pumping = false }
        do { try await coordinator.pump() }
        catch {
            if !removing { try await close(fault: fault, failed: true) }
            throw error
        }
        guard !removing, !stopping else { return }
        pumping = false
        try await service(fault: fault)
    }

    /// Service is explicit and finite. Render/callback code never awaits SQLite.
    func service(now: ContinuousClock.Instant = .now, fault: HistoryStore.CommitFault = .none) async throws {
        guard opened, !pumping, !draining, !removing, !closing else { throw Failure.busy }
        coordinator.service(now: now)
        if coordinator.phase == .stopping { try await close(fault: fault, failed: true); return }
        draining = true
        defer { draining = false }
        if let history { _ = try await history.drain(fault: fault) }
    }

    /// Deleting any queue/current/prepared participant closes this isolated epoch.
    /// A new owner can explicitly choose surviving media; no implicit restart.
    @discardableResult
    func remove(_ trackID: String, fault: StagedMediaDeletion.Fault = .none,
                historyFault: HistoryStore.CommitFault = .none) async throws -> StagedMediaDeletion.Report {
        guard opened, !removing, !draining, !closing else { throw Failure.busy }
        try MediaDeletionIntent.validate(trackID: trackID)
        guard blocked.contains(trackID) || blocked.count < 32 else { throw Failure.busy }
        removing = true
        blocked.insert(trackID) // Synchronous admission fence, before SQLite awaits.
        defer { removing = false }
        let report = try await media.remove(trackID, fence: { [self] id in
            try await self.fenceDeletion(id, historyFault: historyFault)
        }, fault: fault)
        if report.intent == nil || report.completed { blocked.remove(trackID) }
        return report
    }

    private func fenceDeletion(_ trackID: String, historyFault: HistoryStore.CommitFault) async throws {
        // Keep the immutable queue closure blocked even after a previous attempt
        // stopped the graph, so explicit retry must resolve the same terminal ID.
        let snapshot = coordinator.snapshot
        if snapshot.context.currentID == trackID || snapshot.queue.order.contains(trackID) {
            try await close(fault: historyFault)
            guard terminalDrained else { throw Failure.historyPending }
        }
    }

    func close(fault: HistoryStore.CommitFault = .none, failed: Bool = false) async throws {
        guard !draining, !closing else { throw Failure.busy }
        closing = true
        defer { closing = false }
        stopping = true
        if coordinator.phase != .stopped {
            // Join the hardware callbacks before closing the render admission gate.
            // Otherwise a final RemoteIO callback can hit STOP and return -50.
            try coordinator.holdOutput?()
            coordinator.stop(reason: failed ? "lifecycle render failure" : "lifecycle close")
            let stopped = try stopGraph()
            try await coordinator.confirmGraphStopped(stopped)
        }
        if let history {
            let cursor = try history.applied
            let kind: History.Kind = failed ? .failed :
                (cursor.checkpoint.frame == cursor.checkpoint.domain.frameCount ? .completed : .interrupted)
            try history.seal(kind)
            draining = true
            defer { draining = false }
            terminalDrained = try await history.drain(fault: fault)
            #if KLANG_LIFECYCLE_NEGATIVE_TERMINAL
            terminalDrained = true
            #endif
        } else { terminalDrained = true } // No media ever admitted, no heard tail.
    }
}
#endif
