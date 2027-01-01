import AVFAudio
import Foundation

private final class QueueProbeHost {
    let engine: OpaquePointer
    let bridge: OpaquePointer
    let driver: OpaquePointer
    private(set) var right: [Float] = []
    init(epoch: UInt64 = 1, receipts: UInt32 = 8) throws {
        guard let engine = KlangRealtimeEngineCreate(48_000, epoch, 257, receipts, 256) else { throw EngineProbeFailure.check("queue engine") }
        self.engine = engine
        bridge = KlangRealtimeEngineBridge(engine)!
        guard let driver = KlangRealtimeTestDriverCreate(bridge) else {
            _ = KlangRealtimeEngineStop(engine); KlangRealtimeEngineDestroy(engine)
            throw EngineProbeFailure.check("queue host")
        }
        self.driver = driver
    }
    deinit {
        KlangRealtimeRequestStop(bridge)
        KlangRealtimeTestDriverDestroy(driver)
        precondition(KlangRealtimeEngineStop(engine))
        KlangRealtimeEngineDestroy(engine)
    }
    func enqueue(_ data: [[Float]], token: UInt64 = 1, generation: UInt64 = 1, source: UInt64 = 0, gain: Float = 1) throws {
        try data[0].withUnsafeBufferPointer { left in
            try data[1].withUnsafeBufferPointer { right in
                try queueCheck(KlangRealtimeEnqueue(bridge, left.baseAddress, right.baseAddress, UInt32(left.count), token, generation, source, gain), "queue supply")
            }
        }
    }
    func constant(_ count: Int = 257, token: UInt64 = 1, generation: UInt64 = 1, source: UInt64 = 0, value: Float = 0.25, gain: Float = 1) throws {
        let data = [Float](repeating: value, count: count)
        try enqueue([data, data], token: token, generation: generation, source: source, gain: gain)
    }
    func render(_ count: UInt32 = 257) throws -> [Float] {
        try queueCheck(KlangRealtimeTestDriverBegin(driver, count), "queue callback begin")
        try queueCheck(KlangRealtimeTestDriverAwait(driver) == 0, "queue callback failed")
        right = Array(UnsafeBufferPointer(start: KlangRealtimeTestDriverSamples(driver, 1)!, count: Int(count)))
        return Array(UnsafeBufferPointer(start: KlangRealtimeTestDriverSamples(driver, 0)!, count: Int(count)))
    }
}

private func queueCheck(_ condition: Bool, _ message: String) throws {
    if !condition { throw EngineProbeFailure.check(message) }
}

