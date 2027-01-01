import AVFAudio
import Foundation

struct FrameMappingCase: Codable {
    let fixture: String
    let passRate: UInt32
    let durationFrames: Int64
    let qualificationFrame: Int64
    let seekRenders: Int
    let maximumSampleError: Float
}

struct FrameMappingReport: Codable {
    let scope: String
    let cases: [FrameMappingCase]
    let checks: [String]
}

func expectRejection(_ operation: () throws -> Void) throws {
    var rejected = false
    do { try operation() } catch { rejected = true }
    try require(rejected, "invalid input was accepted")
}

func verifyFrameArithmetic() throws {
    let digest = String(repeating: "a", count: 64)
    let domain = try PassFrameDomain(passID: UUID(), mediaSHA256: digest, sampleRate: 48_000,
                                     frameCount: Int64.max)
    for rate: UInt32 in [22_050, 44_100, 48_000, 88_200, 96_000, 192_000] {
        for other: UInt32 in [22_050, 44_100, 48_000, 88_200, 96_000, 192_000] {
            for frame: Int64 in [0, 1, 7, 97, 509, 997, 16_937, 270_001, 1_000_000_007] {
                // Independent small-integer oracle, without full-width arithmetic.
                let product = frame * Int64(other)
                let floor = product / Int64(rate)
                let ceil = floor + (product % Int64(rate) == 0 ? 0 : 1)
                let actualFloor = try PassFrameDomain.rescale(frame, from: rate, to: other, rounding: .down)
                let actualCeil = try PassFrameDomain.rescale(frame, from: rate, to: other, rounding: .up)
                try require(actualFloor == floor && actualCeil == ceil, "rational rate mapping mismatch")
            }
        }
    }
    let huge = Int64.max - 7
    let same = try PassFrameDomain.rescale(huge, from: 96_000, to: 96_000, rounding: .up)
    let reduced = try PassFrameDomain.rescale(huge, from: 96_000, to: 1, rounding: .down)
    try require(same == huge && reduced == huge / 96_000, "large integer mapping lost precision")
    try expectRejection { _ = try PassFrameDomain.rescale(huge, from: 1, to: 96_000, rounding: .up) }
    try expectRejection { _ = try PassFrameDomain.rescale(-1, from: 1, to: 1, rounding: .down) }
    try expectRejection { _ = try PassFrameDomain.rescale(1, from: 0, to: 1, rounding: .down) }
    try expectRejection { _ = try PassFrameDomain.rescale(1, from: 1, to: 0, rounding: .down) }
    let checkpoint = try PassCheckpoint(domain: domain, frame: huge)
    let decoded = try JSONDecoder().decode(PassCheckpoint.self, from: JSONEncoder().encode(checkpoint))
    try require(decoded == checkpoint, "checkpoint above 2^53 did not round-trip exactly")
    for duration: Int64 in 1...257 {
        let small = try PassFrameDomain(passID: UUID(), mediaSHA256: digest, sampleRate: 48_000, frameCount: duration)
        try require(small.qualificationFrames == (duration * 3 + 3) / 4, "75% rounding mismatch")
    }
    let small = try PassFrameDomain(passID: UUID(), mediaSHA256: digest, sampleRate: 48_000, frameCount: 10_001)
    let requests = try [small.position(seconds: -1), small.position(seconds: 0),
                        small.position(seconds: 97.25 / 48_000), small.position(seconds: small.durationSeconds),
                        small.position(seconds: Double.greatestFiniteMagnitude)]
    try require(requests == [0, 0, 97, 10_001, 10_001], "seconds request clamping/rounding")
    for invalid in [Double.nan, .infinity, -.infinity] {
        try expectRejection { _ = try small.position(seconds: invalid) }
    }
    try expectRejection { _ = try PassCheckpoint(domain: small, frame: -1) }
    try expectRejection { _ = try PassCheckpoint(domain: small, frame: 10_002) }
    let validJSON = String(decoding: try JSONEncoder().encode(PassCheckpoint(domain: small, frame: 123)), as: UTF8.self)
    for replacement in [validJSON.replacingOccurrences(of: "\"frame\":123", with: "\"frame\":-1"),
                        validJSON.replacingOccurrences(of: "\"sampleRate\":48000", with: "\"sampleRate\":0"),
                        validJSON.replacingOccurrences(of: "\"frameCount\":10001", with: "\"frameCount\":0"),
                        validJSON.replacingOccurrences(of: digest, with: "invalid")] {
        try require(replacement != validJSON, "malformed checkpoint test did not mutate JSON")
        try expectRejection { _ = try JSONDecoder().decode(PassCheckpoint.self, from: Data(replacement.utf8)) }
    }
}

