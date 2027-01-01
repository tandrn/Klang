#if KLANG_DEVICE_AUDIO
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import AVFAudio
import Foundation

/// Automatic boundaries advance the UI on the existing output graph.
/// A new explicit selection first drains its predecessor's confirmed history.
@MainActor
final class DevicePlaybackSession {
    weak var model: PrototypeModel?
    private(set) var boundaries = 0
    private(set) var starts = 0
    private(set) var gaps: UInt64 = 0

    func stopAndWait() async throws {
        runner?.cancel()
        await runner?.value
        try await finishPending()
    }

    private struct PendingClose {
        let owner: AudioLifecycleOwner
        let output: DeviceGraph
        let store: HistoryStore
        let tracks: Set<String>
        let failed: Bool
    }
    private var pendingClose: PendingClose?
    private var finishing: Task<Void, any Error>?
    // Deterministic Lab fault injection; never selected from user media or arguments.
    var terminalFault: HistoryStore.CommitFault = .none
    var hasPendingHistory: Bool { pendingClose != nil }

    private func finishPending() async throws {
        if let finishing { try await finishing.value; return }
        guard let pendingClose else { return }
        // Pause, explicit stop and a new play may all join this same teardown.
        // This task also lets durable cleanup finish after its caller is cancelled.
        let finishing = Task {
            try await pendingClose.owner.close(fault: terminalFault, failed: pendingClose.failed)
            guard pendingClose.owner.terminalDrained else { throw AudioLifecycleOwner.Failure.historyPending }
            for id in pendingClose.tracks { try await model?.project(id, from: pendingClose.store) }
            pendingClose.output.destroy()
            self.pendingClose = nil
        }
        self.finishing = finishing
        defer { self.finishing = nil }
        try await finishing.value
    }

    private var latest = 0
    private var lastSeek = 0
    private var runner: Task<Void, Never>?
    private var graph: DeviceGraph?
    var hasActiveGraph: Bool { graph != nil && ready }
    private var removal: (id: String, reply: CheckedContinuation<StagedMediaDeletion.Report, any Error>)?

    func removeUnrelated(_ id: String) async throws -> StagedMediaDeletion.Report {
        guard hasActiveGraph, removal == nil else { throw AudioLifecycleOwner.Failure.busy }
        return try await withCheckedThrowingContinuation { removal = (id, $0) }
    }
    private var tags: [String: [String]] = [:]
    private var position: Double?
    private var pending: (sequence: Int, time: Double)?
    private var settled = 0
    private var ready = false
    private var failure: String?

    func updateGain(_ mode: GainMode) async {
        graph?.setGain(mode.volume(tags))
    }

