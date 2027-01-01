#if KLANG_DEVICE_AUDIO || COMMAND_FENCE_PROBE || !SWIFT_PACKAGE
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import Foundation

/// Shared control-side composition for device playback and hosted checks.
/// MainActor owns receipts/queue/PCM publication; RefillDecoder owns decoding.
@MainActor
final class DecoderRefillCoordinator {
    enum Phase: String { case starting, playing, invalidating, refilling, resuming, paused, stopping, stopped }
    enum Failure: Error { case busy, closed, invalid, superseded }
    private final class Slot {
        let reader: UUID
        let trackID: String
        let token: UInt64
        let generation: UInt64
        var cursor: Int64
        var domain: PassFrameDomain?
        var packet: RefillPacket?
        var permit: MediaReadPermit?
        var eof = false
        init(reader: UUID = UUID(), trackID: String, token: UInt64, generation: UInt64, source: Int64) {
            self.reader = reader; self.trackID = trackID; self.token = token
            self.generation = generation; cursor = source
        }
    }
    private let owner: RealtimeQueueOwner
    private let bridge: OpaquePointer
    private let decoder: RefillDecoder
    private var tracks: [String: Track]
    private let root: URL
    private let rate: UInt32
    private let chunk: UInt32
    private var active: Slot?
    private var incoming: Slot?
    private var retired: UUID?
    private var retainedPass: (token: UInt64, track: String, domain: PassFrameDomain)?
    private var revision: UInt64 = 0
    private var job: Task<RefillDecoder.Reply, any Error>?
    private var prefetch: Task<Void, Never>?
    private var prefetched: (UUID, Result<RefillDecoder.Reply, Error>)?
    private var pumping = false
    private var resetNeeded = false
    private var command: UInt64?
    private var resumeAfter = true
    private var candidateFailed = false
    private var skipping = false
    private var bootstrapSeek: Int64?
    func startAt(_ frame: Int64) throws {
        guard phase == .starting, active == nil, frame >= 0 else { throw Failure.invalid }
        bootstrapSeek = frame
    }
    // After an applied invalidate, RemoteIO must not outrun the receipt
    // ring while the decoder performs a potentially long seek.
    var holdOutput: (() throws -> Void)?
    var opened: ((UInt64, String, PassFrameDomain, Int64) throws -> Void)?
    var confirmedReceipt: ((KlangRealtimeReceipt) throws -> Void)? {
        get { owner.confirmedReceipt }
        set { owner.confirmedReceipt = newValue }
    }
    var published: ((KlangFenceCommand, RealtimeQueueOwner.Edit?) throws -> Void)? {
        get { owner.published }
        set { owner.published = newValue }
    }
    private(set) var phase = Phase.starting
    private(set) var notice: String?
    private(set) var discardedCompletions = 0
    private(set) var fullRetries = 0
    private(set) var suppliedPackets = 0

    func admit(_ track: Track) { tracks[track.id] = track }
    var acceptsEdit: Bool { phase == .playing && !owner.busy && command == nil }
    var snapshot: RealtimeQueueOwner.Reducer.Snapshot { owner.snapshot }
    var transport: RealtimeQueueOwner.TransportView { owner.transport }
    var activeDomain: PassFrameDomain? { active?.domain }
    var supplyPosition: Int64? { active?.cursor }
    var decoderEOF: Bool { active?.eof ?? false }
    var hasIncoming: Bool { incoming != nil }
    var pendingPCM: UInt32 { KlangRealtimePendingPCM(bridge) }

    init(bridge: OpaquePointer, epoch: UInt64 = 1, maximumFrames: UInt32 = 257,
         queue: PlayQueue, context: RealtimeQueueOwner.Reducer.Context,
         tracks: [Track], root: URL, outputAnchor: Date, rate: UInt32 = 48_000,
         decoder: RefillDecoder = RefillDecoder(), restoredPass: PassCheckpoint? = nil) throws {
        guard root.isFileURL, !tracks.isEmpty, Set(tracks.map { $0.id }).count == tracks.count,
              let current = context.currentID, tracks.contains(where: { $0.id == current }),
              queue.order.allSatisfy({ id in tracks.contains { $0.id == id } }) else { throw Failure.invalid }
        self.owner = try RealtimeQueueOwner(bridge: bridge, epoch: epoch, maximumFrames: maximumFrames,
            queue: queue, context: context, outputAnchor: outputAnchor, rate: Double(rate))
        self.bridge = bridge; self.decoder = decoder; self.root = root.standardizedFileURL
        self.rate = rate; chunk = maximumFrames
        self.tracks = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        if let restoredPass {
            guard restoredPass.domain.sampleRate == rate else { throw Failure.invalid }
            retainedPass = (1, current, restoredPass.domain); bootstrapSeek = restoredPass.frame
        }
    }