/// Exercises the existing History coverage reducer with this exact pass domain.
/// No Recorder/SQLite delivery or timeline-to-UTC claims are made here.
func verifyPassCoverage(_ domain: PassFrameDomain) throws {
    let pass = History.Pass(id: domain.passID, track: .init(id: "fixture", title: "", artist: "", album: ""),
                            durationFrames: domain.frameCount, sampleRate: Double(domain.sampleRate))
    let threshold = domain.qualificationFrames
    var progress = History.Progress(pass: pass)
    let prefix = threshold / 2
    let suffix = (domain.frameCount - (threshold - 1 - prefix))..<domain.frameCount
    progress.ranges = History.union([0..<prefix, suffix, suffix])
    try require(History.qualificationOffset(source: suffix, progress: progress) == nil,
                "replaying a suffix after seek fabricated qualification")
    // Route/graph reset retains the exact source ranges and denominator.
    progress = try JSONDecoder().decode(History.Progress.self, from: JSONEncoder().encode(progress))
    try require(History.qualificationOffset(source: prefix..<(prefix + 1), progress: progress) == 1,
                "qualification moved from the exact first newly covered frame")
    progress.ranges = History.union(progress.ranges + [prefix..<(prefix + 1)])
    progress.qualifiedAt = Date(timeIntervalSince1970: 0)
    try require(History.qualificationOffset(source: 0..<domain.frameCount, progress: progress) == nil,
                "qualified pass counted again after restore")
}

/// A new offline graph models an epoch reset; its output tick restarts at zero,
/// while bridge sourceStart resumes at the original fixed pass position.
func renderSeek(_ prepared: PreparedPass, oracle: Oracle, checkpoint: PassCheckpoint,
                chunk: AVAudioFrameCount, injectCoordinateShift: Bool) throws -> Float {
    let reader = try PassPCMReader(prepared: prepared, checkpoint: checkpoint, chunk: chunk)
    let harness = try RenderHarness(rate: Double(prepared.domain.sampleRate))
    var confirmed = checkpoint.frame
    var decodedEOF = false
    var maximumError: Float = 0
    var coverage = History.Progress(pass: .init(id: prepared.domain.passID,
        track: .init(id: "rendered-fixture", title: "", artist: "", album: ""),
        durationFrames: prepared.domain.frameCount, sampleRate: Double(prepared.domain.sampleRate)))
    var qualificationFrame: Int64?
    while confirmed < prepared.domain.frameCount {
        while KlangProbePending(harness.bridge) < 4 && !decodedEOF {
            if let block = try reader.next() {
                guard let data = block.buffer.floatChannelData else { throw EngineProbeFailure.check("seek channels") }
                let sourceStart = UInt64(block.sourceRange.lowerBound) + (injectCoordinateShift ? 1 : 0)
                try require(KlangProbeEnqueue(harness.bridge, data[0] + block.offset, data[1] + block.offset,
                    UInt32(block.count), 1, sourceStart, 1), "seek enqueue failed")
            } else { decodedEOF = true }
        }
        let frames = AVAudioFrameCount(min(Int64(RenderHarness.quantum), prepared.domain.frameCount - confirmed))
        let spans = try harness.render(frames)
        try require(KlangProbeLostFrames(harness.bridge) == 0, "seek observation loss")
        guard let samples = harness.output.floatChannelData else { throw EngineProbeFailure.check("seek output channels") }
        for channel in 0..<2 {
            for frame in 0..<Int(frames) {
                let actual = samples[channel][frame]
                try require(actual.isFinite, "non-finite seek output")
                maximumError = max(maximumError, abs(actual - oracle.samples[channel][Int(confirmed) + frame]))
            }
        }
        let before = confirmed
        for span in spans {
            try require(span.kind == 1 && span.token == 1 && span.sourceStart == UInt64(confirmed) &&
                        span.outputStart == confirmed - checkpoint.frame, "confirmed pass coordinate mismatch")
            let range = confirmed..<(confirmed + Int64(span.frames))
            if let offset = History.qualificationOffset(source: range, progress: coverage) {
                qualificationFrame = confirmed + offset
                coverage.qualifiedAt = Date(timeIntervalSince1970: 0)
            }
            coverage.ranges = History.union(coverage.ranges + [range])
            confirmed += Int64(span.frames)
        }
        try require(confirmed == before + Int64(frames), "seek unconfirmed frames")
    }
    let final = try reader.next()
    try require(final == nil && reader.reachedEOF && reader.decodedPosition == prepared.domain.frameCount,
                "seek did not terminate at exact pass EOF")
    let expectedQualification = prepared.domain.frameCount - checkpoint.frame >= prepared.domain.qualificationFrames ?
        checkpoint.frame + prepared.domain.qualificationFrames : nil
    try require(qualificationFrame == expectedQualification, "rendered seek coverage qualified at wrong frame")
    let expectedRanges: [Range<Int64>] = checkpoint.frame < prepared.domain.frameCount ?
        [checkpoint.frame..<prepared.domain.frameCount] : []
    try require(coverage.ranges == expectedRanges, "discarded seek prefix entered coverage")
    let tail = try harness.render(64)
    try require(tail.allSatisfy { $0.kind == 2 }, "terminal seek credited EOF silence")
    for channel in 0..<2 {
        try require((0..<64).allSatisfy { harness.output.floatChannelData?[channel][$0] == 0 }, "nonzero seek EOF tail")
    }
    try require(maximumError <= 0.000_01, "seek PCM mismatch \(maximumError)")
    return maximumError
}

