import Foundation
import XCTest
@testable import ClickWheelUI

final class TransportTransitionTests: XCTestCase {
    private typealias Transport = TransportTransition<[String]>
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// No audio, clock, tasks or sleeps: delivery order is controlled by each test.
    private struct FakeRenderer {
        var scheduled: [Transport.RenderStart] = []
        var cancelled: [UUID] = []

        mutating func schedule(_ start: Transport.RenderStart) { scheduled.append(start) }
        mutating func cancel(_ token: UUID?) {
            if let token { cancelled.append(token) }
        }
        func firstPositiveFrame(_ index: Int) -> Transport.RenderStart { scheduled[index] }
    }

    private func transport(sleep: Transport.SleepPolicy = .off) -> Transport {
        Transport(queue: ["a", "b", "c"], context: .init(currentID: "a", sleep: sleep))
    }

    private func schedule(_ transport: inout Transport, _ renderer: inout FakeRenderer,
                          advance: Transport.Advance = .automatic,
                          candidate: String = "b") throws -> Transport.Plan {
        let plan = try XCTUnwrap(transport.prepare(advance: advance, at: now) { _, _, _ in candidate })
        XCTAssertTrue(transport.ready(token: plan.token))
        renderer.schedule(try XCTUnwrap(transport.schedule(token: plan.token, at: now)))
        return plan
    }

