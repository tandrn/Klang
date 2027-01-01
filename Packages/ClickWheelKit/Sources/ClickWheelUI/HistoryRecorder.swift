import Foundation

/// Control-side bounded retry queue. Audio callbacks use a separate preallocated
/// channel. One delivery owner consumes every report; no legacy writer fallback.
actor HistoryRecorder {
    struct Receipt: Sendable {
        let batchID: UUID
        let revision: Int64
    }

    struct Delivery: Sendable {
        var accepted = true
        var committed: [Receipt] = []
        var discarded: [UUID] = []
        var writeAttempts = 0
    }

    private let store: HistoryStore
    private let capacity: Int
    private let attemptsPerDrain: Int
    private var pending: [(batch: History.Batch, at: Date)] = []
    private var gap: History.Batch?
    private var flushing = false
    private(set) var notice: String?
    var bufferedBatches: Int { pending.count + (gap == nil ? 0 : 1) }

    init(store: HistoryStore, capacity: Int = 8, attemptsPerDrain: Int = 3) {
        self.store = store
        self.capacity = min(32, max(1, capacity))
        self.attemptsPerDrain = min(3, max(1, attemptsPerDrain))
    }

    /// Admission is not durability. Only committed receipts may advance a durable
    /// cursor. Overflow retains one explicit gap after the accepted FIFO prefix.
    @discardableResult
    func submit(_ batch: History.Batch, at now: Date,
                fault: HistoryStore.CommitFault = .none) async throws -> Delivery {
        try batch.validateSize()
        let accepted = pending.count < capacity && gap == nil
        if accepted { pending.append((batch, now)) }
        else {
            if gap == nil { gap = History.Batch(gaps: [.init(id: UUID(), at: now, reason: "bufferOverflow")]) }
            notice = "История временно неполна: буфер записи заполнен."
        }
        var delivery = await flush(fault: fault)
        delivery.accepted = accepted
        return delivery
    }

    /// Bounded work per explicit service call, with stable IDs on every retry.
    /// A failed head remains queued; subsequent owner calls may retry it. There is
    /// no timer or busy loop. This also resolves an unknown after-commit outcome.
    @discardableResult
    func flush(fault: HistoryStore.CommitFault = .none) async -> Delivery {
        var delivery = Delivery()
        guard !flushing else { return delivery }
        flushing = true
        defer { flushing = false }
        // Even concurrent submitters cannot extend this drain indefinitely.
        for _ in 0..<(capacity + 1) {
            guard let batch = pending.first?.batch ?? gap else { break }
            var finished = false
            for _ in 0..<attemptsPerDrain {
                delivery.writeAttempts += 1
                do {
                    let revision = try await store.write(batch, fault: fault)
                    delivery.committed.append(.init(batchID: batch.id, revision: revision))
                    finished = true
                } catch {
                    if error as? History.Failure == .deletedTrack, let discarded = pending.first,
                       discarded.batch.id == batch.id {
                        pending.removeFirst()
                        delivery.discarded.append(batch.id)
                        if gap == nil {
                            gap = History.Batch(gaps: [.init(id: UUID(), at: discarded.at, reason: "deletedCheckpoint")])
                        }
                        finished = true
                    } else { notice = "Не удалось сохранить историю прослушивания." }
                }
                if finished { break }
            }
            guard finished else { return delivery }
            if pending.first?.batch.id == batch.id { pending.removeFirst() }
            else if gap?.id == batch.id { gap = nil }
        }
        if pending.isEmpty && gap == nil { notice = nil }
        return delivery
    }
}
