#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import Foundation

/// Control owner for confirmed playback history. All calls are
/// serialized, including across suspension points. Never used from an audio callback.
@MainActor
final class ConfirmedHistoryDelivery {
    struct Cursor: Equatable {
        let checkpoint: PassCheckpoint
        let outputFrame: Int64
        let generation: UUID
        let timelineID: UUID
    }
    struct Durable: Equatable {
        let cursor: Cursor
        let revision: Int64
    }
    struct Restored {
        let checkpoint: PassCheckpoint
        let revision: Int64
        let lastKind: History.Kind
        var coverage: History.Progress? = nil
    }
    struct Binding {
        let token: UInt64
        let domain: PassFrameDomain
        let track: History.Track
        var frame: Int64
        var begun = false
        var pass: History.Pass {
            .init(id: domain.passID, track: track, durationFrames: domain.frameCount,
                  sampleRate: Double(domain.sampleRate), mediaSHA256: domain.mediaSHA256)
        }
    }
    struct Intent {
        let command: KlangFenceCommand
        let kind: History.Kind?
        let seekFrame: Int64?
    }
    private struct Checkpoint {
        let batch: History.Batch
        let cursor: Cursor
    }

    private let recorder: HistoryRecorder
    private var state: State
    private var candidates: [UUID: Cursor] = [:]
    private var delivering = false
    private var staged: [Checkpoint] = []
    private var terminalID: UUID?
    private var terminalCommitted = false
    private var discardedDelivery = false
    var stagedCheckpoints: Int { staged.count }
    private(set) var durable: Durable?
    var applied: Cursor { get throws { try state.cursor(tick: state.outputFrame) } }
    var closed: Bool { state.closed }
    var pendingPositions: Int { candidates.count }

    init(recorder: HistoryRecorder, epoch: UInt64, initial: Binding, utc: Date, restored: Restored? = nil) throws {
        try initial.domain.validate(position: initial.frame)
        guard epoch > 0, initial.token == 1, utc.timeIntervalSince1970.isFinite else {
            throw History.Failure.invalid("delivery epoch")
        }
        self.recorder = recorder
        state = State(epoch: epoch, initial: initial, utc: utc)
        if let restored {
            guard restored.checkpoint.domain == initial.domain, restored.checkpoint.frame == initial.frame,
                  restored.revision > 0 else { throw History.Failure.invalid("restore binding") }
            state.coverage = restored.coverage
            state.batch.gaps.append(.init(id: UUID(), at: utc, reason: "restartUnconfirmedTail"))
        }
    }

    func register(_ binding: Binding) throws {
        guard !delivering, !state.closed, state.bindings.count < 4, binding.token > state.active,
              state.bindings[binding.token] == nil, binding.domain.sampleRate == state.rate else {
            throw History.Failure.invalid("delivery registration")
        }
        try binding.domain.validate(position: binding.frame)
        state.bindings[binding.token] = binding
    }

    func registerIfNeeded(_ binding: Binding) throws {
        if let old = state.bindings[binding.token] {
            guard old.domain == binding.domain, old.track == binding.track else {
                throw History.Failure.invalid("changed pass binding")
            }
        } else { try register(binding) }
    }

    /// Synchronous projection from the numeric/semantic whole-receipt transaction.
    /// SQLite never runs here. Reject before publishing any part of an oversized
    /// receipt; the common owner stops and seals the last accepted prefix.
    func enqueue(_ receipt: ConfirmedFenceRender) throws {
        guard !delivering, !state.closed else { throw History.Failure.invalid("history admission closed") }
        if receipt.epoch != state.epoch || receipt.output.upperBound <= state.outputFrame { return }
        var next = state
        let checkpoints = try next.apply(receipt)
        guard staged.count + checkpoints.count <= 32 else { throw History.Failure.invalid("history staging full") }
        state = next; staged.append(contentsOf: checkpoints)
    }

