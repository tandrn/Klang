import AVFAudio
import Foundation

private func deletionCheck(_ condition: Bool, _ message: String) throws {
    if !condition { throw EngineProbeFailure.check(message) }
}

private actor ProbeSettings {
    let root: URL
    init(root: URL) { self.root = root }
    func remove(_ id: String) throws {
        let url = root.appending(path: ".settings.json")
        var ids = try JSONDecoder().decode([String].self, from: Data(contentsOf: url))
        ids.removeAll { $0 == id }
        try JSONEncoder().encode(ids).write(to: url, options: .atomic)
    }
}

@MainActor
private final class DeletionRenderOwner {
    let harness: FenceHarness
    let recorder: HistoryRecorder
    let history: ConfirmedHistoryDelivery
    let target: ConfirmedHistoryDelivery.Binding
    let other: ConfirmedHistoryDelivery.Binding
    let preparedTarget: Bool
    var permit: MediaReadPermit?
    var historyFault = HistoryStore.CommitFault.none
    var rejectFence = false
    private var renderFenced = false
    private var nextSequence: UInt64 = 2

    init(store: HistoryStore, targetID: String, otherID: String, prepared: Bool) throws {
        harness = try FenceHarness()
        preparedTarget = prepared
        let first = try PassFrameDomain(passID: UUID(), mediaSHA256: prepared ? otherID : targetID,
                                       sampleRate: 48_000, frameCount: 997)
        let second = try PassFrameDomain(passID: UUID(), mediaSHA256: targetID, sampleRate: 48_000, frameCount: 257)
        let initial = ConfirmedHistoryDelivery.Binding(token: 1, domain: first,
            track: .init(id: prepared ? otherID : targetID, title: "Fixture", artist: "Test", album: "Synthetic"), frame: 0)
        let incoming = ConfirmedHistoryDelivery.Binding(token: 2, domain: second,
            track: .init(id: targetID, title: "Incoming", artist: "Test", album: "Synthetic"), frame: 0)
        target = prepared ? incoming : initial
        other = prepared ? initial : incoming
        recorder = HistoryRecorder(store: store, attemptsPerDrain: 1)
        history = try ConfirmedHistoryDelivery(recorder: recorder, epoch: 1, initial: initial,
                                               utc: Date(timeIntervalSince1970: 1_800_000_000))
        if prepared {
            try history.register(incoming)
            try history.expect(harness.submit(1, sequence: 1, at: 0, token: 2))
        }
        try harness.constant(token: 1, frames: 997, value: 0.125)
        if prepared { try harness.constant(token: 2, frames: 257, value: 0.375) }
    }

    func prefix() async throws { try await history.consume(harness.renderConfirmed(73)) }

    func fence(using owner: StagedMediaDeletion) async throws {
        if CommandLine.arguments.contains("--inject-skip-fence") {
            if let permit { await owner.release(permit); self.permit = nil }
            return
        }
        if !renderFenced {
            let sequence = nextSequence; nextSequence += 1
            let command = try harness.submit(preparedTarget ? 2 : 3, sequence: sequence,
                at: harness.engine.manualRenderingSampleTime, generation: rejectFence ? 2 : 1,
                token: preparedTarget ? 2 : 0, successor: preparedTarget ? 0 : 2)
            try history.expect(command, kind: preparedTarget ? nil : .interrupted)
            let receipt = try harness.renderConfirmed(17)
            try await history.consume(receipt, fault: historyFault)
            guard receipt.events.contains(where: { $0.kind == 5 && $0.sequence == sequence && $0.status == 1 }) else {
                throw History.Failure.invalid("rejected deletion fence")
            }
            renderFenced = true
            if !preparedTarget {
                harness.engine.stop()
                try await history.finish(.interrupted, fault: historyFault)
            }
        }
        try await history.service(fault: historyFault)
        guard await recorder.bufferedBatches == 0 else { throw History.Failure.invalid("terminal history not durable") }
        // All readers/supply owned by this fixture have stopped before release.
        if let permit { await owner.release(permit); self.permit = nil }
    }
}

