#if os(iOS)
import SwiftUI

struct LibraryPanelView: View {
    @Bindable var model: PrototypeModel
    var splitLyrics = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if model.panel == .lyrics {
                    Button { model.toggleLyricsSize() } label: {
                        Image(systemName: model.fullLyrics ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(model.fullLyrics ? "Свернуть" : "На весь экран")
                    .accessibilityIdentifier("expandLyrics")
                } else {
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
                    Button { model.requestLyrics() } label: {
                        Image(systemName: "doc.badge.plus").frame(width: 30, height: 30)
                    }
                    .accessibilityLabel("Заменить текст")
                }
                Button { model.present(nil) } label: { Image(systemName: "xmark").frame(width: 30, height: 30) }
                    .accessibilityLabel("Закрыть")
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if model.panel != .lyrics { Divider() }
            if model.panel == .lyrics {
                LyricsView(model: model, split: splitLyrics)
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
                                let selected = model.cursor == index
                                Button {
                                    model.cursor = index
                                    model.apply(.select)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: item.icon).frame(width: 24)
                                        MarqueeText(item.text, active: selected)
                                        Spacer(minLength: 0)
                                        if selected { Image(systemName: "chevron.right").font(.caption.bold()) }
                                    }
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 6)
                                    .frame(minHeight: 48)
                                    .foregroundStyle(selected ? Color.white : item.destructive ? .red : .primary)
                                    .background {
                                        if selected {
                                            Rectangle().fill(item.destructive ? Color.red : WheelPalette(scheme).accent)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .accessibilityLabel(item.text)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .buttonStyle(.plain)
                                .id(index)
                            }
                        }
                    }
                    .id(model.panel)
                    .onChange(of: model.cursor, initial: true) { _, value in reader.scrollTo(value, anchor: .center) }
                }
            }
        }
    }
}

struct WheelTextEditor: View {
    @Bindable var model: PrototypeModel
    var splitLyrics = false
    let editor: LibraryPanel.Editor
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 14) {
            TextField(editor == .search ? "Песня, артист или альбом" : "Название плейлиста", text: $model.draft)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("libraryInput")
                .focused($focused)
                .submitLabel(editor == .search ? .search : .done)
                .onSubmit { model.submit() }
            if !focused {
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
                                .background { if offset == 0 { Circle().fill(.blue) } }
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
                        .buttonStyle(.glassProminent)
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
