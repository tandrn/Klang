#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import Foundation

/// Numeric transport owner for the isolated adapter. No production queue, media,
/// UI or SQLite is mutated here. A single in-flight intent bounds retry ordering.
@MainActor
final class RealtimeTransportOwner {
    enum Action: Equatable { case arm(UInt64), cancel(UInt64), pause, seek(Int64), resume }
    enum Phase: String { case running, stopping, stopped }
    enum Failure: Error { case busy, closed, invalid }
    struct Snapshot: Equatable {
        let epoch: UInt64
        var generation: UInt64 = 1
        var active: UInt64 = 1
        var incoming: UInt64?
        var playing = true
        var output: Int64 = 0
        var source: Int64 = 0
    }
    struct Confirmation {
        enum Kind {
            case applied(UInt64, Action)
            case late(UInt64)
            case boundary
        }
        let kind: Kind
        let snapshot: Snapshot
    }
    typealias ReceiptConsumer = ([Confirmation], Snapshot) throws -> Void
    typealias WholeReceiptConsumer = (KlangRealtimeReceipt, [Confirmation], Snapshot) throws -> Void
    var published: ((KlangFenceCommand, Action) throws -> Void)?
    private struct Intent {
        let id: UInt64
        let action: Action
        let started: ContinuousClock.Instant
        let timeout: Duration
        var attempts = 0
        var command: KlangFenceCommand?
    }
    let bridge: OpaquePointer
    let maximumFrames: UInt32
    private(set) var snapshot: Snapshot
    private(set) var phase = Phase.running
    private(set) var notice: String?
    private(set) var appliedOperation: UInt64?
    private(set) var appliedFrame: Int64?
    private(set) var retries = 0
    private(set) var boundaryCommits = 0
    private var nextOperation: UInt64 = 1
    private var nextSequence: UInt64 = 1
    private var intent: Intent?
    private let timeout: Duration
    private var incomingSource: Int64 = 0
    private var invalidateReceipts = false
    var pending: Bool { intent != nil }
    var commandPublished: Bool { intent?.command != nil }

    init(bridge: OpaquePointer, epoch: UInt64, maximumFrames: UInt32, timeout: Duration = .seconds(1),
         startingSequence: UInt64 = 1, initialSourceFrame: Int64 = 0) throws {
        guard epoch > 0, maximumFrames > 0, maximumFrames <= 1024, timeout > .zero,
              startingSequence > 0, initialSourceFrame >= 0 else { throw Failure.invalid }
        self.bridge = bridge; self.maximumFrames = maximumFrames; self.timeout = timeout
        nextSequence = startingSequence
        snapshot = Snapshot(epoch: epoch)
        snapshot.source = initialSourceFrame
    }

    /// A caller cannot stack dependent semantic operations before the first is
    /// confirmed. Busy is explicit, with no queue/reducer mutation.
    @discardableResult
    func request(_ action: Action, at frame: Int64? = nil,
                 now: ContinuousClock.Instant = .now, ackTimeout: Duration? = nil) throws -> UInt64 {
        guard phase == .running else { throw Failure.closed }
        guard intent == nil else { throw Failure.busy }
        guard ackTimeout.map({ $0 > .zero }) ?? true else { throw Failure.invalid }
        switch action {
        case .arm(let token): guard token > snapshot.active, snapshot.incoming == nil else { throw Failure.invalid }
        case .cancel(let token): guard token == snapshot.incoming else { throw Failure.invalid }
        case .seek(let frame): guard frame >= 0 else { throw Failure.invalid }
        default: break
        }
        guard nextOperation < .max else { throw Failure.invalid }
        let id = nextOperation; nextOperation += 1
        intent = Intent(id: id, action: action, started: now, timeout: ackTimeout ?? timeout)
        publish(at: frame)
        return id
    }

