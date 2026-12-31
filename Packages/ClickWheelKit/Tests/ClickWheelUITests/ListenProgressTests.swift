import XCTest
@testable import ClickWheelUI

final class ListenProgressTests: XCTestCase {
    func testThresholdAndResume() throws {
        var pass = ListenProgress()
        XCTAssertFalse(pass.record(from: 0, to: 74.99, duration: 100))
        pass = try restored(pass)
        XCTAssertTrue(pass.record(from: 74.99, to: 75, duration: 100))
        pass = try restored(pass)
        XCTAssertFalse(pass.record(from: 75, to: 100, duration: 100))
        XCTAssertFalse(pass.record(from: 0, to: 100, duration: 100))
        var repeatPass = ListenProgress()
        XCTAssertTrue(repeatPass.record(from: 0, to: 3, duration: 4))
    }

    func testSeekAndOverlaps() {
        var pass = ListenProgress()
        XCTAssertFalse(pass.record(from: 99, to: 100, duration: 100))
        XCTAssertFalse(pass.record(from: 30, to: 74, duration: 100))
        XCTAssertFalse(pass.record(from: 30, to: 74, duration: 100))
        XCTAssertFalse(pass.record(from: 0, to: 22, duration: 100))
        XCTAssertFalse(pass.record(from: 60, to: 10, duration: 100))
        XCTAssertEqual(pass.remaining(100), 8)
        XCTAssertTrue(pass.record(from: 10, to: 34, duration: 100))
    }

    private func restored(_ pass: ListenProgress) throws -> ListenProgress {
        try JSONDecoder().decode(ListenProgress.self, from: JSONEncoder().encode(pass))
    }
}