    func service(now: ContinuousClock.Instant = .now) {
        guard phase != .stopped else { return }
        owner.service(now: now)
        guard owner.transport.phase == .running else {
            if phase != .stopping { stop(reason: "render transport closed") }
            return
        }
        if let command, !owner.busy, owner.transport.appliedOperation == command {
            self.command = nil
            if phase == .invalidating {
                let surviving = [active, incoming].compactMap { $0 }.first {
                    $0.token == owner.transport.snapshot.active && $0.trackID == owner.reducer.context.currentID
                }
                if let surviving, let domain = surviving.domain {
                    retainedPass = (surviving.token, surviving.trackID, domain)
                }
                active = nil; incoming = nil; retired = nil; resetNeeded = true
                phase = resumeAfter ? .refilling : .paused
            } else if phase == .resuming { phase = .playing }
        }
        if let incoming, owner.transport.snapshot.active == incoming.token {
            retired = active?.reader
            active = incoming; self.incoming = nil; candidateFailed = false
            skipping = false
        }
    }

    /// Busy requests change neither decode authority nor desired playing state.
    func request(_ edit: RealtimeQueueOwner.Edit, at frame: Int64? = nil, resume: Bool = true) throws {
        service()
        guard phase != .stopping && phase != .stopped else { throw Failure.closed }
        guard command == nil, !owner.busy,
              phase == .playing || phase == .starting || phase == .paused else { throw Failure.busy }
        switch edit {
        case .sleepDeadline: throw Failure.invalid // Prior held-host reservation API only.
        case .resume:
            if phase == .paused {
                invalidateDecode(); resumeAfter = true; phase = .refilling; return
            }
            // Already playing: an idempotent Resume must not create a competing
            // ACK while the decoder is opening the next candidate.
            return
        case .seek(let source):
            let retained = retainedPass.flatMap {
                $0.token == owner.transport.snapshot.active && $0.track == owner.reducer.context.currentID ? $0.domain : nil
            }
            guard let domain = active?.domain ?? retained,
                  (0...domain.frameCount).contains(source) else { throw Failure.invalid }
        case .playNext(let id): guard tracks[id] != nil else { throw Failure.invalid }
        case .source(let queue), .configure(let queue, _, _, _): guard queue.order.allSatisfy({ tracks[$0] != nil }) else { throw Failure.invalid }
        case .shuffle(_, let values): guard values.allSatisfy({ tracks[$0.id] != nil }) else { throw Failure.invalid }
        case .finishCurrent:
            guard let active, active.eof, owner.transport.snapshot.source == active.domain?.frameCount else { throw Failure.invalid }
        case .advance(.automatic): throw Failure.invalid
        default: break
        }
        let id = try owner.request(edit, at: frame)
        invalidateDecode(); command = id
        if case .advance = edit { skipping = true } else { skipping = false }
        switch edit {
        case .pause, .finishCurrent: resumeAfter = false
        default: resumeAfter = resume
        }
        phase = .invalidating
    }

    private func invalidateDecode() {
        revision += 1; job?.cancel(); prefetch?.cancel(); candidateFailed = false
    }