    /// Close at the accepted prefix, retaining one terminal checkpoint beyond the
    /// 32-checkpoint admission bound. The same IDs survive every explicit retry.
    func seal(_ kind: History.Kind) throws {
        guard !delivering else { throw History.Failure.invalid("concurrent delivery") }
        guard !state.closed else { return }
        guard [.completed, .failed, .interrupted, .routeReset].contains(kind),
              kind != .completed || state.current.frame == state.current.domain.frameCount else {
            throw History.Failure.invalid("unconfirmed EOF")
        }
        state.event(kind, tick: state.outputFrame)
        if kind != .completed {
            state.batch.gaps.append(.init(id: UUID(), at: state.date(state.outputFrame), reason: "closedRenderEpoch"))
        }
        let terminal = try state.flush(tick: state.outputFrame)
        terminalID = terminal.batch.id; staged.append(terminal)
        state.closed = true; state.intents.removeAll()
    }

    /// Bounded explicit service. Unadmitted checkpoints remain here rather than
    /// being lost on Recorder backpressure. Admission and commit remain separate.
    @discardableResult
    func drain(fault: HistoryStore.CommitFault = .none) async throws -> Bool {
        guard !delivering else { throw History.Failure.invalid("concurrent delivery") }
        delivering = true
        defer { delivering = false }
        accept(await recorder.flush(fault: fault))
        for _ in 0..<33 {
            guard let checkpoint = staged.first else { break }
            let accepted = try await deliver(checkpoint, fault: fault)
            if !accepted { break }
            staged.removeFirst()
        }
        let buffered = await recorder.bufferedBatches
        return staged.isEmpty && candidates.isEmpty && buffered == 0 && !discardedDelivery &&
            (terminalID == nil || terminalCommitted)
    }

    /// Publication is not an event. Only a matching applied output-confirmed ACK
    /// can change generation or persist the transport position.
    func expect(_ command: KlangFenceCommand, kind: History.Kind? = nil, seekFrame: Int64? = nil) throws {
        guard !delivering, !state.closed, state.intents.count < 16, state.intents[command.sequence] == nil,
              (command.kind == 3 && (kind == nil || kind.map { [.paused, .seeked, .skipped, .interrupted, .routeReset, .completed].contains($0) } == true)) ||
              (command.kind == 4 && kind == .resumed) ||
              ((command.kind == 1 || command.kind == 2) && kind == nil) else { throw History.Failure.invalid("history intent") }
        guard (kind == .seeked) == (seekFrame != nil) else { throw History.Failure.invalid("seek intent") }
        if let seekFrame { try state.current.domain.validate(position: seekFrame) }
        state.intents[command.sequence] = Intent(command: command, kind: kind, seekFrame: seekFrame)
    }

    func consume(_ receipt: ConfirmedFenceRender, fault: HistoryStore.CommitFault = .none) async throws {
        guard !delivering else { throw History.Failure.invalid("concurrent delivery") }
        guard !state.closed, receipt.epoch == state.epoch else { return }
        if receipt.output.upperBound <= state.outputFrame { return }
        delivering = true
        defer { delivering = false }
        // Validate the entire receipt in a value copy before admitting any records.
        var next = state
        let checkpoints: [Checkpoint]
        do { checkpoints = try next.apply(receipt) }
        catch {
            // A lost/partial delivery cannot be joined to later output. Retain only
            // the prior confirmed prefix, then make the epoch permanently closed.
            state.event(.failed, tick: state.outputFrame)
            state.batch.gaps.append(.init(id: UUID(), at: state.date(state.outputFrame), reason: "invalidRenderDelivery"))
            let checkpoint = try state.flush(tick: state.outputFrame)
            state.closed = true; state.intents.removeAll()
            try await deliver(checkpoint, fault: fault)
            throw error
        }
        state = next
        for checkpoint in checkpoints { try await deliver(checkpoint, fault: fault) }
    }

    func service(fault: HistoryStore.CommitFault = .none) async throws {
        guard !delivering else { throw History.Failure.invalid("concurrent delivery") }
        delivering = true
        defer { delivering = false }
        accept(await recorder.flush(fault: fault))
    }

