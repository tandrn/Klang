import XCTest
@testable import ClickWheelCore

final class NavigationTests: XCTestCase {
    func testSelectMenuRestoresSelectionAndClampsEdges() {
        var state = WheelState()
        XCTAssertTrue(state.scroll(by: 36))
        state.select()
        XCTAssertEqual(state.detail?.id, 37)
        XCTAssertFalse(state.scroll(by: 1))
        state.menu()
        XCTAssertNil(state.detail)
        XCTAssertEqual(state.selection, 36)
        XCTAssertTrue(state.scroll(by: 99))
        XCTAssertEqual(state.selection, 49)
        XCTAssertFalse(state.scroll(by: 1))
        XCTAssertTrue(state.scroll(by: -99))
        XCTAssertEqual(state.selection, 0)
        XCTAssertFalse(state.scroll(by: -1))
    }
}