    /// One control pump, two readers. The device may overlap one candidate open
    /// with active reads. A bounded burst fills the device ring before startup.
    /// The caller drives the external host; this is not a hardware callback/timer.
    func pump() async throws {
        guard !pumping else { throw Failure.busy }
        service()
        guard phase != .stopping && phase != .stopped else { throw Failure.closed }
        guard phase != .invalidating && phase != .resuming,
              phase != .paused || resetNeeded else { return }
        pumping = true
        defer { pumping = false }
        do {
            if resetNeeded {
                try holdOutput?()
                await joinPrefetch()
                _ = try await work(.reset); resetNeeded = false
            }
            if phase == .paused { return }
            if let retired {
                _ = try await work(.release(retired)); self.retired = nil
            }
            if active == nil {
                let numeric = owner.transport.snapshot
                guard let id = owner.reducer.context.currentID else { throw Failure.invalid }
                let saved = retainedPass.flatMap { $0.token == numeric.active && $0.track == id ? $0.domain : nil }
                let slot = Slot(reader: saved?.passID ?? UUID(), trackID: id, token: numeric.active,
                                generation: numeric.generation, source: numeric.source)
                active = slot
                let domain = try await open(slot)
                guard saved == nil || saved == domain else { throw Failure.invalid }
                slot.domain = domain; retainedPass = nil
                try slot.permit?.check()
                try opened?(slot.token, slot.trackID, domain, slot.cursor)
            }
            if let bootstrapSeek {
                // Host admission is held until this initial invalidate. No source-0
                // PCM is published on restore; the durable frame wins by ACK.
                self.bootstrapSeek = nil
                guard let domain = active?.domain else { throw Failure.invalid }
                try request(.seek(min(bootstrapSeek, domain.frameCount - 1)), at: 0)
                return
            }
            if phase == .refilling {
                try await fill(minimumFrames: Int(chunk))
                guard let active, let domain = active.domain else { throw Failure.invalid }
                let needed = min(Int64(chunk), domain.frameCount - owner.transport.snapshot.source)
                guard active.cursor - owner.transport.snapshot.source >= needed else { return }
                command = try owner.request(.resume); phase = .resuming
                return
            }
            phase = .playing
            if incoming == nil && !owner.busy && !candidateFailed,
               let plan = try owner.reducer.plan ?? owner.prepare() {
                let numeric = owner.transport.snapshot
                let reader = Slot(reader: plan.token, trackID: plan.candidateID, token: 0,
                                  generation: numeric.generation, source: 0)
                if holdOutput != nil && !skipping && prefetched == nil {
                    if prefetch == nil { try beginPrefetch(reader) }
                    try await fill()
                    return
                }
                do {
                    let domain: PassFrameDomain
                    if let (token, result) = prefetched {
                        prefetch = nil; prefetched = nil
                        guard token == reader.reader else { throw Failure.invalid }
                        domain = try acceptOpen(result.get(), reader)
                    } else {
                        domain = try await open(reader)
                    }
                    try reader.permit?.check()
                    let token = try owner.ready(token: plan.token)
                    let slot = Slot(reader: reader.reader, trackID: reader.trackID, token: token,
                                    generation: numeric.generation, source: 0)
                    slot.domain = domain; slot.permit = reader.permit; incoming = slot
                    try opened?(token, slot.trackID, domain, slot.cursor)
                } catch Failure.superseded { throw Failure.superseded }
                catch {
                    _ = try owner.decoderFailed(plan.token)
                    _ = try await work(.release(plan.token))
                    candidateFailed = true; skipping = false; notice = "candidate decoder failed"
                }
            }
            try await fill()
            if let active, active.eof, incoming == nil, !owner.busy,
               owner.transport.snapshot.source == active.domain?.frameCount {
                try request(.finishCurrent)
            }
        } catch Failure.superseded {
            // A newer accepted command owns the epoch; old results publish nothing.
        } catch {
            try holdOutput?()
            stop(reason: "decoder/refill failed"); throw error
        }
    }

    private func joinPrefetch() async {
        prefetch?.cancel()
        await prefetch?.value
        prefetch = nil; prefetched = nil
    }

    private func beginPrefetch(_ slot: Slot) throws {
        let command = try openCommand(slot)
        let id = slot.reader, expected = revision
        prefetch = Task { [weak self, decoder] in
            let result: Result<RefillDecoder.Reply, Error>
            do { result = .success(try await decoder.execute(command)) }
            catch { result = .failure(error) }
            guard let self, self.revision == expected, !Task.isCancelled else { return }
            self.prefetched = (id, result)
        }
    }

