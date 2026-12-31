#if os(iOS)
import Foundation
import XCTest
@testable import ClickWheelUI

final class PlayQueueTransitionTests: XCTestCase {
    private typealias Transport = TransportTransition<PlayQueue>
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let songs = ["a", "b", "c", "d"].map {
        Track(id: $0, filename: $0, title: $0, artist: "Band", album: "Album", duration: 1, added: .now)
    }

    private func queue() -> PlayQueue {
        var queue = PlayQueue()
        queue.source = .snapshot(["a", "b", "c"])
        queue.rebuild(Array(songs.prefix(3)), current: "a", shuffle: false)
        return queue
    }

    private func encoded(_ queue: PlayQueue) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(queue)
    }

    private func render(_ transport: inout Transport, plan: Transport.Plan) throws -> Transport.Snapshot {
        XCTAssertTrue(transport.ready(token: plan.token))
        let receipt = try XCTUnwrap(transport.schedule(token: plan.token, at: now))
        return try XCTUnwrap(transport.commit(receipt, at: now))
    }

    func testShuffleCycleKeepsOnePermutationAndAllQueueMetadata() throws {
        var queue = queue()
        queue.playNext("d", after: "b")
        let before = try encoded(queue)
        var transport = Transport(queue: queue, context: .init(currentID: "c", shuffle: true, repeatMode: .all))
        let plan = try XCTUnwrap(transport.prepare(at: now))
        XCTAssertNotEqual(plan.candidateID, "c")
        XCTAssertEqual(Set(plan.proposedQueue.order), Set(["a", "b", "c", "d"]))
        for _ in 0..<20 {
            let preview = try XCTUnwrap(transport.prepare(at: now))
            XCTAssertEqual(preview.token, plan.token)
            XCTAssertEqual(preview.candidateID, plan.candidateID)
            XCTAssertEqual(preview.proposedQueue.order, plan.proposedQueue.order)
        }
        XCTAssertEqual(try encoded(transport.queue), before)
        XCTAssertEqual(transport.context.currentID, "c")
        let snapshot = try render(&transport, plan: plan)
        XCTAssertEqual(try encoded(snapshot.queue), try encoded(plan.proposedQueue))
        XCTAssertEqual(snapshot.queue.source, queue.source)
        var committed = snapshot.queue
        committed.sync(Array(songs.prefix(3)), library: songs, current: plan.candidateID, shuffle: true)
        XCTAssertTrue(committed.order.contains("d"), "Explicitly inserted track survives sync after commit")
    }

    func testManualNextAndPreviousBypassRepeatOneAndNeverReshuffle() throws {
        for mode: Transport.RepeatMode in [.off, .all, .one] {
            for advance: Transport.Advance in [.next, .previous] {
                let current = advance == .next ? "c" : "a"
                let expected = advance == .next ? "a" : "c"
                var transport = Transport(queue: queue(), context: .init(
                    currentID: current, shuffle: true, repeatMode: mode))
                let before = try encoded(transport.queue)
                let plan = try XCTUnwrap(transport.prepare(advance: advance, at: now))
                XCTAssertEqual(plan.candidateID, expected)
                let snapshot = try render(&transport, plan: plan)
                XCTAssertEqual(snapshot.context.currentID, expected)
                XCTAssertEqual(try encoded(snapshot.queue), before)
            }
        }
    }

    func testAutomaticEndWithoutRepeatHasNoCandidateOrQueueMutation() throws {
        var transport = Transport(queue: queue(), context: .init(currentID: "c", shuffle: true))
        let before = try encoded(transport.queue)
        XCTAssertNil(transport.prepare(at: now))
        XCTAssertEqual(try encoded(transport.queue), before)
        XCTAssertEqual(transport.context.currentID, "c")
        XCTAssertNil(transport.plan)
        var empty = Transport(queue: PlayQueue(), context: .init(currentID: "a"))
        XCTAssertNil(empty.prepare(at: now))
    }

    func testRepeatOneUsesFreshTokenForEachRenderedPass() throws {
        var transport = Transport(queue: queue(), context: .init(currentID: "b", repeatMode: .one))
        let first = try XCTUnwrap(transport.prepare(at: now))
        XCTAssertEqual(first.candidateID, "b")
        let oldGeneration = transport.context.generations.transport
        _ = try render(&transport, plan: first)
        let second = try XCTUnwrap(transport.prepare(at: now))
        XCTAssertEqual(second.candidateID, "b")
        XCTAssertNotEqual(first.token, second.token)
        XCTAssertNotEqual(oldGeneration, transport.context.generations.transport)
        XCTAssertEqual(transport.queue.order, ["a", "b", "c"])
    }

    func testQueueEditAfterSchedulingCannotBeOverwrittenByOldPermutation() throws {
        var transport = Transport(queue: queue(), context: .init(currentID: "c", shuffle: true, repeatMode: .all))
        let old = try XCTUnwrap(transport.prepare(at: now))
        XCTAssertTrue(transport.ready(token: old.token))
        let lateReceipt = try XCTUnwrap(transport.schedule(token: old.token, at: now))
        var edited = transport.queue
        edited.playNext("d", after: "c")
        XCTAssertEqual(transport.replace(queue: edited, context: transport.context), old.token)
        XCTAssertNil(transport.commit(lateReceipt, at: now))
        XCTAssertEqual(transport.queue.order, ["a", "b", "c", "d"])
        let next = try XCTUnwrap(transport.prepare(at: now))
        XCTAssertEqual(next.candidateID, "d")
    }
}
#endif
