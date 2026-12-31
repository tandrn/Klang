#if os(iOS)
import SwiftUI

struct LibraryPanelView: View {
    @Bindable var model: PrototypeModel
    var splitLyrics = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if model.panel == .lyrics {
                    Button { model.toggleLyricsSize() } label: {
                        Image(systemName: model.fullLyrics ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .contentTransition(reduced ? .opacity : .symbolEffect(.replace))
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(model.fullLyrics ? "Свернуть" : "На весь экран")
                    .accessibilityIdentifier("expandLyrics")
                } else if !model.modern || !model.history.isEmpty {
                    Button { model.apply(.menu) } label: { Image(systemName: "chevron.left").frame(width: 30, height: 30) }
                        .accessibilityLabel("Назад")
                }
                if splitLyrics && model.browsingLyrics {
                    Button("К текущей строке") { model.browsingLyrics = false }
                        .buttonStyle(.plain)
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("followLyrics")
                } else {
                    MarqueeText(model.panelTitle).font(.headline).lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                if splitLyrics {
                    LyricsOptionsMenu(model: model)
                }
                if !model.modern && model.panel == .playlists {
                    Color.clear.frame(width: 44, height: 1).accessibilityHidden(true)
                } else {
                    Button {
                        if model.modern && model.panel == .lyrics {
                            guard !model.closingLyrics else { return }
                            withAnimation(reduced ? KlangMotion.fade : KlangMotion.lyrics, completionCriteria: .removed) {
                                model.closingLyrics = true
                            } completion: {
                                var finish = Transaction(animation: nil)
                                finish.disablesAnimations = true
                                withTransaction(finish) {
                                    if model.panel == .lyrics { model.present(nil) }
                                    model.closingLyrics = false
                                }
                            }
                        } else { model.present(nil) }
                    } label: { Image(systemName: "xmark").frame(width: 30, height: 30) }
                        .accessibilityLabel("Закрыть")
                }
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if model.panel != .lyrics { Divider() }
            if model.panel == .lyrics {
                LyricsView(model: model, split: splitLyrics)
                    .environment(\.playbackMotionActive, !model.closingLyrics)
            } else if model.panel == .queue {
                QueueView(model: model)
            } else if let albums = model.visibleAlbums {
                CoverCarousel(model: model, albums: albums)
                    .padding(.top, 12)
            } else if let editor = model.editor {
                WheelTextEditor(model: model, editor: editor)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if case .deleteTrack = model.panel {
                                Text("Песня исчезнет из всех плейлистов. Оригинал в «Файлах» останется.")
                                    .font(.subheadline).foregroundStyle(.secondary).padding()
                            }
                            ForEach(model.choices.enumerated(), id: \.offset) { index, item in
                                let selected = !model.modern && model.cursor == index
                                Button {
                                    model.cursor = index
                                    model.apply(.select)
                                } label: {
                                    HStack(spacing: 12) {
                                        if !model.modern, case .filter(.playlist(let id)) = item.action,
                                           let list = model.settings.lists.first(where: { $0.id == id }) {
                                            PlaylistCover(model: model, list: list)
                                                .frame(width: 42, height: 42)
                                                .id(id)
                                        } else {
                                            Image(systemName: item.icon).frame(width: model.panel == .playlists ? 42 : 24)
                                        }
                                        MarqueeText(item.text, active: selected)
                                        Spacer(minLength: 0)
                                        if selected { Image(systemName: "chevron.right").font(.caption.bold()) }
                                    }
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 6)
                                    .frame(minHeight: 48)
                                    .foregroundStyle(selected ? Color.white : .primary)
                                    .background {
                                        if selected {
                                            Rectangle().fill(WheelPalette(scheme).accent)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .animation(KlangMotion.fade, value: selected)
                                }
                                .accessibilityLabel(item.text)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .buttonStyle(.plain)
                                .contextMenu {
                                    if case .filter(let source) = item.action, let pin = LibraryPin(source) {
                                        LibraryPinButton(model: model, pin: pin)
                                    } else if model.panel == .artists, case .show(.albums(let name)) = item.action, let name {
                                        LibraryPinButton(model: model, pin: .artist(LibraryPin.artistKey(name)))
                                    }
                                }
                                .id(index)
                            }
                        }
                    }
                    .id(model.panel)
                    .onChange(of: model.cursor, initial: true) { old, value in
                        withAnimation(reduced || old == value ? nil : KlangMotion.feedback) {
                            reader.scrollTo(value, anchor: .center)
                        }
                    }
                }
            }
        }
    }
}

struct WheelTextEditor: View {
    @Bindable var model: PrototypeModel
    let editor: LibraryPanel.Editor
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 14) {
            if case .queue(let ids) = editor {
                Text("Текущая песня и далее: \(ids.count). Порядок сохранится.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextField(editor == .search ? "Песня, артист или альбом" : "Название плейлиста", text: $model.draft)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("libraryInput")
                .focused($focused)
                .submitLabel(editor == .search ? .search : .done)
                .onSubmit { model.submit() }
                .onAppear { if model.modern { focused = true } }
            if model.modern {
                Button("Готово") { model.submit() }
                    .buttonStyle(.glass)
                    .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else if !focused {
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(-2...2, id: \.self) { offset in
                        let i = model.cursor + offset
                        Button {
                            model.cursor = i
                            model.apply(.select)
                        } label: {
                            Text(model.symbols.indices.contains(i) ? (model.symbols[i] == " " ? "␣" : String(model.symbols[i])) : "")
                                .font(.title2.monospaced())
                                .frame(width: 44, height: 46)
                                .foregroundStyle(offset == 0 ? Color.white : .primary)
                                .background { if offset == 0 { Circle().fill(Color(white: 0.25)) } }
                        }
                        .buttonStyle(.plain)
                        .disabled(!model.symbols.indices.contains(i))
                    }
                }
                HStack {
                    Button("Стереть", systemImage: "delete.left") { model.apply(.previous) }.labelStyle(.iconOnly)
                    Spacer()
                    Button(["АБВ", "ABC", "123"][model.alphabet]) { model.apply(.next) }
                    Spacer()
                    Button(editor == .search ? "Найти" : "Готово") { model.apply(.playPause) }
                        .modifier(ProminentActionStyle())
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
#endif
