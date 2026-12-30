import XCTest
@testable import ClickWheelCore

final class GestureEngineTests: XCTestCase {
    private let defaults = WheelConfiguration()

    private func unaccelerated() -> WheelConfiguration {
        var c = WheelConfiguration()
        c.maximumGain = 1
        return c
    }

    func testSlowTravelOneItemPerStepAndStopsExactlyAt37() {
        var engine = WheelGestureEngine()
        var index = 0
        for _ in 0..<72 {
            index += engine.advance(deltaDegrees: 6, elapsed: 0.1, selection: index,
                                    count: 50, configuration: defaults)
        }
        XCTAssertEqual(index, 36)
        XCTAssertEqual(engine.advance(deltaDegrees: 0, elapsed: 1, selection: index,
                                      count: 50, configuration: defaults), 0)
    }

    func testEdgesClearRemainderAndReverseRespondsWithoutDeadTravel() {
        var engine = WheelGestureEngine()
        let c = unaccelerated()
        XCTAssertEqual(engine.advance(deltaDegrees: 20, elapsed: 0.1, selection: 48, count: 50, configuration: c), 1)
        XCTAssertEqual(engine.remainder, 0)
        XCTAssertEqual(engine.advance(deltaDegrees: 120, elapsed: 0.1, selection: 49, count: 50, configuration: c), 0)
        XCTAssertEqual(engine.remainder, 0)
        XCTAssertEqual(engine.advance(deltaDegrees: -12, elapsed: 0.1, selection: 49, count: 50, configuration: c), -1)
        engine.reset()
        XCTAssertEqual(engine.advance(deltaDegrees: -30, elapsed: 0.1, selection: 0, count: 50, configuration: c), 0)
        XCTAssertEqual(engine.advance(deltaDegrees: 12, elapsed: 0.1, selection: 0, count: 50, configuration: c), 1)
    }

    func testConfirmedReversalDiscardsPriorFraction() {
        var engine = WheelGestureEngine()
        let c = unaccelerated()
        XCTAssertEqual(engine.advance(deltaDegrees: 11, elapsed: 0.1, selection: 10, count: 50, configuration: c), 0)
        XCTAssertEqual(engine.advance(deltaDegrees: -3, elapsed: 0.1, selection: 10, count: 50, configuration: c), 0)
        XCTAssertEqual(engine.remainder, 3, accuracy: 1e-8)
        XCTAssertEqual(engine.advance(deltaDegrees: -9, elapsed: 0.1, selection: 10, count: 50, configuration: c), -1)
    }

    func testBoundaryJitterDoesNotDuplicateSteps() {
        var engine = WheelGestureEngine()
        let c = unaccelerated()
        XCTAssertEqual(engine.advance(deltaDegrees: 12, elapsed: 0.1, selection: 10, count: 50, configuration: c), 1)
        for _ in 0..<20 {
            XCTAssertEqual(engine.advance(deltaDegrees: -1, elapsed: 0.1, selection: 11, count: 50, configuration: c), 0)
            XCTAssertEqual(engine.advance(deltaDegrees: 1, elapsed: 0.1, selection: 11, count: 50, configuration: c), 0)
        }
        XCTAssertEqual(engine.remainder, 0, accuracy: 1e-8)
    }

    func testPauseDoesNotLoseSlowPartialTravelOrGenerateInertia() {
        var engine = WheelGestureEngine()
        XCTAssertEqual(engine.advance(deltaDegrees: 6, elapsed: 0.1, selection: 0, count: 50, configuration: defaults), 0)
        XCTAssertEqual(engine.advance(deltaDegrees: 0, elapsed: 1, selection: 0, count: 50, configuration: defaults), 0)
        XCTAssertEqual(engine.advance(deltaDegrees: 6, elapsed: 1, selection: 0, count: 50, configuration: defaults), 1)
    }

    func testAccelerationSmoothstepAndBoundedUpdates() {
        XCTAssertEqual(defaults.gain(at: 0), 1)
        XCTAssertEqual(defaults.gain(at: 90), 1)
        XCTAssertEqual(defaults.gain(at: 315), 2, accuracy: 1e-8)
        XCTAssertEqual(defaults.gain(at: 540), 3)
        XCTAssertEqual(defaults.gain(at: 1_000), 3)
        var engine = WheelGestureEngine()
        XCTAssertEqual(engine.advance(deltaDegrees: 120, elapsed: 0.01, selection: 10, count: 50, configuration: defaults), 8)
        XCTAssertLessThan(engine.remainder, defaults.degreesPerStep)
        XCTAssertEqual(engine.advance(deltaDegrees: 0, elapsed: 0.1, selection: 18, count: 50, configuration: defaults), 0)
    }

    func testAngleWrap() {
        XCTAssertEqual(WheelGestureEngine.shortestDelta(from: 179, to: -179), 2)
        XCTAssertEqual(WheelGestureEngine.shortestDelta(from: -179, to: 179), -2)
        XCTAssertEqual(WheelGestureEngine.shortestDelta(from: 359, to: 1), 2)
    }
}