    /// EOF is decoder knowledge, accepted only at the confirmed exact endpoint.
    /// Failure closes the epoch at its last confirmed output and records a gap.
    func finish(_ kind: History.Kind, fault: HistoryStore.CommitFault = .none) async throws {
        guard !delivering else { throw History.Failure.invalid("concurrent delivery") }
        guard !state.closed else { return }
        guard [.completed, .failed, .interrupted, .routeReset].contains(kind),
              kind != .completed || state.current.frame == state.current.domain.frameCount else {
            throw History.Failure.invalid("unconfirmed EOF")
        }
        delivering = true
        defer { delivering = false }
        state.event(kind, tick: state.outputFrame)
        if kind != .completed {
            state.batch.gaps.append(.init(id: UUID(), at: state.date(state.outputFrame), reason: "closedRenderEpoch"))
        }
        let checkpoint = try state.flush(tick: state.outputFrame)
        state.closed = true
        state.intents.removeAll()
        try await deliver(checkpoint, fault: fault)
    }

    /// SQLite coordinates and media identity are the authority. Caller opens a
    /// new epoch/session/timeline. No playback JSON or wall-clock tail is accepted.
    static func restore(store: HistoryStore, domain: PassFrameDomain, track: History.Track) async throws -> Restored? {
        guard let progress = try await store.progress(domain.passID) else { return nil }
        let expected = Binding(token: 1, domain: domain, track: track, frame: 0).pass
        guard progress.pass == expected else { throw PassFrameDomain.Failure.incompatibleCheckpoint }
        return try Restored(checkpoint: PassCheckpoint(domain: domain, frame: progress.lastFrame),
                            revision: progress.revision, lastKind: progress.lastKind, coverage: progress)
    }

    @discardableResult
    private func deliver(_ checkpoint: Checkpoint, fault: HistoryStore.CommitFault) async throws -> Bool {
        let result = try await recorder.submit(checkpoint.batch, at: state.date(checkpoint.cursor.outputFrame), fault: fault)
        #if !KLANG_DEVICE_AUDIO
        // Deliberately faulty control for the probe's causal negative test.
        if CommandLine.arguments.contains("--inject-early-durable"), result.accepted,
           !result.committed.contains(where: { $0.batchID == checkpoint.batch.id }) {
            durable = Durable(cursor: checkpoint.cursor, revision: 0)
        }
        #endif
        if result.accepted { candidates[checkpoint.batch.id] = checkpoint.cursor }
        accept(result)
        return result.accepted
    }

    private func accept(_ result: HistoryRecorder.Delivery) {
        for id in result.discarded { candidates.removeValue(forKey: id); discardedDelivery = true }
        for receipt in result.committed {
            if receipt.batchID == terminalID { terminalCommitted = true }
            if let cursor = candidates.removeValue(forKey: receipt.batchID), receipt.revision > (durable?.revision ?? 0) {
                durable = Durable(cursor: cursor, revision: receipt.revision)
            }
        }
    }

    private struct State {
        let epoch: UInt64
        let rate: UInt32
        let timeline: History.Timeline
        let anchor: History.Anchor
        var bindings: [UInt64: Binding]
        var active: UInt64 = 1
        var incoming: UInt64?
        var generation: UInt64 = 1
        var generationID = UUID()
        var intents: [UInt64: Intent] = [:]
        var outputFrame: Int64 = 0
        // This mirror only schedules a prompt flush. SQLite remains the sole
        // writer of qualifications and repeats the unique-coverage check.
        var coverage: History.Progress?
        var activeFrames: Int64 = 0
        var sequence: Int64 = 0
        var batch = History.Batch()
        var closed = false
        var underrun = false
        var current: Binding { bindings[active]! } // Retained until a validated boundary.