    private func openCommand(_ slot: Slot) throws -> RefillDecoder.Command {
        guard let track = tracks[slot.trackID], Self.component(track.id), Self.component(track.filename) else { throw Failure.invalid }
        let file = track.file(in: root).resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.resolvingSymlinksInPath().path + "/") else { throw Failure.invalid }
        return .open(slot.reader, file, rate, slot.cursor, chunk)
    }

    private func open(_ slot: Slot) async throws -> PassFrameDomain {
        let reply = try await work(openCommand(slot))
        return try acceptOpen(reply, slot)
    }

    private func acceptOpen(_ reply: RefillDecoder.Reply, _ slot: Slot) throws -> PassFrameDomain {
        guard case .opened(let id, let sha, let rate, let frames, let permit) = reply,
              id == slot.reader else { throw Failure.invalid }
        slot.permit = permit
        return try PassFrameDomain(passID: id, mediaSHA256: sha, sampleRate: rate, frameCount: frames)
    }

    private static func component(_ value: String) -> Bool {
        !value.isEmpty && value != "." && value != ".." && !value.contains("/") && !value.utf8.contains(0)
    }

    private func work(_ command: RefillDecoder.Command) async throws -> RefillDecoder.Reply {
        let expected = revision
        #if KLANG_REFILL_NEGATIVE_STALE
        _ = expected
        #endif
        let task = Task { @concurrent [decoder] in try await decoder.execute(command) }
        job = task
        defer { job = nil }
        do {
            let result = try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
            #if !KLANG_REFILL_NEGATIVE_STALE
            guard expected == revision, phase != .stopping, phase != .stopped else {
                discardedCompletions += 1; throw Failure.superseded
            }
            #endif
            service()
            #if !KLANG_REFILL_NEGATIVE_STALE
            guard expected == revision, phase != .stopping, phase != .stopped else { throw Failure.superseded }
            #endif
            return result
        } catch {
            #if !KLANG_REFILL_NEGATIVE_STALE
            if expected != revision || phase == .stopping || phase == .stopped {
                discardedCompletions += 1; throw Failure.superseded
            }
            #endif
            throw error
        }
    }

    private func fill(minimumFrames: Int? = nil) async throws {
        var published = 0
        #if KLANG_DEVICE_AUDIO
        let burst = 16
        #else
        let burst = 4
        #endif
        for _ in 0..<burst {
            guard let active else { throw Failure.invalid }
            let slot: Slot
            if skipping, let incoming {
                slot = incoming
            } else if !active.eof { slot = active }
            else if let incoming { slot = incoming }
            else { return }
            #if KLANG_DEVICE_AUDIO
            if pendingPCM >= 16 { return }
            #endif
            if slot.packet == nil && !slot.eof {
                guard case .packet(let packet) = try await work(.read(slot.reader)) else { throw Failure.invalid }
                if let packet { slot.packet = packet }
                else { slot.eof = true; continue }
            }
            guard let packet = slot.packet else { return }
            try packet.permit?.check()
            // A published Arm owns this future token before its ACK. The C ring
            // holds it until Arm applies; prebuffering cannot commit the queue.
            let armed = incoming === slot && owner.reducer.plan?.token == slot.reader && owner.reducer.phase == .scheduled
            guard slot.generation == owner.transport.snapshot.generation,
                  slot.token == owner.transport.snapshot.active || slot.token == owner.transport.snapshot.incoming || armed,
                  packet.reader == slot.reader, packet.source.lowerBound == slot.cursor,
                  packet.left.count > 0, packet.left.count <= Int(chunk), packet.left.count == packet.right.count,
                  Int64(packet.left.count) == packet.source.upperBound - packet.source.lowerBound,
                  packet.source.upperBound <= (slot.domain?.frameCount ?? -1) else { throw Failure.invalid }
            let accepted = packet.left.withUnsafeBufferPointer { left in
                packet.right.withUnsafeBufferPointer { right in
                    KlangRealtimeEnqueue(bridge, left.baseAddress, right.baseAddress, UInt32(left.count),
                        slot.token, slot.generation, UInt64(packet.source.lowerBound), 1)
                }
            }
            if !accepted {
                fullRetries += 1
                #if KLANG_REFILL_NEGATIVE_DROP_FULL
                slot.cursor = packet.source.upperBound; slot.packet = nil
                #endif
                service(); return
            }
            slot.cursor = packet.source.upperBound; slot.packet = nil; suppliedPackets += 1
            published += packet.left.count
            if let minimumFrames, published >= minimumFrames { return }
        }
    }

    func stop(reason: String = "explicit coordinator stop") {
        guard phase != .stopped else { return }
        invalidateDecode(); notice = reason; phase = .stopping
        owner.stop(reason: reason)
    }

    /// External host first detaches/joins and actually stops its engine.
    func confirmGraphStopped(_ stopped: Bool) async throws {
        stop()
        if let job { _ = try? await job.value }
        await joinPrefetch()
        _ = try await decoder.execute(.reset)
        try owner.confirmGraphStopped(stopped)
        active = nil; incoming = nil; retired = nil; retainedPass = nil; command = nil; phase = .stopped
    }
}
#endif