private let anchor = Date(timeIntervalSince1970: 1_800_000_000)
private func queue(_ ids: [String] = ["a", "b", "c"]) -> PlayQueue {
    var queue = PlayQueue(); queue.order = ids; queue.source = .snapshot(ids); return queue
}
private func signature(_ queue: PlayQueue) throws -> Data {
    let data = try JSONEncoder().encode(queue)
    var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    object["inserted"] = (object["inserted"] as! [String]).sorted()
    return try JSONSerialization.data(withJSONObject: object, options: .sortedKeys)
}
@MainActor
private func owner(_ host: QueueProbeHost, queue value: PlayQueue = queue(), current: String = "a",
                   shuffle: Bool = false, repeatMode: RealtimeQueueOwner.Reducer.RepeatMode = .off,
                   sleep: RealtimeQueueOwner.Reducer.SleepPolicy = .off) throws -> RealtimeQueueOwner {
    try RealtimeQueueOwner(bridge: host.bridge, epoch: 1, maximumFrames: 257, queue: value,
        context: .init(currentID: current, shuffle: shuffle, repeatMode: repeatMode, sleep: sleep), outputAnchor: anchor)
}
@MainActor
private func armed(_ host: QueueProbeHost, _ owner: RealtimeQueueOwner) throws -> UInt64 {
    let plan = try requirePlan(owner.prepare())
    let token = try owner.ready(token: plan.token, at: 0)
    try host.constant(); _ = try host.render(); owner.service()
    return token
}
private func requirePlan(_ plan: RealtimeQueueOwner.Reducer.Plan?) throws -> RealtimeQueueOwner.Reducer.Plan {
    guard let plan else { throw EngineProbeFailure.check("missing queue plan") }; return plan
}
@MainActor
private func policies() throws -> [String] {
    var checks: [String] = []
    do {
        let host = try QueueProbeHost(); let o = try owner(host)
        let old = try signature(o.reducer.queue)
        let classic = o.snapshot, modern = o.snapshot
        let plan = try requirePlan(o.prepare())
        for _ in 0..<20 { try queueCheck(try o.prepare()?.token == plan.token, "preview reselected queue") }
        let token = try o.ready(token: plan.token, at: 0)
        try queueCheck(o.reducer.context.currentID == "a" && (try signature(o.reducer.queue)) == old, "unconfirmed queue committed")
        try host.constant(); _ = try host.render(); o.service()
        try host.constant(73, source: 257); try host.constant(token: token, value: 0.5)
        let out = try host.render()
        try queueCheck(o.reducer.context.currentID == "a", "raw callback changed queue")
        let delayedNext = try requirePlan(o.prepare(.next))
        try queueCheck(delayedNext.candidateID == "c", "next used delayed UI current")
        _ = try o.decoderFailed(delayedNext.token)
        try queueCheck(o.reducer.context.currentID == "b" && o.transport.snapshot.source == 184 &&
            out.enumerated().allSatisfy { $0.element == ($0.offset < 73 ? 0.25 : 0.5) }, "positive boundary queue commit")
        try queueCheck(!o.reducer.isCurrent(classic) && !o.reducer.isCurrent(modern) && o.reducer.isCurrent(o.snapshot), "shared delayed UI fence")
        checks.append("full PlayQueue proposal; delayed whole receipt commits once; shared Classic/Modern snapshot authority")
    }
    for delta in [-1, 0, 1] {
        let host = try QueueProbeHost(); let o = try owner(host); let token = try armed(host, o)
        let before = try signature(o.reducer.queue)
        try host.constant(73, source: 257); try host.constant(token: token, value: 0.5)
        try o.request(.playNext("d"), at: Int64(330 + delta))
        try queueCheck(try signature(o.reducer.queue) == before, "queue edit published before ACK")
        let out = try host.render(); o.service()
        let current = delta > 0 ? "b" : "a"
        try queueCheck(out.enumerated().allSatisfy { $0.element == ($0.offset < 73 + delta ? ($0.offset < 73 ? 0.25 : 0.5) : 0) }, "cancelled incoming reached output")
        try queueCheck(o.reducer.context.currentID == current && o.reducer.queue.upcoming(after: current, settings: LibrarySettings()).first == "d", "edit used stale pre-boundary current")
        try queueCheck(!o.reducer.context.playing && o.reducer.plan == nil && o.transport.snapshot.generation == 2, "edit did not fence proposal")
    }
    checks.append("queue edit before/at/after incoming boundary uses render order and clears stale PCM at exact fence")
    for advance: RealtimeQueueOwner.Reducer.Advance in [.next, .previous] {
        for delta in [-1, 0, 1] {
            let host = try QueueProbeHost(); let o = try owner(host); let old = try armed(host, o)
            try host.constant(73, source: 257); try host.constant(token: old, value: 0.5)
            try o.request(.advance(advance), at: Int64(330 + delta))
            _ = try host.render(); o.service()
            try queueCheck(o.reducer.context.currentID == (delta > 0 ? "b" : "a") && !o.reducer.context.playing, "manual invalidate targeted stale current")
            var held = false
            do { _ = try o.prepare(advance) } catch RealtimeQueueOwner.Failure.busy { held = true }
            try queueCheck(held, "manual selection ran before Resume ACK")
            try o.request(.resume, at: 514); _ = try host.render(); o.service()
            let plan = try requirePlan(o.prepare(advance))
            let expected = advance == .next ? (delta > 0 ? "c" : "b") : (delta > 0 ? "a" : "c")
            try queueCheck(plan.candidateID == expected, "manual skip selected from pre-boundary current")
            let fresh = try o.ready(token: plan.token, at: 771)
            try host.constant(token: fresh, generation: 2, value: 0.75)
            let out = try host.render(); o.service()
            try queueCheck(fresh > old && out.allSatisfy { $0 == 0.75 } && o.reducer.context.currentID == expected, "manual skip replacement lost actual target")
        }
    }
    checks.append("manual next/previous invalidates an armed auto proposal on all three boundary sides, then selects once after Resume ACK")
    do {
        let host = try QueueProbeHost(); let o = try owner(host); let token = try armed(host, o)
        try host.constant(17, token: token, value: 0.5, gain: 0)
        _ = try host.render(17); o.service()
        try queueCheck(o.reducer.context.currentID == "a" && o.reducer.plan != nil, "muted candidate committed")
        try host.constant(token: token, source: 17, value: 0.5)
        _ = try host.render(); o.service()
        try queueCheck(o.reducer.context.currentID == "b" && o.transport.snapshot.source == 274 && o.transport.boundaryCommits == 1, "muted source coordinate lost")
        checks.append("muted incoming cannot commit; positive frame preserves incoming canonical offset")
    }
    do {
        let host = try QueueProbeHost(); let o = try owner(host)
        var frame: Int64 = 0
        let edits: [RealtimeQueueOwner.Edit] = [.sleepEnd(true), .pause, .seek(17)]
        for edit in edits {
            try o.request(edit, at: frame); _ = try host.render(); o.service(); frame += 257
            try o.request(.resume, at: frame); _ = try host.render(); o.service(); frame += 257
            try queueCheck(o.reducer.context.sleep == .endOfTrack && (try o.prepare()) == nil, "Resume cleared pending end-of-track sleep")
        }
        try o.request(.sleepEnd(false), at: frame); _ = try host.render(); o.service(); frame += 257
        try o.request(.resume, at: frame); _ = try host.render(); o.service()
        try queueCheck(try o.prepare() != nil, "explicit sleep disable did not restore automatic preparation")
        checks.append("sleep edit/pause/seek followed by Resume retains end-of-track policy until explicit disable")
    }
    for mode: RealtimeQueueOwner.Reducer.RepeatMode in [.off, .all, .one] {
        for advance: RealtimeQueueOwner.Reducer.Advance in [.next, .previous] {
            let host = try QueueProbeHost()
            let o = try owner(host, current: advance == .next ? "c" : "a", shuffle: true, repeatMode: mode)
            let before = try signature(o.reducer.queue)
            let plan = try requirePlan(o.prepare(advance)); let token = try o.ready(token: plan.token, at: 0)
            try host.constant(token: token); _ = try host.render(); o.service()
            try queueCheck(o.reducer.context.currentID == (advance == .next ? "a" : "c") && (try signature(o.reducer.queue)) == before, "manual wrap/repeat reshuffled")
        }
    }
    checks.append("actual next/previous wrap in all repeat modes; manual skip never reshuffles")
    do {
        let host = try QueueProbeHost(); let o = try owner(host, current: "b", repeatMode: .one)
        var tokens: [UInt64] = [], plans: [UUID] = []
        for _ in 0..<2 {
            let plan = try requirePlan(o.prepare()); plans.append(plan.token)
            let token = try o.ready(token: plan.token, at: o.transport.snapshot.output); tokens.append(token)
            try host.constant(token: token); _ = try host.render(); o.service()
            try queueCheck(o.reducer.context.currentID == "b" && o.transport.snapshot.source == 257, "repeat-one did not start fresh pass")
        }
        try queueCheck(tokens == [2, 3] && plans[0] != plans[1], "repeat pass identity reused")
        checks.append("repeat-one keeps track identity but creates fresh reducer and numeric passes")
    }
    do {
        var original = queue(); original.playNext("d", after: "b")
        let host = try QueueProbeHost(); let o = try owner(host, queue: original, current: "c", shuffle: true, repeatMode: .all)
        let before = try signature(o.reducer.queue); let plan = try requirePlan(o.prepare())
        for _ in 0..<30 {
            let preview = try requirePlan(o.prepare())
            try queueCheck(preview.token == plan.token && (try signature(preview.proposedQueue)) == (try signature(plan.proposedQueue)), "shuffle permutation rerolled")
        }
        try queueCheck((try signature(o.reducer.queue)) == before && plan.candidateID != "c", "shuffle changed current eagerly")
        let token = try o.ready(token: plan.token, at: 0)
        try host.constant(token: token); _ = try host.render(); o.service()
        try queueCheck((try signature(o.reducer.queue)) == (try signature(plan.proposedQueue)), "full proposed queue metadata lost")
        var after = o.reducer.queue
        let tracks = ["a", "b", "c"].map { Track(id: $0) }
        after.sync(tracks, library: tracks + [Track(id: "d")], current: plan.candidateID, shuffle: true)
        try queueCheck(after.order.contains("d") && after.source == original.source, "private inserted/source metadata lost")
        checks.append("shuffle repeat-all selects once; Codable/source/private inserted and edited survive real commit and sync")
    }
    do {
        let host = try QueueProbeHost(); let o = try owner(host)
        let old = try requirePlan(o.prepare()); try queueCheck(try o.decoderFailed(old.token), "decoder failure not cancelled")
        let fresh = try requirePlan(o.prepare(.previous))
        try queueCheck(!(try o.decoderFailed(old.token)), "stale decoder cancelled replacement")
        var rejected = false
        do { _ = try o.ready(token: old.token, at: 0) } catch { rejected = true }
        try queueCheck(rejected && o.reducer.plan?.token == fresh.token && o.reducer.context.currentID == "a", "old ready consumed replacement")
        let token = try o.ready(token: fresh.token, at: 0)
        var busy = false
        do { _ = try o.request(.seek(0)) } catch RealtimeQueueOwner.Failure.busy { busy = true }
        try queueCheck(busy && o.reducer.context.currentID == "a", "competing seek mutated pending queue")
        try host.constant(token: token); _ = try host.render(); o.service()
        try queueCheck(o.reducer.context.currentID == "c", "replacement previous selection")
        checks.append("decoder failure and stale ready are token scoped; overlapping intent is Busy without mutation")
    }
    do {
        let host = try QueueProbeHost(); let o = try owner(host); let first = try armed(host, o)
        try o.request(.pause, at: 257); _ = try host.render(); o.service()
        try o.request(.seek(17), at: 514)
        var busy = false
        do { _ = try o.request(.seek(29)) } catch RealtimeQueueOwner.Failure.busy { busy = true }
        try queueCheck(busy && o.transport.snapshot.source == 257, "rapid seek guessed source before ACK")
        _ = try host.render(); o.service()
        try o.request(.seek(29), at: 771); _ = try host.render(); o.service()
        try queueCheck(o.transport.snapshot.source == 29 && o.transport.snapshot.generation == 4, "rapid seek confirmed source")
        try host.constant(generation: 4, source: 29, value: 0.75)
        try o.request(.resume, at: 1028); let out = try host.render(); o.service()
        try queueCheck(out.allSatisfy { $0 == 0.75 } && o.reducer.context.currentID == "a" && o.reducer.context.playing, "seek resumed stale PCM")
        let plan = try requirePlan(o.prepare()); let second = try o.ready(token: plan.token, at: 1285)
        try host.constant(token: second, generation: 4); _ = try host.render(); o.service()
        try queueCheck(second > first && o.reducer.context.currentID == "b", "cancelled numeric token reused")
        checks.append("rapid seek Busy then ACK; new-generation refill/resume; cancelled pass tokens never reused")
    }
    do {
        let host = try QueueProbeHost(); let o = try owner(host); let token = try armed(host, o)
        try o.request(.resume, at: 257); try host.constant(token: token, value: 0.5)
        _ = try host.render(); o.service()
        try queueCheck(o.reducer.context.currentID == "b" && o.reducer.plan == nil && o.transport.boundaryCommits == 1, "repeated resume erased semantic proposal")
        checks.append("repeated Resume retains the armed reducer plan until its positive boundary")
    }
    for mode: RealtimeQueueOwner.Reducer.RepeatMode in [.off, .all, .one] {
        let host = try QueueProbeHost(); let o = try owner(host, repeatMode: mode, sleep: .endOfTrack)
        try queueCheck(try o.prepare() == nil, "sleep end prepared automatic neighbor")
        let manual = try requirePlan(o.prepare(.next)); try queueCheck(try o.decoderFailed(manual.token), "manual sleep skip blocked")
        try host.constant(73); try o.request(.finishCurrent, at: 73)
        let out = try host.render(); o.service()
        try queueCheck(out.enumerated().allSatisfy { $0.element == ($0.offset < 73 ? 0.25 : 0) } && !o.reducer.context.playing && o.reducer.context.sleep == .off, "sleep end never stopped at known tail")
    }
    checks.append("end-of-track sleep suppresses automatic repeat, permits manual selection, confirms explicit EOF stop")
    do {
        let host = try QueueProbeHost(); let o = try owner(host); let token = try armed(host, o)
        let deadline = anchor.addingTimeInterval(330.5 / 48_000)
        try o.request(.sleepDeadline(deadline))
        var busy = false
        do { _ = try o.prepare(.previous) } catch RealtimeQueueOwner.Failure.busy { busy = true }
        try queueCheck(busy && o.reducer.context.playing, "reserved deadline was not a pending intent")
        try host.constant(73, source: 257); try host.constant(token: token, value: 0.5)
        let out = try host.render(); o.service()
        try queueCheck(out.enumerated().allSatisfy { $0.element == ($0.offset < 73 ? 0.25 : 0) } && o.reducer.context.currentID == "a" && !o.reducer.context.playing, "deadline allowed incoming positive frame")
        try o.request(.resume, at: 514); _ = try host.render(); o.service()
        try queueCheck(o.reducer.context.sleep == .off && (try o.prepare()) != nil, "fulfilled deadline was not one-shot")
        checks.append("reserved output-frame sleep deadline fences incoming before first positive sample; competitors Busy")
    }
    do {
        let host = try QueueProbeHost()
        for sequence in 1...16 {
            let command = KlangFenceCommand(sequence: UInt64(sequence), generation: 1, successor: 0, token: 0, effectiveFrame: 1_000_000 + Int64(sequence), kind: 4)
            try queueCheck(KlangRealtimeSubmit(host.bridge, command) == 0, "hostile command capacity setup")
        }
        let o = try RealtimeQueueOwner(bridge: host.bridge, epoch: 1, maximumFrames: 257, queue: queue(),
            context: .init(currentID: "a"), outputAnchor: anchor, startingSequence: 17)
        var closed = false
        do { _ = try o.request(.sleepDeadline(anchor.addingTimeInterval(1))) } catch RealtimeQueueOwner.Failure.closed { closed = true }
        try queueCheck(closed && o.transport.phase == .stopping && o.transport.retries == 0 && o.reducer.context.playing, "unpublished deadline released host or retried a different fence")
        try o.confirmGraphStopped(KlangRealtimeEngineStop(host.engine))
        try queueCheck(!o.reducer.context.playing, "deadline reservation failure fabricated stopped state")
        checks.append("hostile Full deadline reservation closes admission synchronously; exact fence is never retimed by retry")
    }
    do {
        let host = try QueueProbeHost(); let o = try owner(host)
        try o.request(.sleepDeadline(anchor.addingTimeInterval(30)))
        let now = ContinuousClock.now
        o.service(now: now.advanced(by: .seconds(2)))
        try queueCheck(o.transport.phase == .running && o.busy, "future deadline inherited one-second ACK timeout")
        o.service(now: now.advanced(by: .seconds(32)))
        try queueCheck(o.transport.phase == .stopping && o.transport.retries == 0 && o.reducer.context.playing, "unknown deadline blindly replayed or falsely stopped")
        try o.confirmGraphStopped(KlangRealtimeEngineStop(host.engine))
        try queueCheck(!o.reducer.context.playing && o.transport.phase == .stopped, "unconfirmed engine stop")
        checks.append("future deadline has bounded horizon-aware timeout; unknown application stops without replay")
    }
    do {
        let host = try QueueProbeHost(); let o = try owner(host); let token = try armed(host, o)
        try host.constant(72, source: 257); try host.constant(token: token, value: 0.5)
        try o.request(.sleepDeadline(anchor.addingTimeInterval(330.5 / 48_000)))
        let out = try host.render()
        // Receipt is deliberately held; the boundary precedes pause in one batch.
        try queueCheck(o.reducer.context.currentID == "a", "delayed receipt leaked commit")
        o.service()
        try queueCheck(out[72] == 0.5 && out[73] == 0 && o.reducer.context.currentID == "b" && !o.reducer.context.playing, "boundary then deadline order lost")
        checks.append("delayed same-receipt boundary before deadline commits incoming, then pauses the actual current")
    }
    do {
        let edits: [RealtimeQueueOwner.Edit] = [.move(0, 1), .source(queue(["c", "b", "a"])),
            .shuffle(true, ["a", "b", "c", "d"].map { Track(id: $0) }), .repeatMode(.one), .sleepEnd(true)]
        for edit in edits {
            let host = try QueueProbeHost(); let o = try owner(host); _ = try armed(host, o)
            try o.request(edit, at: 257); _ = try host.render(); o.service()
            try queueCheck(!o.reducer.context.playing && o.reducer.plan == nil && o.transport.phase == .running, "semantic edit missing invalidate ACK")
            switch edit {
            case .move: try queueCheck(o.reducer.queue.order == ["a", "c", "b"], "queue move")
            case .source: try queueCheck(o.reducer.queue.source == .snapshot(["c", "b", "a"]), "source replacement")
            case .shuffle: try queueCheck(o.reducer.context.shuffle && Set(o.reducer.queue.order) == Set(["a", "b", "c", "d"]), "shuffle edit")
            case .repeatMode: try queueCheck(o.reducer.context.repeatMode == .one, "repeat edit")
            case .sleepEnd: try queueCheck(o.reducer.context.sleep == .endOfTrack, "sleep edit")
            default: break
            }
        }
        checks.append("real queue move/source/shuffle and reducer repeat/sleep edits apply only after invalidation ACK")
    }
    do {
        let host = try QueueProbeHost(); let o = try owner(host, current: "c")
        let before = try signature(o.reducer.queue)
        try queueCheck(try o.prepare() == nil, "automatic end invented neighbor")
        try queueCheck((try signature(o.reducer.queue)) == before && o.reducer.context.currentID == "c", "no-candidate changed queue")
        checks.append("automatic end without repeat keeps live queue and current unchanged")
    }
    do {
        let host = try QueueProbeHost(receipts: 1); let o = try owner(host); let token = try armed(host, o)
        try host.constant(source: 257); _ = try host.render()
        try host.constant(token: token, value: 0.5)
        var failed = false
        do { _ = try host.render() } catch { failed = true }
        o.service()
        try queueCheck(failed && o.reducer.context.currentID == "a" && o.transport.snapshot.output == 514 && o.transport.phase == .stopping, "failed whole receipt committed incoming queue")
        try o.confirmGraphStopped(KlangRealtimeEngineStop(host.engine))
        try queueCheck(o.reducer.plan == nil && !o.reducer.context.playing, "terminal graph retained semantic plan")
        checks.append("receipt overflow retains only confirmed prefix; actual graph stop cancels semantic proposal")
    }
    do {
        let host = try QueueProbeHost()
        let numeric = try RealtimeTransportOwner(bridge: host.bridge, epoch: 1, maximumFrames: 257)
        try numeric.request(.arm(2), at: 0)
        try host.constant(token: 2); _ = try host.render()
        let before = numeric.snapshot
        numeric.service { changes, _ in
            try queueCheck(changes.contains { if case .boundary = $0.kind { return true }; return false }, "transaction fixture missing boundary")
            throw RealtimeQueueOwner.Failure.receipt
        }
        try queueCheck(numeric.snapshot == before && numeric.boundaryCommits == 0 && numeric.phase == .stopping, "rejected semantic batch published numeric prefix")
        try numeric.confirmGraphStopped(KlangRealtimeEngineStop(host.engine))
        checks.append("semantic batch rejection publishes neither numeric nor reducer partial receipt")
    }
    return checks
}

