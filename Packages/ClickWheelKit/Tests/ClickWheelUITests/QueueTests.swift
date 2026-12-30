#if os(iOS)
import XCTest
@testable import ClickWheelUI

final class QueueTests: XCTestCase {
    private let songs = ["a","b","c","d","e"].map {
        Track(id: $0, filename: $0, title: $0, artist: "Band", album: "Album", duration: 1, added: .now)
    }

    func testInsertAcrossSourcesAndSync() {
        var queue = PlayQueue()
        let settings = LibrarySettings()
        let source = Array(songs.prefix(3))
        queue.rebuild(source, current: "b", shuffle: false)
        queue.playNext("d", after: "b")
        queue.playNext("d", after: "b")
        XCTAssertEqual(queue.order, ["a", "b", "d", "c"])
        XCTAssertEqual(queue.target(current: "b", step: 1, automatic: true, settings: settings), "d")
        queue.sync(source, library: songs, current: "b", shuffle: false)
        XCTAssertEqual(queue.upcoming(after: "b", settings: settings), ["d","c"])
        queue.sync(source, library: source, current: "b", shuffle: false)
        XCTAssertEqual(queue.order, ["a","b","c"])
    }

    func testReorderDoesNotRestartOrLoseHistory() {
        var queue = PlayQueue()
        var settings = LibrarySettings()
        queue.rebuild(songs, current: "b", shuffle: false)
        queue.move(from: 2, to: 0, current: "b", settings: settings)
        queue.sync(songs, library: songs, current: "b", shuffle: false)
        XCTAssertEqual(queue.order, ["a","b","e","c","d"])
        XCTAssertEqual(queue.target(current: "b", step: -1, automatic: false, settings: settings), "a")
        XCTAssertEqual(queue.target(current: "b", step: 1, automatic: true, settings: settings), "e")
        settings.loop = .all
        XCTAssertEqual(queue.upcoming(after: "d", settings: settings), ["a","b","e","c"])
        queue.move(from: 2, to: 0, current: "d", settings: settings)
        XCTAssertEqual(queue.target(current: "d", step: 1, automatic: true, settings: settings), "e")
        settings.loop = .one
        XCTAssertEqual(queue.target(current: "d", step: 1, automatic: true, settings: settings), "d")
    }

    func testShuffleKeepsExplicitNext() {
        var queue = PlayQueue()
        let source = Array(songs.prefix(3))
        queue.rebuild(source, current: "c", shuffle: false)
        queue.playNext("d", after: "c")
        queue.changeShuffle(source, current: "c", shuffle: true)
        XCTAssertEqual(queue.order.prefix(2), ["c","d"])
        queue.changeShuffle(source, current: "c", shuffle: false)
        XCTAssertEqual(queue.order, ["a","b","c","d"])
    }
}
#endif
