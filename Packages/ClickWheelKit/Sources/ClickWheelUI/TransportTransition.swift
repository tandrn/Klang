import Foundation

/// A control-side transition reducer. Its single owner serializes commands and render
/// receipts before publishing UI snapshots. Queue must have value semantics (PlayQueue
/// does); this reducer performs no audio work and must not run in a realtime callback.
struct TransportTransition<Queue> {
    enum RepeatMode: Equatable { case off, all, one }
    enum SleepPolicy: Equatable { case off, endOfTrack, deadline(Date) }
    enum Advance: Equatable { case automatic, next, previous }
    enum Phase { case preparing, ready, scheduled, invalidated }

    struct Generations: Equatable {
        var transport = UUID()
        var queue = UUID()
        var library = UUID()
    }

    struct Context: Equatable {
        var generations = Generations()
        var currentID: String?
        var playing = true
        var shuffle = false
        var repeatMode = RepeatMode.off
        var sleep = SleepPolicy.off
    }

    struct Plan {
        let token: UUID
        let context: Context
        let advance: Advance
        let candidateID: String
        let proposedQueue: Queue
    }

    /// Issued only after decoder readiness and the final scheduling check. The renderer
    /// returns it at the candidate's first positive-gain frame, never at buffer consumption.
    struct RenderStart {
        let token: UUID
        let generations: Generations
        let candidateID: String
    }

    struct Snapshot {
        fileprivate let id: UUID
        let queue: Queue
        let context: Context
    }

    private(set) var queue: Queue
    private(set) var context: Context
    private(set) var plan: Plan?
    private(set) var phase: Phase?
    private var snapshotID = UUID()

    init(queue: Queue, context: Context) {
        self.queue = queue
        self.context = context
    }

    var snapshot: Snapshot { Snapshot(id: snapshotID, queue: queue, context: context) }

    /// Delayed UI delivery may only apply the owner's current snapshot.
    func isCurrent(_ snapshot: Snapshot) -> Bool { snapshot.id == snapshotID }

    /// All semantic edits (including pause/seek, source/order, settings, deletion, route
    /// reset) enter through here. Metadata-only changes remain outside this reducer.
    /// The returned token must also be cancelled in the renderer before more audio starts.
    @discardableResult
    mutating func replace(queue: Queue, context: Context) -> UUID? {
        let cancelled = cancel()
        self.queue = queue
        self.context = context
        self.context.generations.transport = UUID()
        snapshotID = UUID()
        return cancelled
    }

    /// Selection runs once on a copy, including any shuffle mutation. An unchanged
    /// preview returns the same plan even after it has been scheduled.
    /// A different advance requires explicit cancel and forwarding its token to the
    /// renderer first. Expiry invalidates a plan but retains its token for cancellation.
    mutating func prepare(advance: Advance = .automatic, at now: Date,
                          select: (inout Queue, Context, Advance) -> String?) -> Plan? {
        guard permits(advance, at: now) else {
            if plan != nil { phase = .invalidated }
            return nil
        }
        if let plan { return plan.advance == advance && phase != .invalidated ? plan : nil }
        var proposed = queue
        guard let candidate = select(&proposed, context, advance) else { return nil }
        let next = Plan(token: UUID(), context: context, advance: advance,
                        candidateID: candidate, proposedQueue: proposed)
        plan = next
        phase = .preparing
        return next
    }

    /// A failed decoder uses cancel(token:); an old completion cannot cancel a new plan.
    @discardableResult
    mutating func ready(token: UUID) -> Bool {
        guard plan?.token == token, phase == .preparing else { return false }
        phase = .ready
        return true
    }

    mutating func schedule(token: UUID, at now: Date) -> RenderStart? {
        guard let plan, plan.token == token, phase == .ready else { return nil }
        guard plan.context == context, permits(plan.advance, at: now) else {
            phase = .invalidated
            return nil
        }
        phase = .scheduled
        return RenderStart(token: plan.token, generations: plan.context.generations,
                           candidateID: plan.candidateID)
    }

    /// Called by the serialized owner when rendering crosses the boundary, before its
    /// next command. Audio preparation/consumption alone cannot commit a transition.
    /// The real adapter must process cancellation/deadlines before rendering that frame.
    mutating func commit(_ start: RenderStart, at now: Date) -> Snapshot? {
        guard let plan, phase == .scheduled, plan.token == start.token,
              plan.candidateID == start.candidateID,
              plan.context.generations == start.generations else { return nil }
        guard plan.context == context, permits(plan.advance, at: now) else {
            phase = .invalidated
            return nil
        }
        queue = plan.proposedQueue
        context.currentID = plan.candidateID
        context.playing = true
        context.generations.transport = UUID()
        context.generations.queue = UUID()
        snapshotID = UUID()
        cancel()
        return snapshot
    }

    /// Token-scoped cancellation is also used for decoder failure. Returning nil means
    /// the callback was obsolete; a later plan, if any, remains intact.
    @discardableResult
    mutating func cancel(token: UUID? = nil) -> UUID? {
        guard let plan, token == nil || token == plan.token else { return nil }
        self.plan = nil
        phase = nil
        return plan.token
    }

    private func permits(_ advance: Advance, at now: Date) -> Bool {
        if advance == .automatic {
            guard context.playing, context.currentID != nil, context.sleep != .endOfTrack else { return false }
        }
        if case .deadline(let deadline) = context.sleep { return now < deadline }
        return true
    }
}
