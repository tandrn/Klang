#if os(iOS)
import SwiftUI

struct PlaylistPicker: View {
    let model: PrototypeModel
    let listID: UUID
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var query = ""
    @State private var additions: [String] = []

    var body: some View {
        let list = model.settings.lists.first { $0.id == listID }
        let existing = Set(list?.songs ?? [])
        let selected = Set(additions)
        let matches = LibrarySearch(query).songs(model.allTracks)
        let ordered = matches.filter { !existing.contains($0.id) } + matches.filter { existing.contains($0.id) }
        NavigationStack {
            List {
                Section {
                    ForEach(ordered) { song in
                        let included = existing.contains(song.id)
                        let checked = selected.contains(song.id)
                        songRow(song, included: included, checked: checked)
                    }
                } header: {
                    Text(list?.name ?? "").font(.headline).textCase(nil).foregroundStyle(.primary)
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Песня, артист или альбом")
            .overlay {
                if matches.isEmpty {
                    if model.allTracks.isEmpty { ContentUnavailableView("Медиатека пуста", systemImage: "music.note") }
                    else { ContentUnavailableView.search(text: query) }
                }
            }
            .navigationTitle("Добавить песни").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !additions.isEmpty {
                    Button {
                        model.changePlaylist(listID) { $0.append(contentsOf: additions) }
                        dismiss()
                    } label: {
                        Text("Добавить (\(additions.count))").contentTransition(.numericText())
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(scheme == .dark ? Color.white : Color.black)
                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                    .controlSize(.large)
                    .accessibilityIdentifier("applySongs")
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .transition(reduced ? .opacity : .offset(y: 18).combined(with: .opacity))
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func songRow(_ song: Track, included: Bool, checked: Bool) -> some View {
        let symbol = included ? "checkmark" : checked ? "checkmark.circle.fill" : "plus.circle"
        return Button { toggle(song.id) } label: {
            HStack(spacing: 12) {
                CoverView(track: song, root: model.library.root, small: true)
                    .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).font(.body.weight(.medium))
                    Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
                }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: symbol)
                    .symbolRenderingMode(.monochrome).font(.title2).contentTransition(.symbolEffect(.replace))
                    .frame(width: 32)
            }
            .padding(.vertical, 3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(included ? "Уже в плейлисте" : checked ? "Выбрано" : "Добавить")
        .accessibilityIdentifier("pick-\(song.id)")
        .disabled(included)
    }

    private func toggle(_ id: String) {
        withAnimation(reduced ? KlangMotion.fade : KlangMotion.feedback) {
            if let index = additions.firstIndex(of: id) { additions.remove(at: index) }
            else { additions.append(id) }
        }
    }
}
#endif
