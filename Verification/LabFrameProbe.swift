#if os(iOS)
import UIKit

/// Included only in the isolated phone test copy. Never forces continuous refresh.
/// Fixed-size shared mapping survives XCTest terminating the app between scenarios.
@MainActor
final class LabFrameProbe {
    static let shared = LabFrameProbe()
    private let capacity = 24_000
    private let data: UnsafeMutablePointer<Double>
    private var count = 0

    private init?() {
        guard Bundle.main.bundleIdentifier == "com.danielzanyshov.KlangLab",
              let name = ProcessInfo.processInfo.environment["KLANG_LAB_CASE"],
              let test = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .first(where: { $0.hasPrefix("test") }) else { return nil }
        let folder = URL.documentsDirectory.appending(path: "FrameSamples")
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { return nil }
        let file = folder.appending(path: "\(test)-\(UUID().uuidString).bin")
        let fd = open(file.path, O_RDWR | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let slots = 2 + capacity * 3
        let bytes = slots * MemoryLayout<Double>.stride
        guard ftruncate(fd, off_t(bytes)) == 0,
              let base = mmap(nil, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0),
              base != MAP_FAILED else { return nil }
        data = base.bindMemory(to: Double.self, capacity: slots)
        data[1] = Date().timeIntervalSince1970 - CACurrentMediaTime()
    }

    func sample(_ info: UIUpdateInfo) {
        guard count < capacity else { return }
        let i = 2 + count * 3
        data[i] = CACurrentMediaTime()
        data[i+1] = info.estimatedPresentationTime
        data[i+2] = info.completionDeadlineTime
        count += 1
        data[0] = Double(count)
    }
}
#endif
