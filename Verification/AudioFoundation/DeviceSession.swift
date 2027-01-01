import AVFAudio
import SwiftUI

public struct DeviceSessionView: View {
    @State private var message = "Проверка аудиовыхода"
    @State private var running = false
    public init() {}
    public var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "waveform").font(.largeTitle)
            Text("Klang Lab").font(.title.bold())
            Text(message).multilineTextAlignment(.center)
            if running { ProgressView() }
            else { Button("Повторить") { Task { await run() } }.buttonStyle(.borderedProminent) }
        }.padding().task { await run() }
    }

    private func run() async {
        guard !running else { return }
        running = true
        defer { running = false }
        do {
            if CommandLine.arguments.contains("--verify-faults") {
                try await DeviceIntegrationChecks.run()
                message = "Проверка пройдена"
                print("KLANG_FAULTS PASS")
                return
            }
            if CommandLine.arguments.contains("--verify-library") {
                try await verifyLibrary(reopen: CommandLine.arguments.contains("--reopen"))
                message = "Проверка пройдена"
                print("KLANG_LIBRARY PASS")
                return
            }
            try await verify(long: false)
            try await verify(long: true)
            for _ in 0..<3 { try await verifyCodecs() }
            try await verifyPlayback()
            message = "Проверка пройдена"
            print("KLANG_DEVICE PASS")
        } catch {
            message = "Ошибка \(error)"
            print("KLANG_DEVICE FAIL \(error)")
        }
    }

    private func verifyLibrary(reopen: Bool) async throws {
        let fm = FileManager.default
        let key = "device-test-library"
        let id = reopen ? UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) : UUID()
        guard let id else { throw EngineProbeFailure.check("missing lab fixture") }
        let root = URL.applicationSupportDirectory.appending(path: "QueueTest-" + id.uuidString)
        let a = String(repeating: "a", count: 64)
        let b = String(repeating: "b", count: 64)
        let c = String(repeating: "c", count: 64)
        if !reopen {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            var tracks = try await Task.detached { try Self.fixtures(root, long: false) }.value
            try fm.copyItem(at: root.appending(path: b), to: root.appending(path: c))
            tracks.append(Track(id: c, filename: "signal.caf", title: "Third", artist: "Klang",
                                album: "Lab", duration: 2, added: Date()))
            for var track in tracks {
                track.metadataVersion = 2
                try JSONEncoder().encode(track).write(to: root.appending(path: track.id).appending(path: "track.json"))
            }
            var legacy = LibrarySettings()
            legacy.listening = Listening(entries: [a: .init(last: .now, count: 2)])
            try legacy.write(to: root)
            if !CommandLine.arguments.contains("--controls") { UserDefaults.standard.set(id.uuidString, forKey: key) }
        }
        let model = PrototypeModel(haptics: SilentWheelHaptics(), library: MusicLibrary(root: root))
        await model.load()
        let player = model.playback
        guard model.allTracks.count == 3, let store = model.deviceStore else {
            throw EngineProbeFailure.check(model.notice ?? "test library load")
        }
        func wait(_ condition: () -> Bool) async throws {
            let limit = ContinuousClock.now + .seconds(8)
            while !condition() {
                if let error = player.error { throw EngineProbeFailure.check(error) }
                guard ContinuousClock.now < limit else {
                    throw EngineProbeFailure.check("UI timeout \(player.elapsed), transitions \(player.session.boundaries)")
                }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        func count(_ id: String) -> Int { model.listening.entries[id]?.count ?? 0 }
        if CommandLine.arguments.contains("--controls") {
            defer { try? fm.removeItem(at: root) }
            model.settings.loop = .one
            model.playCollection(.snapshot([a,b,c]), startingAt: a)
            try await wait { player.session.boundaries == 1 }
            try require(player.current?.id == a && count(a) == 3, "repeat one")
            model.settings.loop = .off
            model.perform(.playNext(c))
            try await wait { player.current?.id == c }
            try require(count(a) == 4 && model.upcoming == [b], "play next")
            model.sleepTimer.set(.end, playback: player)
            try await wait { !player.playing }
            try require(player.error == nil && player.current?.id == c &&
                        model.sleepTimer.mode == .off && count(c) == 1 && count(b) == 0, "sleep end")
            model.playCollection(.snapshot([a,b,c]), startingAt: b)
            try await wait { player.elapsed > 0.3 }
            player.seek(1.75)
            try await wait { player.current?.id == c }
            try require(count(b) == 0, "seek credit")
            model.perform(.shuffle)
            try await wait { player.elapsed > 0.24 }
            try require(Set(model.queue.order) == Set([a,b,c]), "shuffle")
            try await model.stopForLibraryEdit()
            try require(player.error == nil && player.session.gaps == 0, "control gap")
            print("KLANG_LIBRARY repeat playNext sleepEnd seek shuffle PASS")
            return
        }
        if reopen {
            try require(model.queue.order == [a,c,b] && player.current?.id == b && !player.playing, "restore queue")
            try require(count(a) == 3 && count(c) == 1 && count(b) == 0, "restore counts")
            let pass = player.passID
            try require(pass != nil && player.elapsed > 0.6, "restore position")
            player.play()
            try await wait { !player.playing }
            if let error = player.error { throw EngineProbeFailure.check(error) }
            guard let pass, try await store.progress(pass)?.qualifiedAt != nil, count(b) == 1 else {
                throw EngineProbeFailure.check("resumed coverage")
            }
            print("KLANG_LIBRARY restored order=ACB samePass=true counts=3,1,1")
            await model.clearDeviceHistory()
            let reopened = PrototypeModel(haptics: SilentWheelHaptics(), library: MusicLibrary(root: root))
            await reopened.load()
            guard reopened.deviceStore != nil, reopened.listening.entries.isEmpty,
                  try await store.listeningSnapshot().isEmpty else { throw EngineProbeFailure.check("clear") }
            print("KLANG_LIBRARY clear persisted")
            try fm.removeItem(at: root)
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            try require(count(a) == 2, "legacy import")
            model.playCollection(.snapshot([a,b,c]), startingAt: a)
            try await wait { player.elapsed > 0.22 }
            model.moveQueued(from: 1, to: 0)
            try require(model.upcoming == [c,b], "queue edit")
            try await wait { player.elapsed > 1.32 }
            try require(count(a) == 2, "credit before 75 percent")
            try await wait { count(a) == 3 }
            try require(player.current?.id == a && player.elapsed >= 1.5, "credit latency")
            print("KLANG_LIBRARY threshold observed at " + String(player.elapsed))
            try await wait { player.current?.id == c }
            try await wait { player.current?.id == b && player.elapsed > 0.8 }
            try await model.stopForLibraryEdit()
            model.checkpoint()
            try require(player.session.boundaries == 2 && player.session.starts == 1, "one output graph")
            try require(count(a) == 3 && count(c) == 1 && count(b) == 0, "UI count")
            try require(model.queue.order == [a,c,b] && player.session.gaps == 0, "queue continuity")
            print("KLANG_LIBRARY live reorder=ACB graphs=1 boundaries=2 gaps=0 counts=3,1,0")
        }
    }


    private func verifyCodecs() async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setPreferredSampleRate(48000)
        try session.setPreferredIOBufferDuration(0.01)
        try session.setActive(true)
        defer { try? session.setActive(false) }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let tracks = try await Task.detached {
            let fixtures = try makeFixtures(in: root)
            print("KLANG_DEVICE MP3 \(fixtures.mp3Status)")
            return try fixtures.fixtures.dropLast().enumerated().map { index, item in
                let id = String(repeating: "0", count: 63) + String(index)
                let dir = root.appending(path: id)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
                let name = item.url.lastPathComponent
                try FileManager.default.moveItem(at: item.url, to: dir.appending(path: name))
                return Track(id: id, filename: name, title: item.name, artist: "Klang", album: "Codecs",
                    duration: Double(item.frames) / item.rate, added: Date(), albumArtist: "Klang",
                    trackNumber: index + 1, discNumber: 1)
            }
        }.value
        var queue = PlayQueue()
        queue.order = tracks.map(\.id)
        queue.source = .snapshot(queue.order)
        let store = try HistoryStore(url: root.appending(path: ".device.sqlite"), libraryID: UUID(), mode: .create)
        try await store.migrateLegacy([], migrationID: UUID(), coverageStart: Date())
        let graph = try DeviceGraph()
        defer { graph.destroy() }
        graph.setGain(0.06)
        let owner = try AudioLifecycleOwner(bridge: graph.bridge, maximumFrames: 1024, queue: queue,
            context: .init(currentID: tracks[0].id), tracks: tracks, root: root, store: store, utc: Date(),
            removeSettings: { _ in throw EngineProbeFailure.check("unexpected deletion") },
            stopGraph: { graph.stop() })
        owner.coordinator.holdOutput = { try graph.hold() }
        try await owner.open()
        do {
            try await owner.pump()
            try graph.start()
            let deadline = ContinuousClock.now + .seconds(9)
            while owner.coordinator.phase == .playing && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(4))
                try await owner.pump()
            }
            let boundaries = owner.coordinator.transport.boundaryCommits
            try await owner.close()
            var counts: [Int64] = []
            for track in tracks { counts.append(try await store.counter(track.id).count) }
            print("KLANG_DEVICE codecs=\(tracks.map(\.title)) boundaries=\(boundaries) credits=\(counts) internalGaps=\(owner.internalStarvationFrames) outputSilence=\(owner.gaps) \(graph.report)")
            guard graph.valid, owner.terminalDrained, boundaries == tracks.count - 1,
                  owner.internalStarvationFrames == 0, counts.allSatisfy({ $0 == 1 }) else {
                throw EngineProbeFailure.check("codec queue")
            }
        } catch {
            if !owner.terminalDrained { _ = try? await owner.close(failed: true) }
            throw error
        }
    }

    private func verifyPlayback() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let tracks = try await Task.detached { try Self.fixtures(root, long: false) }.value
        let playback = Playback()
        var advanced = false
        var credits = [String]()
        playback.onQualified = { credits.append($0) }
        playback.onAdvance = { _, automatic in advanced = automatic }
        playback.start(tracks[0], root: root)
        defer { playback.pause() }
        func wait(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(5)
            while !condition() {
                if let error = playback.error { throw EngineProbeFailure.check(error) }
                guard ContinuousClock.now < deadline else { throw EngineProbeFailure.check("Playback timeout") }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        try await wait { playback.elapsed > 0.3 }
        playback.pause()
        let paused = playback.elapsed
        try await Task.sleep(for: .milliseconds(120))
        try require(playback.elapsed == paused, "pause drift")
        playback.play()
        try await wait { playback.elapsed > paused + 0.1 }
        playback.seek(1.7)
        try await wait { advanced }
        try require(credits.isEmpty, "skip counted")
        advanced = false
        playback.start(tracks[1], root: root)
        try await wait { advanced }
        try require(credits == [tracks[1].id], "Playback count")
        print("KLANG_DEVICE Playback pause resume seek naturalEnd credits=0,1 PASS")
    }

    private func verify(long: Bool) async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setPreferredSampleRate(48000)
        try session.setPreferredIOBufferDuration(0.01)
        try session.setActive(true)
        defer { try? session.setActive(false) }
        print("KLANG_DEVICE rate=\(session.sampleRate) buffer=\(session.ioBufferDuration) route=\(session.currentRoute.outputs.map { $0.portType.rawValue })")
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let tracks = try await Task.detached { try Self.fixtures(root, long: long) }.value
        var queue = PlayQueue()
        queue.order = tracks.map(\.id)
        queue.source = .snapshot(queue.order)
        let store = try HistoryStore(url: root.appending(path: ".device.sqlite"), libraryID: UUID(), mode: .create)
        try await store.migrateLegacy([], migrationID: UUID(), coverageStart: Date())
        let graph = try DeviceGraph()
        defer { graph.destroy() }
        let owner = try AudioLifecycleOwner(bridge: graph.bridge, maximumFrames: 1024, queue: queue,
            context: .init(currentID: tracks[0].id), tracks: tracks, root: root, store: store, utc: Date(),
            removeSettings: { _ in throw EngineProbeFailure.check("unexpected deletion") },
            stopGraph: { graph.stop() })
        owner.coordinator.holdOutput = { try graph.hold() }
        try await owner.open()
        do {
            try await owner.pump()
            try graph.start()
            let deadline = ContinuousClock.now + .seconds(12)
            var step = 0
            let target: Int64 = long ? 179 * 48000 : 12000
            var seekStart = ContinuousClock.now
            while ContinuousClock.now < deadline {
                try Task.checkCancellation()
                try await owner.pump()
                let c = owner.coordinator
                if c.phase == .playing || c.phase == .invalidating || c.phase == .resuming { try graph.start() }
                let frame = c.transport.snapshot.source
                if c.phase == .stopped || c.phase == .stopping { throw EngineProbeFailure.check("transport stopped") }
                switch step {
                case 0 where frame > 16000 && c.phase == .playing:
                    try owner.request(.pause)
                case 1 where c.phase == .paused:
                    seekStart = .now
                    try owner.request(.seek(target), resume: false)
                case 2 where c.phase == .paused && frame == target:
                    try owner.request(.resume)
                case 3 where c.phase == .playing && frame > target:
                    print("KLANG_DEVICE seekToOutput=\(seekStart.duration(to: .now))")
                case 4 where !long && c.phase == .playing && frame > 48000:
                    guard try await store.counter(tracks[0].id).count == 0 else { throw EngineProbeFailure.check("early credit") }
                case 5 where !long && c.snapshot.context.currentID == tracks[1].id && frame > 24000:
                    guard try await store.counter(tracks[0].id).count == 1 else { throw EngineProbeFailure.check("first credit") }
                case 4 where long && c.phase == .paused && frame == 8640000,
                     6 where !long && c.phase == .paused && frame == 96000:
                    break
                default:
                    try await Task.sleep(for: .milliseconds(3))
                    continue
                }
                print("KLANG_DEVICE step=\(step) frame=\(frame) phase=\(c.phase)")
                step += 1
                if step == (long ? 5 : 7) { break }
            }
            try await owner.close()
            print("KLANG_DEVICE \(graph.report) drained=\(owner.terminalDrained) silenceIncludingTail=\(owner.starvationFrames) internalGaps=\(owner.internalStarvationFrames)")
            var counts: [Int64] = []
            for track in tracks { counts.append(try await store.counter(track.id).count) }
            print("KLANG_DEVICE credits=\(counts)")
            guard step == (long ? 5 : 7), graph.valid, owner.terminalDrained,
                  owner.internalStarvationFrames == 0, counts == (long ? [0] : [1, 1]) else {
                throw EngineProbeFailure.check("terminal state step \(step)")
            }
        } catch {
            if !owner.terminalDrained { _ = try? await owner.close(failed: true) }
            print("KLANG_DEVICE \(graph.report) phase=\(owner.coordinator.phase) notice=\(owner.coordinator.notice ?? "-")")
            throw error
        }
    }

    nonisolated static func fixtures(_ root: URL, long: Bool) throws -> [Track] {
        try (0..<(long ? 1 : 2)).map { index in
            let id = String(repeating: index == 0 ? "a" : "b", count: 64)
            let folder = root.appending(path: id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            let file = folder.appending(path: "signal.caf")
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2),
                  let data = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 96000),
                  let channels = data.floatChannelData else { throw EngineProbeFailure.check("format") }
            data.frameLength = 96000
            for i in 0..<96000 {
                let fade = Double(min(480, i, 95999 - i)) / 480
                let sample = Float(0.015 * fade * sin(Double(i) * 2 * .pi * Double(330 + index * 110) / 48000))
                channels[0][i] = sample
                channels[1][i] = sample
            }
            var settings = format.settings
            settings[AVLinearPCMIsNonInterleaved] = false
            let writer = try AVAudioFile(forWriting: file, settings: settings)
            for _ in 0..<(long ? 90 : 1) { try writer.write(from: data) }
            return Track(id: id, filename: file.lastPathComponent, title: "Signal", artist: "Klang",
                album: "Lab", duration: long ? 180 : 2, added: Date(), albumArtist: "Klang", trackNumber: index + 1, discNumber: 1)
        }
    }
}