func verifyMediaIdentity(_ directory: URL, fixture: Fixture) throws {
    let prepared = try PreparedPass.prepare(url: fixture.url, rate: 48_000)
    let checkpoint = try PassCheckpoint(domain: prepared.domain, frame: 97)
    let relocated = directory.appending(path: "relocated.caf")
    try FileManager.default.copyItem(at: fixture.url, to: relocated)
    let moved = try PreparedPass.restore(url: relocated, checkpoint: checkpoint)
    try require(moved.domain == prepared.domain, "identical media at another URL lost pass identity")
    let size = try FileManager.default.attributesOfItem(atPath: relocated.path)[.size] as? NSNumber
    guard let size, size.uint64Value > 32 else { throw EngineProbeFailure.check("identity fixture size") }
    let handle = try FileHandle(forUpdating: relocated)
    // Change one Float32 payload sample, retaining a valid container and length.
    try handle.seek(toOffset: size.uint64Value - 16)
    try handle.write(contentsOf: Data([0, 0, 128, 62]))
    try handle.close()
    let changed = try PreparedPass.prepare(url: relocated, rate: 48_000, passID: prepared.domain.passID)
    try require(changed.domain.frameCount == prepared.domain.frameCount &&
                changed.domain.mediaSHA256 != prepared.domain.mediaSHA256, "same-length mutation test ineffective")
    try expectRejection { _ = try PreparedPass.restore(url: relocated, checkpoint: checkpoint) }
    try expectRejection { _ = try PassPCMReader(prepared: moved, checkpoint: checkpoint, chunk: 509) }
    try FileManager.default.removeItem(at: relocated)
    try expectRejection { _ = try PreparedPass.restore(url: relocated, checkpoint: checkpoint) }
    let empty = directory.appending(path: "empty.caf")
    do {
        let format = try AVAudioFile(forReading: fixture.url).processingFormat
        _ = try AVAudioFile(forWriting: empty, settings: format.settings)
    }
    try expectRejection { _ = try PreparedPass.prepare(url: empty, rate: 48_000) }
}