@MainActor
private func decodedQueue(root: URL) throws -> [[String: Any]] {
    let fixtures = try makeFixtures(in: root).fixtures.filter { !$0.name.contains("cadence") }
    let host = try QueueProbeHost()
    let o = try owner(host, queue: queue(fixtures.map(\.name)), current: fixtures[0].name)
    var reports: [[String: Any]] = []
    for (index, fixture) in fixtures.enumerated() {
        let token: UInt64
        if index == 0 { token = 1 } else {
            let plan = try requirePlan(o.prepare())
            try queueCheck(plan.candidateID == fixture.name, "real queue decoded selection")
            token = try o.ready(token: plan.token, at: o.transport.snapshot.output)
        }
        let prepared = try PreparedPass.prepare(url: fixture.url, rate: 48_000)
        let reader = try PassPCMReader(prepared: prepared, checkpoint: PassCheckpoint(domain: prepared.domain, frame: 0), chunk: 257)
        let oracle = try makeOracle(fixture, format: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!)
        var cursor = 0, error: Float = 0
        while let block = try reader.next() {
            let data = block.buffer.floatChannelData!
            let samples = (0..<2).map { Array(UnsafeBufferPointer(start: data[$0] + block.offset, count: block.count)) }
            try host.enqueue(samples, token: token, source: UInt64(block.sourceRange.lowerBound))
            let out = try host.render(UInt32(block.count)); o.service()
            for i in 0..<block.count {
                error = max(error, abs(out[i] - oracle.samples[0][cursor + i]), abs(host.right[i] - oracle.samples[1][cursor + i]))
            }
            cursor += block.count
            try queueCheck(o.transport.phase == .running && o.reducer.context.currentID == fixture.name, "decoded queue state drift")
        }
        try queueCheck(error == 0 && cursor == oracle.count && o.transport.snapshot.source == Int64(cursor) && o.transport.boundaryCommits == index, "decoded queue PCM mismatch")
        reports.append(["fixture": fixture.name, "frames": cursor, "maximumSampleError": error])
    }
    return reports
}

@main
struct QueueTransportProbe {
    @MainActor static func main() async {
        do {
            let root = URL.temporaryDirectory.appending(path: "klang-queue-fixtures-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: root) }
            let checks = try policies(), decodes = try decodedQueue(root: root)
            let report: [String: Any] = ["scope": "Exact production PlayQueue/reducer/overload; explicit dependency shells; hosted realtime output, no production or hardware", "checks": checks, "decodes": decodes]
            FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])); print()
        } catch {
            FileHandle.standardError.write(Data(("QueueTransportProbe failed: " + String(describing: error) + "\n").utf8)); exit(1)
        }
    }
}
