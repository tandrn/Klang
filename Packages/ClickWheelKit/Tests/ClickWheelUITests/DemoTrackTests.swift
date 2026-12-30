#if os(iOS)
import XCTest
import ClickWheelCore
@testable import ClickWheelUI

final class DemoTrackTests: XCTestCase {
    func testDemoLibraryHasBothImageSizes() {
        let tracks = WheelState().items.map(DemoTrack.init)
        XCTAssertEqual(Set(tracks.map(\.title)).count, 50)
        for track in tracks {
            XCTAssertNotNil(track.image(thumbnail: true)?.cgImage)
            XCTAssertNotNil(track.image(thumbnail: false)?.cgImage)
        }
    }
}
#endif