@MainActor
private func verifyRenderDeletion(root: URL, prepared: Bool, faulted: Bool) async throws -> String {
    let directory = root.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let id = String(repeating: "a", count: 64), other = String(repeating: "b", count: 64)
    for name in [id, other] {
        let folder = directory.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data("synthetic-pcm".utf8).write(to: folder.appending(path: "audio.pcm"))
    }
    try JSONEncoder().encode([id, other]).write(to: directory.appending(path: ".settings.json"))
    let store = try HistoryStore(url: directory.appending(path: "history.sqlite"), libraryID: UUID(), mode: .create)
    try await store.migrateLegacy([.init(trackID: id, count: 4, last: .now), .init(trackID: other, count: 7, last: .now)],
                                  migrationID: UUID(), coverageStart: .now)
    let settings = ProbeSettings(root: directory)
    let lifecycle = try StagedMediaDeletion(root: directory, store: store, removeSettings: { try await settings.remove($0) })
    _ = try await lifecycle.open()
    let render = try DeletionRenderOwner(store: store, targetID: id, otherID: other, prepared: prepared)
    render.permit = try await lifecycle.acquire(id)
    try await render.prefix()
    if faulted {
        render.rejectFence = true
        let rejected = try await lifecycle.remove(id, fence: { _ in try await render.fence(using: lifecycle) })
        try deletionCheck(!rejected.completed && rejected.intent?.stage == .requested &&
            FileManager.default.fileExists(atPath: directory.appending(path: id).path), "rejected ACK staged media")
        render.rejectFence = false; render.historyFault = .beforeCommit
        let pending = try await lifecycle.remove(id, fence: { _ in try await render.fence(using: lifecycle) })
        try deletionCheck(!pending.completed && pending.intent?.stage == .requested &&
            FileManager.default.fileExists(atPath: directory.appending(path: id).path), "failed terminal history staged media")
        render.historyFault = .none
    }
    let result = try await lifecycle.remove(id, fence: { _ in try await render.fence(using: lifecycle) })
    try deletionCheck(result.completed, "render deletion did not finish: " + (result.notice ?? ""))
    if !prepared {
        try deletionCheck(!render.harness.engine.isRunning, "deleted media still has live render supply")
    } else {
        // Queued PCM for a cancelled candidate and a late supply attempt both
        // remain inaudible after files/history are removed. Active track survives.
        try render.harness.constant(token: 2, start: 0, frames: 31, value: 0.375)
        var heardOther = false
        for _ in 0..<5 {
            let receipt = try render.harness.renderConfirmed(257)
            try deletionCheck(!receipt.events.contains(where: { $0.kind == 1 && $0.token == 2 }), "deleted candidate rendered late PCM")
            heardOther = heardOther || receipt.events.contains(where: { $0.kind == 1 && $0.token == 1 })
            try await render.history.consume(receipt)
        }
        try deletionCheck(heardOther, "prepared deletion stopped unrelated current")
    }
    let summary = try await store.summary(), deleted = try await store.counter(id), kept = try await store.counter(other)
    try deletionCheck(deleted.count == 0 && kept.count == (prepared ? 8 : 7) && summary.trackSeconds[id] == nil,
                       "history/baseline removal damaged unrelated counters")
    let pass = render.target.pass
    let late = History.Batch(passes: [pass])
    let delivery = try await render.recorder.submit(late, at: .now)
    try deletionCheck(delivery.discarded == [late.id], "late checkpoint was not rejected by tombstone")
    let saved = try JSONDecoder().decode([String].self, from: Data(contentsOf: directory.appending(path: ".settings.json")))
    try deletionCheck(saved == [other] && FileManager.default.fileExists(atPath: directory.appending(path: other).path), "settings/media mismatch")
    return "\(prepared ? "prepared" : "current") deletion\(faulted ? " + rejected ACK/terminal I/O" : ""): confirmed fence, drain, staging, SQLite/settings purge, late PCM/history blocked"
}