        init(epoch: UInt64, initial: Binding, utc: Date) {
            self.epoch = epoch; self.rate = initial.domain.sampleRate
            let timeline = History.Timeline(id: UUID(), sessionID: UUID(), ticksPerSecond: Int64(rate))
            self.timeline = timeline
            anchor = .init(id: UUID(), timelineID: timeline.id, tick: 0, utc: utc, timezoneOffset: 0)
            bindings = [1: initial]
        }

        func date(_ tick: Int64) -> Date { anchor.utc.addingTimeInterval(Double(tick) / Double(rate)) }
        func cursor(tick: Int64) throws -> Cursor {
            try Cursor(checkpoint: PassCheckpoint(domain: current.domain, frame: current.frame),
                       outputFrame: tick, generation: generationID, timelineID: timeline.id)
        }
        mutating func snapshot() {
            if !batch.passes.contains(where: { $0.id == current.domain.passID }) { batch.passes.append(current.pass) }
            batch.timelines = [timeline]; batch.anchors = [anchor]
        }
        mutating func event(_ kind: History.Kind, tick: Int64) {
            snapshot()
            batch.events.append(.init(id: UUID(), sessionID: timeline.sessionID, sequence: sequence,
                passID: current.domain.passID, timelineID: timeline.id, anchorID: anchor.id, tick: tick,
                frame: current.frame, transportGeneration: generationID, kind: kind))
            sequence += 1
        }
        mutating func flush(tick: Int64) throws -> Checkpoint {
            if batch.events.last?.tick != tick || batch.events.last?.frame != current.frame {
                event(.checkpoint, tick: tick)
            }
            let result = try Checkpoint(batch: batch, cursor: cursor(tick: tick))
            batch = History.Batch(); activeFrames = 0
            return result
        }

