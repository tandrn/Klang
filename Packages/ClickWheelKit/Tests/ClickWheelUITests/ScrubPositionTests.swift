#if os(iOS)
import XCTest
@testable import ClickWheelUI

final class ScrubPositionTests: XCTestCase {
    func testTouchOnThumbPreservesTimeAndTapElsewhereSeeks() throws {
        var drag = try XCTUnwrap(ScrubPosition(start: 109, width: 300, duration: 120, elapsed: 40))
        XCTAssertEqual(drag.time, 40)
        drag.move(to: 159, verticalDistance: 8)
        XCTAssertEqual(drag.time, 60, accuracy: 0.001)
        let tap = try XCTUnwrap(ScrubPosition(start: 225, width: 300, duration: 120, elapsed: 40))
        XCTAssertEqual(tap.time, 90)
    }

    func testVerticalMotionChangesOnlySensitivity() throws {
        for sign: CGFloat in [-1, 1] {
            var drag = try XCTUnwrap(ScrubPosition(start: 150, width: 300, duration: 60, elapsed: 0))
            drag.move(to: 150, verticalDistance: sign * 140)
            XCTAssertTrue(drag.precise)
            XCTAssertEqual(drag.time, 30)
            drag.move(to: 200, verticalDistance: sign * 140)
            XCTAssertEqual(drag.time, 31, accuracy: 0.001)
            drag.move(to: 200, verticalDistance: 0)
            XCTAssertFalse(drag.precise)
            XCTAssertEqual(drag.time, 31, accuracy: 0.001)
            drag.move(to: 150, verticalDistance: 0)
            XCTAssertEqual(drag.time, 21, accuracy: 0.001)
        }
    }

    func testPrecisionOnLongRecordingAndBothEdges() throws {
        var drag = try XCTUnwrap(ScrubPosition(start: 150, width: 300, duration: 7200, elapsed: 3600))
        drag.move(to: 146, verticalDistance: 160)
        XCTAssertEqual(drag.time, 3599.9, accuracy: 0.001)
        drag.move(to: -12, verticalDistance: 0)
        XCTAssertEqual(drag.time, 0)
        drag.move(to: 320, verticalDistance: 0)
        XCTAssertEqual(drag.time, 7199.99, accuracy: 0.001)
        drag.move(to: 270, verticalDistance: 0)
        XCTAssertEqual(drag.time, 6479.99, accuracy: 0.001)
    }

    func testUnavailableRange() {
        XCTAssertNil(ScrubPosition(start: 0, width: 0, duration: 77, elapsed: 1))
        XCTAssertNil(ScrubPosition(start: 0, width: 280, duration: 0, elapsed: 0))
        XCTAssertNil(ScrubPosition(start: 0, width: 280, duration: .infinity, elapsed: 0))
    }

    func testReturningFromFineControlAtTheScreenEdgeDoesNotJump() throws {
        var drag = try XCTUnwrap(ScrubPosition(start: 150, width: 300, duration: 60, elapsed: 30))
        drag.move(to: 300, verticalDistance: 140)
        XCTAssertEqual(drag.time, 33, accuracy: 0.001)
        drag.move(to: 300, verticalDistance: 0)
        XCTAssertEqual(drag.time, 33, accuracy: 0.001)
    }
}
#endif
