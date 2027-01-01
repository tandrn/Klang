#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import Foundation

/// One MainActor owns the complete PlayQueue value, reducer and numeric transport.
@MainActor
final class RealtimeQueueOwner {
    typealias Reducer = TransportTransition<PlayQueue>
    enum Failure: Error { case busy, closed, invalid, receipt }
    enum Edit {
        case pause, seek(Int64), resume
        case configure(PlayQueue, Bool, Reducer.RepeatMode, Bool)
        case advance(Reducer.Advance)
        case playNext(String), move(Int, Int), source(PlayQueue)
        case shuffle(Bool, [Track]), repeatMode(Reducer.RepeatMode)
        case sleepEnd(Bool), sleepDeadline(Date), finishCurrent
    }
    private struct Proposal {
        let start: Reducer.RenderStart
        let numericToken: UInt64
    }
    private enum Operation { case arm, edit(Edit) }
    private struct Pending { let id: UInt64; let operation: Operation }
    struct TransportView {
        let snapshot: RealtimeTransportOwner.Snapshot
        let phase: RealtimeTransportOwner.Phase
        let retries: Int
        let boundaryCommits: Int
        let appliedOperation: UInt64?
        let appliedFrame: Int64?
    }
    private let numeric: RealtimeTransportOwner
    var confirmedReceipt: ((KlangRealtimeReceipt) throws -> Void)?
    var published: ((KlangFenceCommand, Edit?) throws -> Void)?
    private var publishingEdit: Edit?
    var transport: TransportView {
        TransportView(snapshot: numeric.snapshot, phase: numeric.phase,
                      retries: numeric.retries, boundaryCommits: numeric.boundaryCommits,
                      appliedOperation: numeric.appliedOperation, appliedFrame: numeric.appliedFrame)
    }
    private(set) var reducer: Reducer
    private var proposal: Proposal?
    private var pending: Pending?
    private var nextToken: UInt64 = 2
    private var deferredAdvance: Reducer.Advance?
    let outputAnchor: Date
    let rate: Double
    var busy: Bool { pending != nil || numeric.pending }
    var snapshot: Reducer.Snapshot { reducer.snapshot }

    init(bridge: OpaquePointer, epoch: UInt64, maximumFrames: UInt32, queue: PlayQueue,
         context: Reducer.Context, outputAnchor: Date, rate: Double = 48_000,
         startingSequence: UInt64 = 1) throws {
        guard rate.isFinite, rate >= 8000, rate <= 192000, context.playing,
              context.currentID != nil, outputAnchor.timeIntervalSince1970.isFinite else { throw Failure.invalid }
        // A restored wall-clock deadline is never silently treated as an installed
        // render fence. The caller must explicitly reserve it in the new epoch.
        if case .deadline = context.sleep { throw Failure.invalid }
        numeric = try RealtimeTransportOwner(bridge: bridge, epoch: epoch, maximumFrames: maximumFrames, startingSequence: startingSequence)
        reducer = Reducer(queue: queue, context: context)
        self.outputAnchor = outputAnchor; self.rate = rate
        numeric.published = { [weak self] command, _ in
            guard let self else { throw Failure.closed }
            var edit = self.publishingEdit
            if edit == nil, let pending = self.pending, case .edit(let value) = pending.operation { edit = value }
            try self.published?(command, edit)
        }
    }

    func date(at frame: Int64) -> Date { outputAnchor.addingTimeInterval(Double(frame) / rate) }

    private func admission() throws {
        guard numeric.phase == .running else { throw Failure.closed }
        guard !busy else { throw Failure.busy }
    }

    /// Always drain confirmed render order before interpreting a new command.
    /// Selection uses the actual production overload, once on the full queue copy.
    func prepare(_ advance: Reducer.Advance = .automatic) throws -> Reducer.Plan? {
        service()
        try admission()
        guard deferredAdvance == nil else { throw Failure.busy }
        return reducer.prepare(advance: advance, at: date(at: numeric.snapshot.output))
    }