        mutating func apply(_ receipt: ConfirmedFenceRender) throws -> [Checkpoint] {
            guard receipt.sampleRate == Double(rate), receipt.output.lowerBound == outputFrame, !receipt.output.isEmpty else {
                throw History.Failure.invalid("output delivery order")
            }
            var ready: [Checkpoint] = []
            var tick = outputFrame
            for e in receipt.events {
                guard e.epoch == epoch, e.outputFrame == tick else { throw History.Failure.invalid("receipt order") }
                if e.kind == 5 {
                    let intent = intents.removeValue(forKey: e.sequence)
                    if e.status != 1 {
                        if e.status != 3, let intent, intent.command.kind == 1 {
                            let token = intent.command.token
                            // A rejected fresh proposal owns no render state. Keep
                            // a binding still armed or referenced by another intent.
                            if token != active && token != incoming && !intents.values.contains(where: {
                                $0.command.kind == 1 && $0.command.token == token
                            }) { bindings.removeValue(forKey: token) }
                        }
                        continue
                    }
                    if let intent {
                        guard intent.command.effectiveFrame == tick, intent.command.generation == generation,
                              e.token == active, e.requestedFrame == intent.command.effectiveFrame,
                              e.relatedToken == intent.command.token else { throw History.Failure.invalid("ACK intent") }
                        if intent.command.kind == 3 {
                            guard e.generation == generation + 1, e.generation == intent.command.successor else {
                                throw History.Failure.invalid("ACK generation")
                            }
                            generation = e.generation; generationID = UUID()
                            if let frame = intent.seekFrame { bindings[active]?.frame = frame }
                            bindings = [active: current]; incoming = nil
                        } else if e.generation != generation { throw History.Failure.invalid("resume generation") }
                        if intent.command.kind == 1 {
                            guard bindings[intent.command.token] != nil else { throw History.Failure.invalid("unregistered Arm") }
                            incoming = intent.command.token
                        }
                        if let kind = intent.kind {
                            guard kind != .completed || current.frame == current.domain.frameCount else {
                                throw History.Failure.invalid("unconfirmed EOF ACK")
                            }
                            event(kind, tick: tick)
                            ready.append(try flush(tick: tick))
                        } else if intent.command.kind == 3 {
                            ready.append(try flush(tick: tick))
                        } else if intent.command.kind == 2 {
                            bindings.removeValue(forKey: intent.command.token); incoming = nil
                        }
                    } else { throw History.Failure.invalid("missing command intent") }
                } else if e.kind == 4 {
                    guard e.generation == generation, e.relatedToken == active, bindings[e.token] != nil,
                          e.token == incoming, e.sourceStart == UInt64(bindings[e.token]!.frame) else {
                        throw History.Failure.invalid("pass boundary")
                    }
                    event(current.frame == current.domain.frameCount ? .completed : .skipped, tick: tick)
                    ready.append(try flush(tick: tick))
                    bindings.removeValue(forKey: active); active = e.token; incoming = nil
                } else {
                    guard e.generation == generation, e.frames > 0, Int64(e.frames) <= receipt.output.upperBound - tick else {
                        throw History.Failure.invalid("span generation/range")
                    }
                    if e.kind == 3 {
                        if e.status == 2 && !underrun {
                            batch.gaps.append(.init(id: UUID(), at: date(tick), reason: "outputUnderrun"))
                            ready.append(try flush(tick: tick))
                        }
                        underrun = e.status == 2
                        tick += Int64(e.frames)
                    } else {
                        guard (e.kind == 1 || e.kind == 2), let binding = bindings[e.token],
                              e.token == active || (e.kind == 2 && e.token == incoming),
                              e.sourceStart == UInt64(binding.frame),
                              Int64(e.frames) <= binding.domain.frameCount - binding.frame else {
                            throw History.Failure.invalid("span pass coordinates")
                        }
                        underrun = false
                        if e.token == active && !current.begun {
                            event(current.frame == 0 ? .started : .resumed, tick: tick)
                            bindings[active]?.begun = true
                        }
                        var remaining = Int64(e.frames)
                        while remaining > 0 {
                            let count = min(remaining, Int64(rate) * 5 - activeFrames)
                            var flushCredit = false
                            if e.kind == 1 {
                                let range = current.frame..<(current.frame + count)
                                appendInterval(source: range, ticks: tick..<(tick + count))
                                #if KLANG_DEVICE_AUDIO
                                if coverage?.pass.id != current.domain.passID { coverage = .init(pass: current.pass) }
                                if var heard = coverage, heard.qualifiedAt == nil {
                                    flushCredit = History.qualificationOffset(source: range, progress: heard) != nil
                                    if flushCredit { heard.qualifiedAt = date(tick + count) }
                                    heard.ranges = History.union(heard.ranges + [range])
                                    coverage = heard
                                }
                                #endif
                            }
                            // An incoming muted prefix advances its own source
                            // domain, never the semantic current or heard ranges.
                            bindings[e.token]?.frame += count
                            tick += count; remaining -= count; activeFrames += count
                            if flushCredit || activeFrames == Int64(rate) * 5 { ready.append(try flush(tick: tick)) }
                        }
                    }
                }
                if batch.intervals.count + batch.events.count + batch.gaps.count >= 500 { ready.append(try flush(tick: tick)) }
            }
            guard tick == receipt.output.upperBound else { throw History.Failure.invalid("incomplete output receipt") }
            outputFrame = tick
            return ready
        }

        mutating func appendInterval(source: Range<Int64>, ticks: Range<Int64>) {
            snapshot()
            if let last = batch.intervals.last, last.passID == current.domain.passID,
               last.transportGeneration == generationID, last.source.upperBound == source.lowerBound,
               last.ticks.upperBound == ticks.lowerBound {
                batch.intervals[batch.intervals.count - 1] = .init(id: last.id, passID: last.passID,
                    sessionID: last.sessionID, timelineID: last.timelineID, anchorID: last.anchorID,
                    source: last.source.lowerBound..<source.upperBound, ticks: last.ticks.lowerBound..<ticks.upperBound,
                    transportGeneration: generationID)
            } else {
                batch.intervals.append(.init(id: UUID(), passID: current.domain.passID, sessionID: timeline.sessionID,
                    timelineID: timeline.id, anchorID: anchor.id, source: source, ticks: ticks, transportGeneration: generationID))
            }
        }
    }
}
#endif