/// A deterministic bounded pause in synchronous worker code, outside any actor.
/// The async owner can revoke a real lease while hash/decoder work is in flight.
private final class ScanGate: @unchecked Sendable {
    let phase: PreparedPass.Work
    let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private let condition = NSCondition()
    private var paused = false
    private var phaseChecks = 0
    private var released = false
    init(phase: PreparedPass.Work) {
        self.phase = phase
        let stream = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        started = stream.stream; signal = stream.continuation
    }
    func check(_ work: PreparedPass.Work, permit: MediaReadPermit) throws {
        try permit.check()
        condition.lock()
        if work == phase { phaseChecks += 1 }
        if work == phase && phaseChecks == 3 && !paused {
            paused = true; signal.yield(())
            let deadline = Date.now.addingTimeInterval(10)
            while !released {
                if !condition.wait(until: deadline) {
                    condition.unlock(); throw History.Failure.invalid("scan test barrier timeout")
                }
            }
        }
        condition.unlock()
        try permit.check()
    }
    func resume() { condition.withLock { released = true; condition.broadcast() } }
    func finish() { signal.finish() }
}

private func verifyScanCancellation(root: URL, fixture: Fixture, phase: PreparedPass.Work) async throws -> String {
    let directory = root.appending(path: UUID().uuidString), id = String(repeating: "c", count: 64)
    let folder = directory.appending(path: id)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let audio = folder.appending(path: "audio.caf")
    try FileManager.default.copyItem(at: fixture.url, to: audio)
    let store = try HistoryStore(url: directory.appending(path: "history.sqlite"), libraryID: UUID(), mode: .create)
    try await store.migrateLegacy([], migrationID: UUID(), coverageStart: .now)
    let lifecycle = try StagedMediaDeletion(root: directory, store: store, removeSettings: { _ in })
    _ = try await lifecycle.open()
    let permit = try await lifecycle.acquire(id), gate = ScanGate(phase: phase)
    let job = Task.detached {
        defer { gate.finish() }
        do {
            let check: PreparedPass.CancellationCheck = { try gate.check($0, permit: permit) }
            if phase == .seek || phase == .read {
                let prepared = try PreparedPass.prepare(url: audio, rate: 48_000)
                let checkpoint = try PassCheckpoint(domain: prepared.domain, frame: phase == .seek ? prepared.domain.frameCount / 2 : 0)
                let reader = try PassPCMReader(prepared: prepared, checkpoint: checkpoint, chunk: 509, check: check)
                for _ in 0..<5 { _ = try reader.next() }
            } else { _ = try PreparedPass.prepare(url: audio, rate: phase == .input ? 8_000 : 48_000, check: check) }
            try permit.check() // Publication guard, even if cancellation follows the final decoder check.
            return false
        } catch is CancellationError { return true }
        catch { return false }
    }
    var iterator = gate.started.makeAsyncIterator()
    guard await iterator.next() != nil else {
        throw EngineProbeFailure.check(phase == .input ? "converter input check not reached" : "scan never reached phase")
    }
    let pending = try await lifecycle.remove(id, fence: { _ in })
    try deletionCheck(!pending.completed && pending.intent?.stage == .requested &&
        FileManager.default.fileExists(atPath: audio.path), "scan lease did not hold media")
    gate.resume()
    let cancelled = await job.value
    try deletionCheck(cancelled, "scan/seek published after lease revocation")
    await lifecycle.release(permit)
    let done = try await lifecycle.remove(id, fence: { _ in })
    try deletionCheck(done.completed, "released scan blocked retry")
    return "\(phase): actual in-flight hash/decoder cancellation, no late publication, files retained until reader release"
}

@main
@MainActor
enum MediaDeletionProbe {
    static func main() async {
        do {
            let root = URL.temporaryDirectory.appending(path: "klang-deletion-fixtures-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: root) }
            var checks: [String] = []
            for prepared in [false, true] { checks.append(try await verifyRenderDeletion(root: root, prepared: prepared, faulted: false)) }
            checks.append(try await verifyRenderDeletion(root: root, prepared: false, faulted: true))
            let fixtures = try makeFixtures(in: root)
            guard let fixture = fixtures.fixtures.first(where: { $0.name == "cadence-and-silence" }) else { throw EngineProbeFailure.check("missing scan fixture") }
            for phase in [PreparedPass.Work.fingerprint, .preflight, .seek, .read, .input] {
                checks.append(try await verifyScanCancellation(root: root, fixture: fixture, phase: phase))
            }
            print(String(decoding: try JSONEncoder().encode(checks), as: UTF8.self))
        } catch {
            FileHandle.standardError.write(Data(("MediaDeletionProbe failed: \(error)\n").utf8))
            exit(1)
        }
    }
}