    @discardableResult
    func ready(token: UUID, at frame: Int64? = nil) throws -> UInt64 {
        service()
        try admission()
        guard reducer.context.playing, proposal == nil, nextToken < .max else { throw Failure.invalid }
        var next = reducer
        let horizon = max(numeric.snapshot.output, KlangRealtimeAdmissionEnd(numeric.bridge))
        guard horizon <= Int64.max - Int64(numeric.maximumFrames) else { throw Failure.invalid }
        let fence = frame ?? horizon + Int64(numeric.maximumFrames)
        guard next.ready(token: token), let start = next.schedule(token: token, at: date(at: fence)) else { throw Failure.invalid }
        let numericToken = nextToken
        let id = try numeric.request(.arm(numericToken), at: frame)
        nextToken += 1 // Never reuse even a subsequently cancelled pass token.
        reducer = next; proposal = Proposal(start: start, numericToken: numericToken)
        pending = Pending(id: id, operation: .arm)
        #if KLANG_QUEUE_NEGATIVE_EARLY_COMMIT
        _ = reducer.commit(start, at: date(at: fence))
        #endif
        return numericToken
    }

    /// Token-scoped decoder failure before scheduling cannot cancel a newer plan.
    @discardableResult
    func decoderFailed(_ token: UUID) throws -> Bool {
        service()
        try admission()
        guard proposal == nil else { throw Failure.invalid }
        return reducer.cancel(token: token) != nil
    }

    /// Edits are intents, not precomputed queue snapshots: an earlier boundary in
    /// the same receipt must commit first, and the edit acts on that actual current.
    /// Invalidation leaves the renderer paused; PCM refill + explicit resume follow.
    @discardableResult
    func request(_ edit: Edit, at frame: Int64? = nil) throws -> UInt64 {
        service()
        try admission()
        let action: RealtimeTransportOwner.Action
        var fence = frame
        var ackTimeout: Duration?
        switch edit {
        case .advance(.automatic): throw Failure.invalid
        case .resume: action = .resume
        case .seek(let source): guard source >= 0 else { throw Failure.invalid }; action = .seek(source)
        case .sleepDeadline(let deadline):
            let coordinate = deadline.timeIntervalSince(outputAnchor) * rate
            guard coordinate.isFinite, coordinate >= 0, coordinate < Double(Int64.max) else { throw Failure.invalid }
            let stop = Int64(coordinate.rounded(.down))
            guard stop >= max(numeric.snapshot.output, KlangRealtimeAdmissionEnd(numeric.bridge)), frame == nil else { throw Failure.invalid }
            let remaining = Double(stop - numeric.snapshot.output) / rate
            guard remaining <= 86_400 else { throw Failure.invalid }
            ackTimeout = .seconds(remaining + 1)
            action = .pause; fence = stop
        default: action = .pause
        }
        #if KLANG_QUEUE_NEGATIVE_SKIP_INVALIDATION
        _ = action
        let actual: RealtimeTransportOwner.Action = .resume
        #else
        let actual = action
        #endif
        publishingEdit = edit
        defer { publishingEdit = nil }
        let id = try numeric.request(actual, at: fence, ackTimeout: ackTimeout)
        pending = Pending(id: id, operation: .edit(edit))
        if case .sleepDeadline = edit, !numeric.commandPublished {
            // Exact deadline coordinates may not be moved by a Full retry.
            // Close admission synchronously before a held host is released.
            numeric.stop(reason: "deadline fence not published")
            throw Failure.closed
        }
        return id
    }

    func service(now: ContinuousClock.Instant = .now) {
        numeric.serviceWhole(now: now) { [self] receipt, changes, numeric in
            try accept(changes, numeric: numeric, receipt: receipt)
        }
    }

