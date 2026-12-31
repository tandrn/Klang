#if os(iOS)
import Foundation

extension TransportTransition where Queue == PlayQueue {
    /// Use the existing queue rules on the reducer's captured value, exactly once.
    /// LibrarySettings is only an argument to target; no settings or media are written.
    mutating func prepare(advance: Advance = .automatic, at now: Date) -> Plan? {
        prepare(advance: advance, at: now) { queue, context, advance in
            var settings = LibrarySettings()
            settings.shuffle = context.shuffle
            switch context.repeatMode {
            case .off: settings.loop = .off
            case .all: settings.loop = .all
            case .one: settings.loop = .one
            }
            return queue.target(current: context.currentID, step: advance == .previous ? -1 : 1,
                                automatic: advance == .automatic, settings: settings)
        }
    }
}
#endif