func verifyRestoreRejections(_ prepared: PreparedPass, otherURL: URL) throws {
    let checkpoint = try PassCheckpoint(domain: prepared.domain, frame: 97)
    try expectRejection { _ = try PreparedPass.restore(url: otherURL, checkpoint: checkpoint) }
    for (rate, count) in [(prepared.domain.sampleRate, prepared.domain.frameCount + 1),
                          (prepared.domain.sampleRate == 48_000 ? 44_100 : 48_000, prepared.domain.frameCount)] {
        let wrong = try PassFrameDomain(passID: prepared.domain.passID, mediaSHA256: prepared.domain.mediaSHA256,
                                        sampleRate: rate, frameCount: count)
        let bad = try PassCheckpoint(domain: wrong, frame: 97)
        try expectRejection { _ = try PreparedPass.restore(url: prepared.url, checkpoint: bad) }
        try expectRejection { _ = try PassPCMReader(prepared: prepared, checkpoint: bad, chunk: 509) }
    }
    let wrongPass = try PassFrameDomain(passID: UUID(), mediaSHA256: prepared.domain.mediaSHA256,
                                        sampleRate: prepared.domain.sampleRate, frameCount: prepared.domain.frameCount)
    try expectRejection {
        _ = try PassPCMReader(prepared: prepared, checkpoint: PassCheckpoint(domain: wrongPass, frame: 97), chunk: 509)
    }
    for chunk: AVAudioFrameCount in [0, 1025] {
        try expectRejection { _ = try PassPCMReader(prepared: prepared, checkpoint: checkpoint, chunk: chunk) }
    }
}

@main
enum FrameMappingProbe {
    static func main() {
        do {
            try verifyFrameArithmetic()
            let directory = URL.temporaryDirectory.appending(path: "klang-frame-fixtures-" + UUID().uuidString,
                                                             directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let generated = try makeFixtures(in: directory)
            try verifyMediaIdentity(directory, fixture: generated.fixtures[0])
            var cases: [FrameMappingCase] = []
            for fixture in generated.fixtures {
                _ = try verifyNativeDecode(fixture)
                for rate: UInt32 in [44_100, 48_000, 96_000] {
                    let prepared = try PreparedPass.prepare(url: fixture.url, rate: rate)
                    guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 2) else {
                        throw EngineProbeFailure.check("mapping format")
                    }
                    let oracle = try makeOracle(fixture, format: format)
                    try require(prepared.domain.frameCount == oracle.count, "preflight duration changed")
                    try verifyPassCoverage(prepared.domain)
                    try verifyRestoreRejections(prepared, otherURL: generated.fixtures[fixture.name == generated.fixtures[0].name ? 1 : 0].url)
                    let end = prepared.domain.frameCount
                    let threshold = prepared.domain.qualificationFrames
                    let positions: [Int64] = [0, 1, 96, 97, 508, 509, 997, 1024, threshold - 1, threshold, end - 1, end]
                    var maximumError: Float = 0
                    var renders = 0
                    for position in positions {
                        let checkpoint = try PassCheckpoint(domain: prepared.domain, frame: position)
                        let saved = try JSONEncoder().encode(checkpoint)
                        let restored = try JSONDecoder().decode(PassCheckpoint.self, from: saved)
                        let reopened = try PreparedPass.restore(url: fixture.url, checkpoint: restored)
                        // Route scheduling bounds are derived anew from the saved
                        // endpoint. The durable position and denominator stay fixed.
                        for routeRate: UInt32 in [96_000, 44_100, 48_000, 96_000, 44_100] {
                            let bounds = try reopened.domain.boundaryBounds(position, atRate: routeRate)
                            try require(bounds.upperBound - bounds.lowerBound <= 1 && restored == checkpoint &&
                                        reopened.domain == prepared.domain, "route planning mutated pass coordinates")
                        }
                        for chunk: AVAudioFrameCount in [509, 1024] {
                            maximumError = max(maximumError, try renderSeek(reopened, oracle: oracle, checkpoint: restored,
                                chunk: chunk, injectCoordinateShift: CommandLine.arguments.contains("--inject-coordinate-shift")))
                            renders += 1
                        }
                    }
                    cases.append(FrameMappingCase(fixture: fixture.name, passRate: rate, durationFrames: end,
                        qualificationFrame: threshold, seekRenders: renders, maximumSampleError: maximumError))
                }
            }
            let report = FrameMappingReport(scope: "Offline fixed-pass PCM replay; route planning only, no realtime routes or durable history delivery",
                cases: cases, checks: ["exact EOF preflight before pass creation", "seek/JSON restore/graph epoch reset PCM and source coordinates",
                    "integer rate bounds and overflow, checkpoint validation above 2^53", "existing History coverage reducer: 75% unique frames",
                    "changed media including same-length payload/rate/duration/pass identity rejected",
                    "relocated identical media accepted; missing/empty source rejected", generated.mp3Status])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(report), as: UTF8.self))
        } catch {
            FileHandle.standardError.write(Data(("FrameMappingProbe failed: \(error)\n").utf8))
            exit(1)
        }
    }
}
