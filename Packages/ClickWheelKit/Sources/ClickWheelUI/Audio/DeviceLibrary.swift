#if KLANG_DEVICE_AUDIO
#if KLANG_DEVICE_AUDIO
import KlangHardware
#endif
import Foundation
import ClickWheelCore

extension HistoryStore {
    private static func createBaseline(_ url: URL, _ id: UUID, _ legacy: [History.Legacy]) async throws {
        let store = try HistoryStore(url: url, libraryID: id, mode: .create)
        try await store.migrateLegacy(legacy, migrationID: UUID(), coverageStart: Date())
    }

    static func openLibrary(_ root: URL, legacy: [History.Legacy]) async throws -> HistoryStore {
        let fm = FileManager.default
        let folder = root.appending(path: ".listening")
        let identity = "library-id"
        let name = "history.sqlite"
        if !fm.fileExists(atPath: folder.path) {
            let id = UUID()
            let staging = root.appending(path: ".history-" + id.uuidString)
            try fm.createDirectory(at: staging, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: staging) }
            try Data(id.uuidString.utf8).write(to: staging.appending(path: identity), options: .atomic)
            try await createBaseline(staging.appending(path: name), id, legacy)
            try fm.moveItem(at: staging, to: folder)
        }
        let text = try String(contentsOf: folder.appending(path: identity), encoding: .utf8)
        guard let id = UUID(uuidString: text) else { throw History.Failure.wrongLibrary }
        return try HistoryStore(url: folder.appending(path: name), libraryID: id)
    }
}

extension PrototypeModel {
    func loadListeningStore() async throws {
        let entries = listening.entries.map {
            History.Legacy(trackID: $0.key, count: Int64($0.value.count), last: $0.value.last)
        }
        let store = try await HistoryStore.openLibrary(library.root, legacy: entries)
        let deletion = try deletionOwner(store)
        for intent in try await deletion.open() {
            let report = try await deletion.remove(intent.trackID, fence: { _ in })
            guard report.completed else { throw History.Failure.invalid(report.notice ?? "pending media deletion") }
            hideDeviceTrack(intent.trackID)
        }
        let rows = try await store.listeningSnapshot()
        var view = Listening()
        for row in rows {
            view.entries[row.trackID] = .init(last: row.last, count: Int(row.count))
        }
        deviceStore = store
        settings.listening = view
        await library.setAdmission { [weak self] id in
            guard let self else { throw History.Failure.missingStore }
            try await self.admitDeviceImport(id)
        }
    }

    private func admitDeviceImport(_ id: String) async throws {
        guard let deviceStore else { throw History.Failure.missingStore }
        guard let intent = try await deviceStore.deletion(id) else { return }
        guard intent.stage == .complete else { throw History.Failure.deletedTrack }
        let resume = playback.playing
        let edit = try playback.beginLibraryEdit()
        defer { playback.endLibraryEdit(edit, resume: resume) }
        try await stopForLibraryEdit()
        try await deviceStore.readmitCompletedDeletion(id)
    }

    func project(_ id: String, from store: HistoryStore) async throws {
        let counter = try await store.counter(id)
        guard deviceStore === store, let last = counter.last, lookup[id] != nil,
              listening.entries[id]?.count != Int(counter.count) else { return }
        if settings.listening == nil { settings.listening = Listening() }
        settings.listening?.entries[id] = .init(last: last, count: Int(counter.count))
        save()
    }

    func stopForLibraryEdit() async throws {
        if !playback.libraryEditing { playback.pause() }
        try await playback.session.stopAndWait()
    }

    func clearDeviceHistory() async {
        guard let deviceStore else { return }
        let resume = playback.playing
        do {
            let edit = try playback.beginLibraryEdit()
            defer { playback.endLibraryEdit(edit, resume: resume) }
            try await stopForLibraryEdit()
            await beforeDeviceMutation?()
            try await deviceStore.clearListening()
            playback.passID = nil
            settings.listening = Listening()
            save()
            checkpoint()
        } catch { notice = "Не удалось очистить историю. " + error.localizedDescription }
    }

    func removeDeviceSettings(_ id: String) throws {
        var next = settings
        next.remove(id)
        try next.write(to: library.root)
        settings = next
    }

    private func deletionOwner(_ store: HistoryStore) throws -> StagedMediaDeletion {
        try StagedMediaDeletion(root: library.root, store: store, removeSettings: { [weak self] id in
            guard let self else { throw History.Failure.missingStore }
            try await self.removeDeviceSettings(id)
        })
    }

    func deleteDeviceTrack(_ id: String) async throws {
        guard let deviceStore else { throw History.Failure.missingStore }
        let unrelated = playback.playing && playback.session.hasActiveGraph &&
            playback.current?.id != id && !queue.order.contains(id)
        let edit = try playback.beginLibraryEdit(pausing: !unrelated)
        defer { playback.endLibraryEdit(edit, resume: false) }
        if unrelated {
            let report = try await playback.session.removeUnrelated(id)
            try finishDeletionReport(report)
            return
        }
        try await stopForLibraryEdit()
        await beforeDeviceMutation?()
        let deletion = try deletionOwner(deviceStore)
        _ = try await deletion.open()
        // All output and decoder permits are joined, and the exact terminal batch is durable.
        let report = try await deletion.remove(id, fence: { _ in }, fault: deviceDeletionFault)
        try finishDeletionReport(report)
    }

    private func finishDeletionReport(_ report: StagedMediaDeletion.Report) throws {
        let id = report.trackID
        if !report.completed, report.intent != nil {
            // A durable deletion is hidden until startup recovery finishes its exact intent.
            hideDeviceTrack(id)
            if playback.current?.id == id { playback.clear() }
            rebuild()
            checkpoint()
        }
        guard report.completed else { throw History.Failure.invalid(report.notice ?? "pending media deletion") }
    }

    func applyBoundary(_ track: Track, queue committed: PlayQueue?, frame: Int64,
                       pass: UUID, revision: Int) {
        if let committed { queue = committed }
        movingSong = nil
        if panel == .queue { cursor = 0 }
        playback.deviceBoundary(track, root: library.root, frame: frame, pass: pass, revision: revision)
        clampQueueSelection()
        selectPlayingTrack(track.id)
    }
}

struct DeviceQueueOptions: Equatable {
    let version: UInt64
    let shuffle: Bool
    let loop: TransportTransition<PlayQueue>.RepeatMode
    let end: Bool

    @MainActor init(_ model: PrototypeModel?) {
        version = model?.queueRevision ?? 0
        shuffle = model?.settings.shuffle ?? false
        switch model?.settings.loop ?? .off {
        case .off: loop = .off
        case .one: loop = .one
        case .all: loop = .all
        }
        end = model?.sleepTimer.mode == .end
    }
}
#endif
