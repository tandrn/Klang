#if os(iOS)
import SwiftUI

struct Listening: Codable {
    struct Entry: Codable {
        var last: Date
        var count: Int
    }
    var entries: [String: Entry] = [:]

    mutating func record(_ id: String, at date: Date = .now) {
        entries[id] = Entry(last: date, count: (entries[id]?.count ?? 0) + 1)
    }

    func songs(_ list: SmartList?, in tracks: [Track], now: Date = .now) -> [Track] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now
        let played = tracks.filter { entries[$0.id] != nil }
        func last(_ song: Track) -> Date { entries[song.id]?.last ?? .distantPast }
        switch list {
        case nil: return played.sorted { last($0) > last($1) }
        case .recent: return tracks.filter { $0.added >= cutoff }.sorted { $0.added > $1.added }
        case .favorites:
            func count(_ song: Track) -> Int { entries[song.id]?.count ?? 0 }
            return Array(played.filter { count($0) >= 2 }.sorted {
                let a = count($0), b = count($1)
                return a == b ? last($0) > last($1) : a > b
            }.prefix(50))
        case .forgotten: return played.filter { last($0) < cutoff }.sorted { last($0) < last($1) }
        }
    }
}

enum SmartList: String, CaseIterable {
    case recent = "Недавно добавленные"
    case favorites = "Часто слушаю"
    case forgotten = "Давно не слушал"

    var icon: String {
        switch self {
        case .recent: "calendar.badge.plus"
        case .favorites: "chart.bar.fill"
        case .forgotten: "clock.arrow.circlepath"
        }
    }
    var rule: String {
        switch self {
        case .recent: "Песни, добавленные за последние 30 дней"
        case .favorites: "До 50 песен, которые вы прослушали хотя бы дважды"
        case .forgotten: "Песни, которые вы не слушали больше 30 дней"
        }
    }
}

@MainActor @Observable
final class SleepTimer {
    enum Mode: Equatable { case off, end, until(Date) }
    private(set) var mode = Mode.off
    @ObservationIgnored private var task: Task<Void, Never>?

    func set(_ next: Mode, playback: Playback) {
        task?.cancel()
        task = nil
        mode = next
        guard case .until(let date) = next else { return }
        task = Task { [weak self, weak playback] in
            do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow))) }
            catch { return }
            guard !Task.isCancelled, let self else { return }
            mode = .off
            playback?.pause()
        }
    }

    func consumeEnd(playback: Playback) -> Bool {
        guard mode == .end else { return false }
        set(.off, playback: playback)
        return true
    }
}

struct SleepControl: View {
    let model: PrototypeModel
    var identifier = "sleepTimer"
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        let mode = model.sleepTimer.mode
        Menu {
            if mode != .off {
                Button("Отключить таймер", systemImage: "moon.zzz") {
                    model.sleepTimer.set(.off, playback: model.playback)
                }
            }
            Button("До конца песни", systemImage: mode == .end ? "checkmark" : "music.note") {
                model.sleepTimer.set(.end, playback: model.playback)
            }
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { minutes in
                Button("\(minutes) мин") {
                    model.sleepTimer.set(.until(.now.addingTimeInterval(Double(minutes * 60))), playback: model.playback)
                }
            }
        } label: {
            Group {
                if case .until(let date) = mode {
                    Text(timerInterval: min(Date.now, date)...date, countsDown: true)
                        .font(.caption2.bold()).monospacedDigit().minimumScaleFactor(0.7)
                } else {
                    Image(systemName: mode == .off ? "moon" : "moon.zzz.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 44, height: 44)
            .background(.primary.opacity(mode == .off ? 0 : 0.12), in: .circle)
            .animation(reduced ? KlangMotion.fade : KlangMotion.feedback, value: mode)
        }.accessibilityLabel("Таймер сна").accessibilityIdentifier(identifier)
    }
}
#endif
