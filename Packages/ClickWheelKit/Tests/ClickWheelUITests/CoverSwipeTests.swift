#if os(iOS)
import XCTest
import ClickWheelCore
@testable import ClickWheelUI

final class CoverSwipeTests: XCTestCase {
    func testFlickHoldAndReversalInBothDirections() {
        for sign: CGFloat in [-1, 1] {
            let action: WheelAction = sign < 0 ? .next : .previous
            func result(_ distance: CGFloat, _ projection: CGFloat) -> WheelAction? {
                CoverSwipe.action(distance: sign * distance, projected: sign * projection, width: 350)
            }
            XCTAssertNil(result(14, 170))
            XCTAssertNil(result(38, 38))
            XCTAssertNil(result(38, -220))
            XCTAssertNil(result(112, -22))
            XCTAssertEqual(result(38, 170), action)
            XCTAssertEqual(result(112, 112), action)
        }
    }
}
#endif
