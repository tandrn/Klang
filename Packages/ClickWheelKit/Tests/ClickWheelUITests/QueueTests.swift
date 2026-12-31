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

    func testArtworkPreviewMatchesManualSkipWithoutChangingQueue() {
        var settings = LibrarySettings()
        settings.shuffle = true
        settings.loop = .one
        var queue = PlayQueue()
        XCTAssertNil(queue.adjacent(to: nil, step: 1))
        for count in [1, 2, 5] {
            queue.rebuild(Array(songs.prefix(count)), current: "a", shuffle: true)
            if count > 2 { queue.playNext("d", after: "a") }
            let order = queue.order
            XCTAssertEqual(queue.adjacent(to: 0, step: -1), order.last)
            XCTAssertEqual(queue.adjacent(to: count - 1, step: 1), "a")
            XCTAssertEqual(queue.adjacent(to: 0, step: -count * 2 - 1), order.last)
            if count > 2 { XCTAssertEqual(queue.adjacent(to: 0, step: 1), "d") }
            for (index, id) in order.enumerated() {
                for step in [-1, 1] {
                    let preview = queue.adjacent(to: index, step: step)
                    XCTAssertEqual(preview, queue.target(current: id, step: step, automatic: false, settings: settings))
                }
            }
            XCTAssertEqual(queue.order, order)
            XCTAssertEqual(queue.target(current: order.last, step: 1, automatic: true, settings: settings), order.last)
            settings.loop = .off
            XCTAssertNil(queue.target(current: order.last, step: 1, automatic: true, settings: settings))
            settings.loop = .one
        }
    }
}
#endif
