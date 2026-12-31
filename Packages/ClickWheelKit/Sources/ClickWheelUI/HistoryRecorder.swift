import Foundation

/// Control-side bounded retry queue. Audio callbacks must use a separate preallocated
/// channel; this actor never runs on the realtime thread. No legacy writer fallback.
actor HistoryRecorder {
    private let store: HistoryStore
    private let capacity: Int
    private var pending: [(batch: History.Batch, at: Date)] = []
    private var gap: History.Batch?
    private var flushing = false
    private(set) var notice: String?
    var bufferedBatches: Int { pending.count + (gap == nil ? 0 : 1) }

    init(store: HistoryStore, capacity: Int = 8) {
        self.store = store
        self.capacity = min(32, max(1, capacity))
    }

    /// The owner flushes on transport boundaries and at least every five seconds of
    /// confirmed rendering. The input includes no unconfirmed extrapolated tail.
    func submit(_ batch: History.Batch, at now: Date) async throws {
        try batch.validateSize()
        if pending.count >= capacity || gap != nil {
            if gap == nil { gap = History.Batch(gaps: [.init(id: UUID(), at: now, reason: "bufferOverflow")]) }
            notice = "История временно неполна: буфер записи заполнен."
        } else { pending.append((batch, now)) }
        await flush()
    }

    func flush() async {
        guard !flushing else { return }
        flushing = true
        defer { flushing = false }
        while let batch = pending.first?.batch ?? gap {
            do { try await store.write(batch) }
            catch {
                if error as? History.Failure == .deletedTrack, let discarded = pending.first,
                   discarded.batch.id == batch.id {
                    pending.removeFirst()
                    // An expected deletion must not poison retries for every other track.
                    if gap == nil {
                        gap = History.Batch(gaps: [.init(id: UUID(), at: discarded.at, reason: "deletedCheckpoint")])
                    }
                    continue
                }
                notice = "Не удалось сохранить историю прослушивания."
                return
            }
            if pending.first?.batch.id == batch.id { pending.removeFirst() }
            else if gap?.id == batch.id { gap = nil }
        }
        notice = nil
    }
}