    private func publish(at requested: Int64? = nil) {
        guard phase == .running, var pending = intent, pending.command == nil else { return }
        guard pending.attempts < 3, nextSequence < .max, snapshot.generation < .max else {
            stop(reason: "command retry/sequence exhausted"); return
        }
        let horizon = max(snapshot.output, KlangRealtimeAdmissionEnd(bridge))
        guard horizon <= Int64.max - Int64(maximumFrames), requested.map({ $0 >= 0 }) ?? true else {
            stop(reason: "invalid command horizon"); return
        }
        let frame = requested ?? horizon + Int64(maximumFrames)
        let kind: UInt32
        let token: UInt64
        let successor: UInt64
        switch pending.action {
        case .arm(let value): kind = 1; token = value; successor = 0
        case .cancel(let value): kind = 2; token = value; successor = 0
        case .pause, .seek: kind = 3; token = 0; successor = snapshot.generation + 1
        case .resume: kind = 4; token = 0; successor = 0
        }
        let command = KlangFenceCommand(sequence: nextSequence, generation: snapshot.generation,
            successor: successor, token: token, effectiveFrame: frame, kind: kind)
        let result = KlangRealtimeSubmit(bridge, command)
        pending.attempts += 1
        if pending.attempts > 1 { retries += 1 }
        if result == 0 {
            pending.command = command; nextSequence += 1
            do { try published?(command, pending.action) }
            catch { stop(reason: "history command registration failed") }
        }
        intent = pending
        if result != 0 && result != 2 { stop(reason: "command publication rejected") }
        // Full means known unpublished. Keep the same sequence for the next
        // explicit service call; no busy loop and no transport mutation.
    }

    /// Each call drains at most the fixed receipt capacity and attempts at most
    /// one retry. Timeout means unknown application: stop, never blind replay.
    func service(now: ContinuousClock.Instant = .now, accepting: ReceiptConsumer? = nil) {
        serviceWhole(now: now) { _, confirmations, snapshot in
            try accepting?(confirmations, snapshot)
        }
    }

    /// Additive whole-receipt transaction; retain the prior numeric consumer API.
    func serviceWhole(now: ContinuousClock.Instant = .now, accepting: WholeReceiptConsumer? = nil) {
        guard phase != .stopped else { return }
        var receipt = KlangRealtimeReceipt()
        for _ in 0..<Int(KlangRealtimeMaximumReceipts) {
            guard KlangRealtimePop(bridge, &receipt) else { break }
            if invalidateReceipts { continue }
            do { try consume(receipt, accepting: accepting) }
            catch { invalidateReceipts = true; stop(reason: "invalid confirmed receipt") }
        }
        if KlangRealtimeFault(bridge) != 0 { stop(reason: "render epoch fault " + String(KlangRealtimeFault(bridge))) }
        if phase == .running, let intent, intent.started.duration(to: now) >= intent.timeout {
            stop(reason: "unknown command application: ACK timeout")
        }
        if phase == .running { publish() }
    }

