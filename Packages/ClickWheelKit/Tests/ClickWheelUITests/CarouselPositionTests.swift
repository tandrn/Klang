import XCTest
@testable import ClickWheelUI

final class CarouselPositionTests: XCTestCase {
    func testCenterFollowsTheNearestCoverInBothDirections() {
        let positions: [CGFloat] = [2, 2.49, 2.5, 2.86, 2.48, 1.49]
        XCTAssertEqual(positions.compactMap { CarouselPosition($0, count: 8)?.center },
                       [2, 2, 3, 3, 2, 1])
    }

    func testFastScrollKeepsOnlyNeighborsOfTheVisibleCenter() throws {
        for value: CGFloat in [12.4, 7_200.6, 250.3, 98_000.1] {
            let frame = try XCTUnwrap(CarouselPosition(value, count: 100_000))
            XCTAssertEqual(frame.value, value)
            XCTAssertEqual(frame.visible, (frame.center - 4)..<(frame.center + 5))
        }
    }

    func testBoundsAfterLibraryChanges() throws {
        let start = try XCTUnwrap(CarouselPosition(-0.2, count: 20))
        XCTAssertEqual(start.value, 0)
        XCTAssertEqual(start.visible, 0..<5)
        let end = try XCTUnwrap(CarouselPosition(36, count: 7))
        XCTAssertEqual(end.value, 6)
        XCTAssertEqual(end.visible, 2..<7)
        XCTAssertEqual(CarouselPosition(0.5, count: 1)?.visible, 0..<1)
        XCTAssertNil(CarouselPosition(0, count: 0))
        XCTAssertNil(CarouselPosition(.nan, count: 3))
    }
}