    func testPrepareRetainsOneSelectionAndFullProposedQueueUntilFirstFrame() throws {
        var transport = transport()
        var renderer = FakeRenderer()
        let initial = transport.snapshot
        var calls = 0
        let prepared = try XCTUnwrap(transport.prepare(at: now) { queue, _, _ in
            calls += 1
            queue = ["c", "a", "b"]
            return "c"
        })
        for _ in 0..<4 {
            let preview = transport.prepare(at: now) { _, _, _ in
                XCTFail("Selection must not run for another preview")
                return "b"
            }
            XCTAssertEqual(preview?.token, prepared.token)
            XCTAssertEqual(preview?.candidateID, "c")
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(transport.queue, ["a", "b", "c"])
        XCTAssertEqual(transport.context.currentID, "a")
        XCTAssertTrue(transport.isCurrent(initial))
        XCTAssertNil(transport.schedule(token: prepared.token, at: now))
        let premature = Transport.RenderStart(token: prepared.token,
            generations: prepared.context.generations, candidateID: "c")
        XCTAssertNil(transport.commit(premature, at: now))
        XCTAssertTrue(transport.ready(token: prepared.token))
        XCTAssertFalse(transport.ready(token: prepared.token))
        renderer.schedule(try XCTUnwrap(transport.schedule(token: prepared.token, at: now)))
        XCTAssertNil(transport.schedule(token: prepared.token, at: now))
        XCTAssertEqual(transport.context.currentID, "a") // Scheduled is not rendered.
        let rendered = try XCTUnwrap(transport.commit(renderer.firstPositiveFrame(0), at: now))
        XCTAssertEqual(rendered.queue, ["c", "a", "b"])
        XCTAssertEqual(rendered.context.currentID, "c")
        XCTAssertFalse(transport.isCurrent(initial))
        XCTAssertTrue(transport.isCurrent(rendered))
        XCTAssertNil(transport.commit(renderer.firstPositiveFrame(0), at: now))
    }

    func testCancelAndLateDecoderCallbacksCannotAffectReplacementPlan() throws {
        var transport = transport()
        var renderer = FakeRenderer()
        let old = try schedule(&transport, &renderer)
        renderer.cancel(transport.cancel(token: old.token))
        let next = try XCTUnwrap(transport.prepare(at: now) { _, _, _ in "c" })
        XCTAssertNil(transport.cancel(token: old.token))
        XCTAssertFalse(transport.ready(token: old.token))
        XCTAssertNil(transport.schedule(token: old.token, at: now))
        XCTAssertNil(transport.commit(renderer.firstPositiveFrame(0), at: now))
        XCTAssertEqual(transport.plan?.token, next.token)
        XCTAssertEqual(transport.context.currentID, "a")
        XCTAssertEqual(renderer.cancelled, [old.token])
    }

    func testChangedAdvanceRequiresExplicitRendererCancellation() throws {
        var transport = transport()
        var renderer = FakeRenderer()
        let old = try schedule(&transport, &renderer)
        XCTAssertNil(transport.prepare(advance: .previous, at: now) { _, _, _ in
            XCTFail("A changed command must cancel old scheduled work first")
            return "c"
        })
        XCTAssertEqual(transport.plan?.token, old.token)
        renderer.cancel(transport.cancel())
        let next = try schedule(&transport, &renderer, advance: .previous, candidate: "c")
        XCTAssertNotEqual(next.token, old.token)
        XCTAssertEqual(renderer.cancelled, [old.token])
        XCTAssertNil(transport.commit(renderer.firstPositiveFrame(0), at: now))
        XCTAssertEqual(transport.commit(renderer.firstPositiveFrame(1), at: now)?.context.currentID, "c")
    }

    func testDecoderFailureAndNoCandidatePreserveLiveState() throws {
        var transport = transport()
        let old = transport.snapshot
        XCTAssertNil(transport.prepare(at: now) { queue, _, _ in queue.removeAll(); return nil })
        XCTAssertEqual(transport.queue, old.queue)
        let plan = try XCTUnwrap(transport.prepare(at: now) { queue, _, _ in
            queue.reverse()
            return "c"
        })
        XCTAssertEqual(transport.cancel(token: plan.token), plan.token)
        XCTAssertFalse(transport.ready(token: plan.token))
        XCTAssertEqual(transport.queue, old.queue)
        XCTAssertTrue(transport.isCurrent(old))
    }

    func testSemanticChangesRejectEveryOldCompletionAndPreserveNewQueue() throws {
        let changes: [(String, (inout Transport.Context, inout [String]) -> Void)] = [
            ("queue edit", { $0.generations.queue = UUID(); $1 = ["a", "c", "b"] }),
            ("source edit", { $0.generations.queue = UUID(); $1 = ["a", "x"] }),
            ("candidate deleted", { $0.generations.library = UUID(); $1 = ["a", "c"] }),
            ("current deleted", { $0.currentID = nil; $0.generations.library = UUID(); $1 = ["b", "c"] }),
            ("shuffle", { $0.shuffle.toggle(); _ = $1 }),
            ("repeat", { $0.repeatMode = .one; _ = $1 }),
            ("sleep end", { $0.sleep = .endOfTrack; _ = $1 }),
            ("sleep deadline", { $0.sleep = .deadline(self.now.addingTimeInterval(3)); _ = $1 }),
            ("pause", { $0.playing = false; _ = $1 }),
            ("seek or route reset", { $0.generations.transport = UUID(); _ = $1 })
        ]
        for (name, change) in changes {
            var transport = transport()
            var renderer = FakeRenderer()
            let old = try schedule(&transport, &renderer)
            var context = transport.context
            var queue = transport.queue
            change(&context, &queue)
            renderer.cancel(transport.replace(queue: queue, context: context))
            XCTAssertEqual(renderer.cancelled, [old.token], name)
            XCTAssertFalse(transport.ready(token: old.token), name)
            XCTAssertNil(transport.schedule(token: old.token, at: now), name)
            XCTAssertNil(transport.commit(renderer.firstPositiveFrame(0), at: now), name)
            XCTAssertEqual(transport.queue, queue, name)
            XCTAssertEqual(transport.context.currentID, context.currentID, name)
            XCTAssertNil(transport.plan, name)
        }
    }

    func testReusingExternalGenerationCannotResurrectCancelledPlanOrSnapshot() throws {
        var transport = transport()
        var renderer = FakeRenderer()
        let original = transport.snapshot
        _ = try schedule(&transport, &renderer)
        renderer.cancel(transport.replace(queue: original.queue, context: original.context))
        XCTAssertFalse(transport.isCurrent(original))
        XCTAssertNotEqual(transport.context.generations.transport, original.context.generations.transport)
        XCTAssertNil(transport.commit(renderer.firstPositiveFrame(0), at: now))
    }

    func testSleepEndBlocksAutomaticIncludingRepeatButAllowsManualSkip() throws {
        for mode: Transport.RepeatMode in [.off, .all, .one] {
            var transport = transport(sleep: .endOfTrack)
            var context = transport.context
            context.repeatMode = mode
            transport.replace(queue: transport.queue, context: context)
            XCTAssertNil(transport.prepare(at: now) { _, _, _ in
                XCTFail("Sleep end must not select a neighbor or repeat")
                return "a"
            })
            var renderer = FakeRenderer()
            _ = try schedule(&transport, &renderer, advance: .next)
            XCTAssertEqual(transport.commit(renderer.firstPositiveFrame(0), at: now)?.context.currentID, "b")
        }
    }

    func testDeadlineIsCheckedAtPrepareScheduleAndRenderBoundary() throws {
        let deadline = now.addingTimeInterval(1)
        var expired = transport(sleep: .deadline(now))
        XCTAssertNil(expired.prepare(at: now) { _, _, _ in XCTFail("Expired"); return "b" })
        var beforeSchedule = transport(sleep: .deadline(deadline))
        let plan = try XCTUnwrap(beforeSchedule.prepare(at: now) { _, _, _ in "b" })
        XCTAssertTrue(beforeSchedule.ready(token: plan.token))
        XCTAssertNil(beforeSchedule.schedule(token: plan.token, at: deadline))
        XCTAssertEqual(beforeSchedule.context.currentID, "a")
        XCTAssertNil(beforeSchedule.schedule(token: plan.token, at: now))
        XCTAssertEqual(beforeSchedule.cancel(), plan.token)
        var beforeRender = transport(sleep: .deadline(deadline))
        var renderer = FakeRenderer()
        let scheduled = try schedule(&beforeRender, &renderer)
        XCTAssertNil(beforeRender.commit(renderer.firstPositiveFrame(0), at: deadline))
        XCTAssertEqual(beforeRender.context.currentID, "a")
        XCTAssertNil(beforeRender.commit(renderer.firstPositiveFrame(0), at: now))
        renderer.cancel(beforeRender.cancel())
        XCTAssertEqual(renderer.cancelled, [scheduled.token])
    }

    func testPauseAndResumeRequireNewPreparation() throws {
        var transport = transport()
        var renderer = FakeRenderer()
        let old = try schedule(&transport, &renderer)
        var context = transport.context
        context.playing = false
        renderer.cancel(transport.replace(queue: transport.queue, context: context))
        XCTAssertNil(transport.prepare(at: now) { _, _, _ in XCTFail("Paused"); return "b" })
        context.playing = true
        transport.replace(queue: transport.queue, context: context)
        let next = try schedule(&transport, &renderer)
        XCTAssertNotEqual(next.token, old.token)
        XCTAssertNil(transport.commit(renderer.firstPositiveFrame(0), at: now))
        XCTAssertEqual(transport.commit(renderer.firstPositiveFrame(1), at: now)?.context.currentID, "b")
    }

    func testWrongRenderIdentityDoesNotConsumeValidScheduledPlan() throws {
        var transport = transport()
        var renderer = FakeRenderer()
        let plan = try schedule(&transport, &renderer)
        let wrongCandidate = Transport.RenderStart(token: plan.token,
            generations: plan.context.generations, candidateID: "c")
        let wrongGeneration = Transport.RenderStart(token: plan.token,
            generations: .init(), candidateID: "b")
        XCTAssertNil(transport.commit(wrongCandidate, at: now))
        XCTAssertNil(transport.commit(wrongGeneration, at: now))
        XCTAssertEqual(transport.commit(renderer.firstPositiveFrame(0), at: now)?.context.currentID, "b")
    }

    func testCommandBeforeBoundaryWinsAndCommandAfterBoundaryUsesRenderedCurrent() throws {
        var transport = transport()
        var renderer = FakeRenderer()
        let old = try schedule(&transport, &renderer)
        // A manual selection reaches the owner before the first rendered frame.
        var context = transport.context
        context.currentID = "c"
        renderer.cancel(transport.replace(queue: transport.queue, context: context))
        XCTAssertEqual(renderer.cancelled, [old.token])
        XCTAssertNil(transport.commit(renderer.firstPositiveFrame(0), at: now))
        XCTAssertEqual(transport.context.currentID, "c")

        // Another transition renders before UI delivery. Next must use actual "a".
        _ = try schedule(&transport, &renderer, candidate: "a")
        let delayedUI = try XCTUnwrap(transport.commit(renderer.firstPositiveFrame(1), at: now))
        let next = try XCTUnwrap(transport.prepare(advance: .next, at: now) { _, context, advance in
            XCTAssertEqual(context.currentID, "a")
            XCTAssertEqual(advance, .next)
            return "b"
        })
        XCTAssertTrue(transport.ready(token: next.token))
        renderer.schedule(try XCTUnwrap(transport.schedule(token: next.token, at: now)))
        let currentUI = try XCTUnwrap(transport.commit(renderer.firstPositiveFrame(2), at: now))
        XCTAssertFalse(transport.isCurrent(delayedUI))
        XCTAssertTrue(transport.isCurrent(currentUI))
        XCTAssertEqual(currentUI.context.currentID, "b")
        XCTAssertNil(transport.commit(renderer.firstPositiveFrame(1), at: now))
    }
}
