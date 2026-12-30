#if os(iOS)
import SwiftUI

enum LibrarySort: String, Codable, CaseIterable {
    case original, added, title, artist, album, duration, random

    var label: String {
        switch self {
        case .original: "Порядок импорта"
        case .random: "Случайный порядок"
        case .added: "Дата добавления"
        case .title: "Название"
        case .artist: "Исполнитель"
        case .album: "Альбом"
        case .duration: "Длительность"
        }
    }

    func ordered(_ tracks: [Track], descending: Bool, randomOrder: [String]? = nil) -> [Track] {
        if self == .original { return tracks }
        if self == .random {
            guard let randomOrder else { return tracks }
            var available = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
            let saved = randomOrder.compactMap { available.removeValue(forKey: $0) }
            return saved + tracks.filter { available[$0.id] != nil }
        }
        return tracks.sorted { a, b in
            let (left, right) = descending ? (b, a) : (a, b)
            switch self {
            case .original, .random: return false
            case .added: return left.added < right.added
            case .duration: return left.duration < right.duration
            case .title: return left.title.localizedStandardCompare(right.title) == .orderedAscending
            case .artist, .album:
                if self == .artist {
                    let artist = left.artist.localizedStandardCompare(right.artist)
                    if artist != .orderedSame { return artist == .orderedAscending }
                }
                let album = left.albumTitle.localizedStandardCompare(right.albumTitle)
                return album == .orderedSame ? Track.albumOrder(a, b) : album == .orderedAscending
            }
        }
    }
}

struct LibrarySortBar: View {
    let model: PrototypeModel
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let sort = model.settings.librarySort ?? .added
        let reversed = model.settings.descending == true
        HStack(spacing: 0) {
            Menu {
                Picker("Сортировка", selection: Binding(get: { sort }, set: { update($0, $0 == .original || $0 == .random ? false : reversed) })) {
                    ForEach(LibrarySort.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(sort.label).contentTransition(.interpolate)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }.frame(minHeight: 44)
            }.accessibilityIdentifier("sortMenu")
            if sort == .random {
                Button("Перемешать заново", systemImage: "shuffle") { update(.random, false) }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    .accessibilityIdentifier("sortAgain")
            } else if sort != .original {
                Button { update(sort, !reversed) } label: {
                    Image(systemName: "arrow.up").rotationEffect(.degrees(reversed ? 180 : 0))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Направление сортировки")
                .accessibilityValue(reversed ? "По убыванию" : "По возрастанию")
                .accessibilityIdentifier("sortDirection")
            }
            Spacer()
            Text("Треков: \(model.tracks.count)").foregroundStyle(.secondary).contentTransition(.numericText())
        }
        .font(.subheadline.weight(.medium)).buttonStyle(.plain)
        .listRowInsets(.init(top: 0, leading: 18, bottom: 0, trailing: 18))
        .listRowSeparator(.hidden)
    }

    private func update(_ sort: LibrarySort, _ descending: Bool) {
        withAnimation(reduced ? nil : .smooth(duration: 0.32)) {
            if sort == .random {
                let previous = model.tracks.map(\.id)
                var order = previous.shuffled()
                if order.count > 1, order == previous { order.swapAt(0, 1) }
                model.settings.randomOrder = order
            } else {
                model.settings.randomOrder = nil
            }
            model.settings.librarySort = sort
            model.settings.descending = descending
            model.rebuild()
        }
        model.save()
    }
}
#endif
