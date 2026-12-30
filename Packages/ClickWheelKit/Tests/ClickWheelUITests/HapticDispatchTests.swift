#if os(iOS)
import XCTest
import ClickWheelCore
@testable import ClickWheelUI

@MainActor
private final class HapticSpy: WheelHaptics {
    var prepared = 0
    var selections = 0
    var buttons = 0
    var finished = 0
    func prepare() { prepared += 1 }
    func selectionChanged() { selections += 1 }
    func buttonPressed() { buttons += 1 }
    func finish() { finished += 1 }
}

final class HapticDispatchTests: XCTestCase {
    @MainActor
    func testOneHapticPerActualUpdateAndNonePastEdges() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for i in 0..<50 {
            let folder = root.appending(path: String(i))
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let track = Track(id: String(i), filename: "sound.wav", title: "Test", artist: "", album: "",
                              duration: 1, added: .now)
            try JSONEncoder().encode(track).write(to: folder.appending(path: "track.json"))
        }
        let spy = HapticSpy()
        let model = PrototypeModel(haptics: spy, library: MusicLibrary(root: root))
        await model.load()
        model.apply(.scroll(8))
        XCTAssertEqual(model.state.selection, 8)
        XCTAssertEqual(spy.selections, 1)
        model.apply(.scroll(100))
        XCTAssertEqual(model.state.selection, 49)
        XCTAssertEqual(spy.selections, 2)
        model.apply(.scroll(8))
        XCTAssertEqual(spy.selections, 2)
        model.apply(.scroll(-1))
        XCTAssertEqual(spy.selections, 3)
    }

    @MainActor
    func testPrepareAndCancellation() {
        let spy = HapticSpy()
        let model = PrototypeModel(haptics: spy)
        let p = WheelPoint(x: 0, y: -80)
        XCTAssertTrue(model.begin(p, radius: 100, time: 0))
        XCTAssertEqual(spy.prepared, 1)
        model.cancel()
        model.end(p, radius: 100, time: 0.1)
        XCTAssertEqual(spy.buttons, 0)
        XCTAssertEqual(spy.selections, 0)
        XCTAssertNil(model.pressedZone)
    }
}
#endif