    private func consume(_ receipt: KlangRealtimeReceipt, accepting: WholeReceiptConsumer?) throws {
        // Old epochs cannot alter the new owner's position, queue or history.
        guard receipt.epoch == snapshot.epoch else { return }
        if receipt.start + Int64(receipt.frames) <= snapshot.output { return }
        guard receipt.start == snapshot.output, receipt.frames > 0, receipt.frames <= maximumFrames,
              receipt.eventCount > 0, receipt.eventCount <= UInt32(KlangRealtimeMaximumEvents) else { throw Failure.invalid }
        // Validate in a value copy so a malformed tail cannot publish a prefix.
        var next = snapshot
        var nextIntent = intent
        var nextIncoming = incomingSource
        var committed = 0
        var applied: (UInt64, Int64)?
        var rejected = false
        var confirmations: [Confirmation] = []
        try withUnsafePointer(to: receipt.events) { pointer in
            try pointer.withMemoryRebound(to: KlangFenceEvent.self, capacity: Int(KlangRealtimeMaximumEvents)) { events in
                for index in 0..<Int(receipt.eventCount) {
                    let event = events[index]
                    guard event.epoch == next.epoch, event.outputFrame == next.output else { throw Failure.invalid }
                    switch event.kind {
                    case 5:
                        guard var pending = nextIntent, let command = pending.command,
                              event.sequence == command.sequence, event.requestedFrame == command.effectiveFrame,
                              event.relatedToken == command.token, event.token == next.active else { throw Failure.invalid }
                        if event.status == 3 { // Confirmed Late: known unapplied, safe to replan after this whole receipt.
                            guard event.generation == next.generation else { throw Failure.invalid }
                            pending.command = nil; nextIntent = pending
                            confirmations.append(Confirmation(kind: .late(pending.id), snapshot: next))
                        } else if event.status != 1 {
                            rejected = true
                        } else {
                            switch pending.action {
                            case .arm(let token): next.incoming = token; nextIncoming = 0
                            case .cancel: next.incoming = nil; nextIncoming = 0
                            case .pause, .seek:
                                guard event.generation == next.generation + 1 else { throw Failure.invalid }
                                next.generation = event.generation; next.playing = false; next.incoming = nil
                                if case .seek(let frame) = pending.action { next.source = frame }
                            case .resume: next.playing = true
                            }
                            guard event.generation == next.generation else { throw Failure.invalid }
                            confirmations.append(Confirmation(kind: .applied(pending.id, pending.action), snapshot: next))
                            applied = (pending.id, event.outputFrame); nextIntent = nil
                        }
                    case 4:
                        guard event.generation == next.generation, event.relatedToken == next.active,
                              event.token == next.incoming, event.sourceStart == UInt64(nextIncoming) else { throw Failure.invalid }
                        next.active = event.token; next.source = nextIncoming; next.incoming = nil; committed += 1
                        confirmations.append(Confirmation(kind: .boundary, snapshot: next))
                    case 1, 2:
                        guard event.generation == next.generation, next.playing else { throw Failure.invalid }
                        if event.token == next.active {
                            guard event.sourceStart == UInt64(next.source) else { throw Failure.invalid }
                            next.source += Int64(event.frames)
                        } else if event.token == next.incoming, event.kind == 2 {
                            guard event.sourceStart == UInt64(nextIncoming) else { throw Failure.invalid }
                            nextIncoming += Int64(event.frames)
                        } else { throw Failure.invalid }
                        next.output += Int64(event.frames)
                    case 3: next.output += Int64(event.frames) // Starvation/paused silence has no source credit.
                    default: throw Failure.invalid
                    }
                }
            }
        }
        guard next.output == receipt.start + Int64(receipt.frames) else { throw Failure.invalid }
        // The semantic consumer validates in its own value copy. No raw candidate
        // or malformed receipt prefix escapes; a rejection publishes neither copy.
        try accepting?(receipt, confirmations, next)
        snapshot = next; intent = nextIntent; incomingSource = nextIncoming; boundaryCommits += committed
        if let applied { appliedOperation = applied.0; appliedFrame = applied.1 }
        if rejected { stop(reason: "command ACK rejected; semantic resync required") }
    }

    func stop(reason: String) {
        guard phase != .stopped else { return }
        if notice == nil { notice = reason }
        phase = .stopping
        KlangRealtimeRequestStop(bridge)
    }

    /// The caller owns the actual engine and must stop it after quiescence, then
    /// invoke this method. Caller must detach/join its callback host before destroy.
    func confirmGraphStopped(_ stopped: Bool, accepting: ReceiptConsumer? = nil) throws {
        try confirmGraphStoppedWhole(stopped) { _, confirmations, snapshot in
            try accepting?(confirmations, snapshot)
        }
    }

    func confirmGraphStoppedWhole(_ stopped: Bool, accepting: WholeReceiptConsumer? = nil) throws {
        guard phase == .stopping, stopped, KlangRealtimeQuiescent(bridge) else { throw Failure.invalid }
        serviceWhole(accepting: accepting)
        phase = .stopped; snapshot.playing = false; intent = nil
    }
}
#endif
