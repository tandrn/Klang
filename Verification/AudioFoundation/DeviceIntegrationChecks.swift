import AVFAudio
import Foundation

@MainActor
private final class DeviceMutationGate {
    private(set) var reached = false
    private var continuation: CheckedContinuation<Void, Never>?
    func hold() async {
        reached = true
        await withCheckedContinuation { continuation = $0 }
    }
    func release() { continuation?.resume(); continuation = nil }
}

/// Uses a disposable, synthetic library in the Lab container only.
@MainActor
enum DeviceIntegrationChecks {
    static func run() async throws {
        let root = URL.applicationSupportDirectory.appending(path: "FaultTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var tracks = try await Task.detached { try DeviceSessionView.fixtures(root, long: false) }.value
        var third = tracks[1]
        third = Track(id: String(repeating: "c", count: 64), filename: third.filename, title: "Third",
                      artist: third.artist, album: third.album, duration: third.duration, added: .now)
        try FileManager.default.copyItem(at: root.appending(path: tracks[1].id), to: root.appending(path: third.id))
        tracks.append(third)
        for var track in tracks {
            track.metadataVersion = 2
            try JSONEncoder().encode(track).write(to: root.appending(path: track.id).appending(path: "track.json"))
        }
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: MusicLibrary(root: root))
        await model.load()
        let player = model.playback
        do {
            guard let store = model.deviceStore else { throw EngineProbeFailure.check("fault store") }
            let a = tracks[0].id, b = tracks[1].id
            let source = root.appending(path: ".import-source.caf")
            try FileManager.default.copyItem(at: tracks[1].file(in: root), to: source)
            model.playCollection(.snapshot([a]), startingAt: a)
            try await wait(player) { player.elapsed > 0.8 && player.passID != nil }
            guard let pass = player.passID else { throw EngineProbeFailure.check("fault pass") }
            let revisionBeforeFailure = try await store.revision()
            player.session.terminalFault = .beforeCommit
            var rejected = false
            do { try await model.stopForLibraryEdit() } catch { rejected = true }
            try require(rejected && player.session.hasPendingHistory, "failed tail was discarded")
            let starts = player.session.starts
            await model.clearDeviceHistory()
            try require(player.session.hasPendingHistory && player.session.starts == starts, "mutation admitted before durable tail")
            let revisionAfterFailure = try await store.revision()
            try require(revisionAfterFailure == revisionBeforeFailure, "failed clear mutated SQLite")
            player.session.terminalFault = .none
            try await player.session.stopAndWait()
            try require(!player.session.hasPendingHistory, "tail retry did not settle")
            let retained = try await store.progress(pass)
            try require(retained != nil, "retained tail missing after retry")
            player.error = nil
            player.play()
            try await wait(player) { !player.playing }
            let counter = try await store.counter(a)
            try require(counter.count == 1 && model.listening.entries[a]?.count == 1, "tail retry duplicate or missing credit")
            print("KLANG_FAULTS pending tail retained; mutation refused; exact retry credit=1")

            model.playCollection(.snapshot([b]), startingAt: b)
            try await wait(player) { player.elapsed > 0.25 }
            let gate = DeviceMutationGate()
            model.beforeDeviceMutation = { await gate.hold() }
            let clearing = Task { await model.clearDeviceHistory() }
            try await wait(player) { gate.reached }
            let before = player.session.starts
            player.play()
            model.startQueued(tracks[0])
            try require(!player.playing && player.current?.id == b && player.session.starts == before, "edit admission")
            // A newer explicit pause must suppress the old clear operation's auto-resume.
            player.pause()
            gate.release()
            await clearing.value
            model.beforeDeviceMutation = nil
            try require(!player.libraryEditing && !player.playing && model.listening.entries.isEmpty, "clear resumed stale intent")
            let empty = try await store.listeningSnapshot()
            try require(empty.isEmpty, "clear not durable")
            print("KLANG_FAULTS clear serialized against play/select; newer pause preserved")

            model.playCollection(.snapshot([a]), startingAt: a)
            try await wait(player) { player.elapsed > 0.25 }
            let graphStarts = player.session.starts, oldFrame = player.elapsed
            model.deviceDeletionFault = .after(.rename)
            await model.delete(third.id)
            try await wait(player) { player.elapsed > oldFrame + 0.05 }
            try require(player.playing && player.session.starts == graphStarts && model.lookup[third.id] == nil,
                        "unrelated deletion stopped the output graph")
            try await model.stopForLibraryEdit()
            let unrelatedIntent = try await store.deletion(third.id)
            try require(unrelatedIntent != nil && unrelatedIntent?.stage != .complete, "unrelated fault missing intent")
            print("KLANG_FAULTS unrelated deletion fault hidden; same graph continues")

            model.deviceDeletionFault = .after(.rename)
            await model.delete(b)
            let intent = try await store.deletion(b)
            try require(intent != nil && intent?.stage != .complete, "missing durable deletion intent")
            try require(model.lookup[b] == nil && !FileManager.default.fileExists(atPath: tracks[1].file(in: root).path),
                        "pending deletion remained playable")
            let reopened = PrototypeModel(haptics: SilentWheelHaptics(), library: MusicLibrary(root: root))
            await reopened.load()
            guard let reopenedStore = reopened.deviceStore else { throw EngineProbeFailure.check("deletion reopen") }
            let completed = try await reopenedStore.deletion(b)
            let unrelatedCompleted = try await reopenedStore.deletion(third.id)
            try require(completed?.stage == .complete && reopened.lookup[b] == nil && reopened.lookup[a] != nil,
                        "deletion recovery lost survivor or left orphan")
            try require(unrelatedCompleted?.stage == .complete && reopened.lookup[third.id] == nil, "unrelated recovery")
            print("KLANG_FAULTS staged deletion recovered after rename fault; survivor preserved")
            _ = await reopened.add([source])
            guard let imported = reopened.allTracks.first(where: { $0.id != a }) else {
                throw EngineProbeFailure.check("synthetic import")
            }
            await reopened.delete(imported.id)
            let deleted = try await reopenedStore.deletion(imported.id)
            try require(deleted?.stage == .complete, "content-hash deletion")
            _ = await reopened.add([source])
            try require(reopened.lookup[imported.id] != nil, "reimport was not published")
            reopened.playCollection(.snapshot([imported.id]), startingAt: imported.id)
            try await wait(reopened.playback) { !reopened.playback.playing }
            let reimportedCount = try await reopenedStore.counter(imported.id)
            try require(reimportedCount.count == 1, "reimport missing or duplicate credit")
            try await reopened.stopForLibraryEdit()
            print("KLANG_FAULTS delete then reimport identical content plays; credit=1")
            try await model.stopForLibraryEdit()
            try FileManager.default.removeItem(at: root)
        } catch {
            model.beforeDeviceMutation = nil
            player.session.terminalFault = .none
            try? await model.stopForLibraryEdit()
            throw error
        }
    }

    private static func wait(_ player: Playback, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(8)
        while !condition() {
            if let error = player.error { throw EngineProbeFailure.check(error) }
            guard ContinuousClock.now < deadline else { throw EngineProbeFailure.check("fault scenario timeout") }
            try await Task.sleep(for: .milliseconds(8))
        }
    }
}