    func pause(revision: Int) async {
        guard revision > latest else { return }
        latest = revision
        runner?.cancel()
        await runner?.value
        if revision == latest {
            runner = nil
            do { try await finishPending() }
            catch { model?.notice = "Не удалось сохранить историю. Повторите после освобождения хранилища." }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func time(revision: Int) async -> Double? { currentTime(revision: revision) }

    func currentTime(revision: Int) -> Double? {
        revision == latest && ready ? position : nil
    }

    func seek(_ seconds: Double, revision: Int, sequence: Int, continuous: Bool) async -> Double? {
        guard revision == latest, sequence > lastSeek else { return nil }
        lastSeek = sequence
        if continuous { try? await Task.sleep(for: .milliseconds(130)) }
        guard revision == latest, sequence == lastSeek, graph != nil else { return nil }
        pending = (sequence, seconds)
        while latest == revision && sequence == lastSeek && graph != nil && settled != sequence {
            try? await Task.sleep(for: .milliseconds(6))
        }
        return latest == revision && sequence == settled ? position : nil
    }

    func play(url: URL, delegate: Playback, from seconds: Double, revision: Int) async throws -> ObjectIdentifier? {
        guard revision > latest, let track = delegate.current else { return nil }
        latest = revision
        runner?.cancel()
        await runner?.value
        guard revision == latest else { return nil }
        try await finishPending()
        guard revision == latest else { return nil }
        ready = false
        position = nil
        pending = nil
        failure = nil
        runner = Task { [weak delegate] in
            do {
                try await render(track, root: url.deletingLastPathComponent().deletingLastPathComponent(), start: seconds, revision: revision)
            } catch {
                failure = String(describing: error)
            }
            if latest == revision && ready {
                delegate?.deviceEnded(revision: revision, success: failure == nil)
            }
        }
        while latest == revision && !ready && failure == nil {
            try await Task.sleep(for: .milliseconds(4))
        }
        guard latest == revision else { return nil }
        if let failure { throw EngineProbeFailure.check(failure) }
        return ObjectIdentifier(self)
    }

    private func render(_ track: Track, root: URL, start: Double, revision: Int) async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setPreferredSampleRate(48000)
        try session.setPreferredIOBufferDuration(0.01)
        try session.setActive(true)
        let url = track.file(in: root)
        tags = await Task.detached {
            url.pathExtension.lowercased() == "flac" ? (try? FLACComments.read(url)) ?? [:] : [:]
        }.value
        try Task.checkCancellation()
        let store: HistoryStore
        if let model {
            guard let persistent = model.deviceStore else { throw History.Failure.missingStore }
            store = persistent
        } else {
            store = try await HistoryStore.openLibrary(root, legacy: [])
        }
        let tracks = model?.allTracks ?? [track]
        var queue = model?.queue ?? PlayQueue()
        if !queue.order.contains(track.id) {
            queue.order = [track.id]
            queue.source = .snapshot(queue.order)
        }
        var options = DeviceQueueOptions(model)
        var restored: ConfirmedHistoryDelivery.Restored?
        if let id = model?.playback.passID, let progress = try await store.progress(id),
           progress.pass.track.id == track.id, progress.lastKind != .completed,
           let hash = progress.pass.mediaSHA256, progress.lastFrame < progress.pass.durationFrames {
            let domain = try PassFrameDomain(passID: id, mediaSHA256: hash, sampleRate: 48000,
                                             frameCount: progress.pass.durationFrames)
            restored = try await ConfirmedHistoryDelivery.restore(store: store, domain: domain, track: progress.pass.track)
        }
        try Task.checkCancellation()
        let output = try DeviceGraph()
        graph = output
        defer {
            graph = nil
            removal?.reply.resume(throwing: CancellationError())
            removal = nil
            if pendingClose?.output !== output { output.destroy() }
        }
        let owner = try AudioLifecycleOwner(bridge: output.bridge, maximumFrames: 1024, queue: queue,
            context: .init(currentID: track.id, shuffle: options.shuffle, repeatMode: options.loop,
                           sleep: options.end ? .endOfTrack : .off),
            tracks: tracks, root: root, store: store, utc: Date(), restored: restored,
            removeSettings: { [weak model] id in
                guard let model else { throw History.Failure.missingStore }
                try await model.removeDeviceSettings(id)
            }, stopGraph: { output.stop() })
        let c = owner.coordinator
        c.holdOutput = { try output.hold() }
        try await owner.open()
        var activeID = track.id
        var token: UInt64 = 1
        var durableRevision: Int64?
        var refresh = Set<String>()
        func project() async throws {
            guard let model else { return }
            for id in refresh { try await model.project(id, from: store) }
            refresh.removeAll()
        }
        do {
            if start > 0, start.isFinite, start < Double(Int64.max) / 48000 {
                try c.startAt(Int64(start * 48000))
            }
            try await owner.pump()
            guard var frames = c.activeDomain?.frameCount else { throw EngineProbeFailure.check("missing domain") }
            try Task.checkCancellation()
            model?.playback.passID = c.activeDomain?.passID
            model?.scheduleCheckpoint()
            starts += 1
            func coordinate(_ seconds: Double) -> Int64 {
                Int64(min(Double(frames - 1), max(0, seconds * 48000)))
            }
            try Task.checkCancellation()
            await updateGain(GainMode(rawValue: UserDefaults.standard.string(forKey: "gainMode") ?? "") ?? .off)
            try output.start()
            var moving: Int?
            while true {
                try Task.checkCancellation()
                try await owner.pump()
                if let removal {
                    self.removal = nil
                    do {
                        let snapshot = c.snapshot
                        guard snapshot.context.currentID != removal.id, !snapshot.queue.order.contains(removal.id) else {
                            throw AudioLifecycleOwner.Failure.busy
                        }
                        let report = try await owner.remove(removal.id, fault: model?.deviceDeletionFault ?? .none)
                        removal.reply.resume(returning: report)
                    } catch { removal.reply.resume(throwing: error) }
                }
                if c.phase == .stopped || c.phase == .stopping { throw EngineProbeFailure.check("output stopped") }
                try Task.checkCancellation()
                let numeric = c.transport.snapshot
                if numeric.active != token, let model, let domain = c.activeDomain,
                   let id = c.snapshot.context.currentID, let song = model.lookup[id] {
                    refresh.insert(activeID)
                    token = numeric.active
                    activeID = id
                    frames = domain.frameCount
                    position = Double(numeric.source) / 48000
                    boundaries += 1
                    let same = options == DeviceQueueOptions(model)
                    model.applyBoundary(song, queue: same ? c.snapshot.queue : nil, frame: numeric.source,
                                        pass: domain.passID, revision: revision)
                    if same { options = DeviceQueueOptions(model) }
                    tags = [:]
                    await updateGain(model.playback.gainMode)
                    if song.filename.lowercased().hasSuffix(".flac") {
                        let file = song.file(in: root)
                        let read = Task.detached { (try? FLACComments.read(file)) ?? [:] }
                        Task { [weak self, weak model] in
                            let next = await read.value
                            guard let self, let model, self.latest == revision,
                                  model.playback.passID == domain.passID else { return }
                            self.tags = next
                            await self.updateGain(model.playback.gainMode)
                        }
                    }
                }
                if let committed = owner.durable?.revision, committed != durableRevision {
                    durableRevision = committed
                    refresh.insert(activeID)
                    try await project()
                    model?.scheduleCheckpoint()
                }
                gaps = owner.internalStarvationFrames
                if c.phase == .paused {
                    guard c.transport.snapshot.source == frames else { throw EngineProbeFailure.check("unexpected pause") }
                    position = Double(frames) / 48000
                    ready = true
                    break
                }
                if c.phase == .playing {
                    position = Double(c.transport.snapshot.source) / 48000
                    ready = true
                    if let applied = moving { settled = applied; moving = nil }
                    if let model, !model.playback.libraryEditing, c.acceptsEdit, DeviceQueueOptions(model) != options {
                        let next = DeviceQueueOptions(model)
                        try owner.admitAdditions(model.queue, lookup: model.lookup)
                        try owner.request(.configure(model.queue, next.shuffle, next.loop, next.end))
                        options = next
                    } else if let edit = pending, c.acceptsEdit {
                        try owner.request(.seek(coordinate(edit.time)))
                        moving = edit.sequence
                        pending = nil
                    }
                }
                if c.phase == .resuming { try output.start() }
                try await Task.sleep(for: .milliseconds(5))
            }
            refresh.insert(activeID)
            pendingClose = PendingClose(owner: owner, output: output, store: store, tracks: refresh, failed: false)
            try await finishPending()
        } catch {
            refresh.insert(activeID)
            if !owner.terminalDrained {
                if pendingClose?.owner !== owner {
                    pendingClose = PendingClose(owner: owner, output: output, store: store, tracks: refresh, failed: !Task.isCancelled)
                }
                try await finishPending()
            }
            throw error
        }
    }
}
#endif