    private func accept(_ changes: [RealtimeTransportOwner.Confirmation],
                        numeric: RealtimeTransportOwner.Snapshot, receipt: KlangRealtimeReceipt) throws {
        var next = reducer
        var nextProposal = proposal
        var nextPending = pending
        var nextAdvance = deferredAdvance
        for change in changes {
            switch change.kind {
            case .boundary:
                guard let prepared = nextProposal, prepared.numericToken == change.snapshot.active,
                      next.commit(prepared.start, at: date(at: change.snapshot.output)) != nil else { throw Failure.receipt }
                nextProposal = nil
            case .late(let id):
                guard let operation = nextPending, operation.id == id else { throw Failure.receipt }
                if case .edit(.sleepDeadline) = operation.operation { throw Failure.receipt }
            case .applied(let id, _):
                guard let operation = nextPending, operation.id == id else { throw Failure.receipt }
                switch operation.operation {
                case .arm: break
                case .edit(let edit):
                    // Repeated resume must retain an already armed proposal.
                    if case .resume = edit, next.context.playing { break }
                    var queue = next.queue
                    var context = next.context
                    context.playing = change.snapshot.playing
                    let queuedAdvance = nextAdvance
                    nextAdvance = nil
                    switch edit {
                    case .advance(let advance):
                        guard advance != .automatic else { throw Failure.receipt }
                        nextAdvance = advance
                    case .playNext(let id):
                        guard let current = context.currentID else { throw Failure.receipt }
                        queue.playNext(id, after: current); context.generations.queue = UUID()
                    case .move(let from, let to):
                        guard let current = context.currentID else { throw Failure.receipt }
                        queue.move(from: from, to: to, current: current, settings: settings(context))
                        context.generations.queue = UUID()
                    case .configure(let replacement, let shuffled, let loop, let end):
                        queue = replacement
                        context.generations.queue = UUID()
                        context.shuffle = shuffled
                        context.repeatMode = loop
                        context.sleep = end ? .endOfTrack : .off
                    case .source(let replacement): queue = replacement; context.generations.queue = UUID()
                    case .shuffle(let enabled, let tracks):
                        queue.changeShuffle(tracks, current: context.currentID, shuffle: enabled)
                        context.shuffle = enabled; context.generations.queue = UUID()
                    case .repeatMode(let mode): context.repeatMode = mode
                    case .sleepEnd(let enabled): context.sleep = enabled ? .endOfTrack : .off
                    case .sleepDeadline(let deadline): context.sleep = .deadline(deadline)
                    case .resume:
                        #if KLANG_QUEUE_NEGATIVE_CLEAR_SLEEP
                        context.sleep = .off
                        #else
                        // A fulfilled deadline is one-shot; a pending end-of-track
                        // policy survives pause/seek/refill and manual skips.
                        if case .deadline = context.sleep { context.sleep = .off }
                        #endif
                    case .finishCurrent:
                        if context.sleep == .endOfTrack { context.sleep = .off }
                    case .pause, .seek: break
                    }
                    next.replace(queue: queue, context: context)
                    nextProposal = nil
                    // Manual selection follows invalidation and explicit Resume.
                    // Select once, from the current that won render ordering.
                    if case .resume = edit, let advance = queuedAdvance {
                        _ = next.prepare(advance: advance, at: date(at: change.snapshot.output))
                    }
                }
                nextPending = nil
            }
        }
        guard next.context.playing == numeric.playing else { throw Failure.receipt }
        // Last validator in the same synchronous transaction: no component has
        // published its value copy yet, and nothing below can reject the receipt.
        try confirmedReceipt?(receipt)
        reducer = next; proposal = nextProposal; pending = nextPending; deferredAdvance = nextAdvance
    }

    private func settings(_ context: Reducer.Context) -> LibrarySettings {
        var settings = LibrarySettings(); settings.shuffle = context.shuffle
        switch context.repeatMode {
        case .off: settings.loop = .off
        case .all: settings.loop = .all
        case .one: settings.loop = .one
        }
        return settings
    }

    func confirmGraphStopped(_ stopped: Bool) throws {
        try numeric.confirmGraphStoppedWhole(stopped) { [self] receipt, changes, numeric in
            try accept(changes, numeric: numeric, receipt: receipt)
        }
        var context = reducer.context; context.playing = false
        reducer.replace(queue: reducer.queue, context: context)
        proposal = nil; pending = nil; deferredAdvance = nil
    }

    func stop(reason: String) { numeric.stop(reason: reason) }
}
#endif
