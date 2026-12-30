import XCTest
import Foundation
@testable import ClickWheelCore

final class TouchSessionTests: XCTestCase {
    private let c = WheelConfiguration()
    private let radius = 100.0

    private func point(_ angle: Double, distance: Double = 80) -> WheelPoint {
        WheelPoint(x: distance * cos(angle * .pi / 180), y: distance * sin(angle * .pi / 180))
    }

    func testMenuTapAndCenterTap() {
        var session = WheelTouchSession()
        XCTAssertTrue(session.begin(point: point(-90), radius: radius, time: 0, configuration: c))
        XCTAssertEqual(session.end(point: point(-90), radius: radius, time: 0.1, configuration: c), .menu)
        let center = WheelPoint(x: 0, y: 0)
        XCTAssertTrue(session.begin(point: center, radius: radius, time: 1, configuration: c))
        XCTAssertEqual(session.end(point: center, radius: radius, time: 1.1, configuration: c), .select)
    }

    func testTwentyFastRevolutionsCannotBecomeMenuTap() {
        var session = WheelTouchSession()
        XCTAssertTrue(session.begin(point: point(-90), radius: radius, time: 0, configuration: c))
        var index = 0
        for i in 1...720 {
            let action = session.move(point: point(-90 + Double(i) * 10), radius: radius,
                                      time: Double(i) * 0.01, selection: index, count: 50, configuration: c)
            if case .scroll(let delta) = action { index += delta }
            XCTAssertNotEqual(action, .menu)
        }
        XCTAssertTrue(session.isRotating)
        XCTAssertEqual(session.end(point: point(-90), radius: radius, time: 7.21, configuration: c), .none)
    }

    func testCapturePersistsOutsideWheel() {
        var session = WheelTouchSession()
        XCTAssertTrue(session.begin(point: point(0), radius: radius, time: 0, configuration: c))
        let action = session.move(point: point(30, distance: 110), radius: radius,
                                  time: 0.1, selection: 10, count: 50, configuration: c)
        guard case .scroll(let delta) = action else { return XCTFail("Expected scroll outside the ring") }
        XCTAssertGreaterThan(delta, 0)
        XCTAssertTrue(session.isRotating)
    }

    func testSystemCancelClearsCaptureAndFutureTap() {
        var session = WheelTouchSession()
        XCTAssertTrue(session.begin(point: point(-90), radius: radius, time: 0, configuration: c))
        session.cancel()
        XCTAssertFalse(session.isPressed)
        XCTAssertEqual(session.end(point: point(-90), radius: radius, time: 0.1, configuration: c), .none)
        XCTAssertEqual(session.move(point: point(90), radius: radius, time: 0.2,
                                    selection: 10, count: 50, configuration: c), .none)
    }

    func testTransportZonesAndStartOutsideRing() {
        var session = WheelTouchSession()
        for (angle, expected) in [(0.0, WheelAction.next), (90, .playPause), (180, .previous), (45, .none)] {
            XCTAssertTrue(session.begin(point: point(angle), radius: radius, time: 0, configuration: c))
            XCTAssertEqual(session.end(point: point(angle), radius: radius, time: 0.1, configuration: c), expected)
        }
        XCTAssertFalse(session.begin(point: point(0, distance: 105), radius: radius, time: 1, configuration: c))
    }

    func testLongTapAndRadialDriftSuppressMenu() {
        var session = WheelTouchSession()
        XCTAssertTrue(session.begin(point: point(-90), radius: radius, time: 0, configuration: c))
        XCTAssertEqual(session.end(point: point(-90), radius: radius, time: 0.5, configuration: c), .none)
        XCTAssertTrue(session.begin(point: point(-90), radius: radius, time: 1, configuration: c))
        _ = session.move(point: point(-90, distance: 110), radius: radius, time: 1.1,
                         selection: 0, count: 50, configuration: c)
        XCTAssertEqual(session.end(point: point(-90), radius: radius, time: 1.2, configuration: c), .none)
    }
}
