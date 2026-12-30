#if os(iOS)
import SwiftUI

struct ModernMenu: View {
    let model: PrototypeModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var contentHeight: CGFloat = 0

    // Keep the last menu intact while UIKit dismisses its sheet.
    private struct Page {
        let panel: LibraryPanel?
        let title: String
        let rows: [LibraryChoice]
        let canGoBack: Bool

        @MainActor init(_ model: PrototypeModel) {
            panel = model.panel
            title = model.panelTitle
            rows = model.choices
            canGoBack = !model.history.isEmpty
        }
    }

    @State private var displayed: Page?

    var body: some View {
        let page = displayed ?? Page(model)
        ScrollView {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    if page.canGoBack {
                        Button { model.back() } label: { Image(systemName: "chevron.left").frame(width: 30, height: 30) }
                            .accessibilityLabel("Назад")
                    }
                    if case .track(let id) = page.panel, let song = model.lookup[id] {
                        CoverView(track: song, root: model.library.root, small: true).frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title).font(.headline)
                            Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
                        }.fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(page.title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .padding(.bottom, 12)
                Divider()
                if case .details(let id) = page.panel, let song = model.lookup[id] {
                    SoundDetails(model: model, song: song)
                    Divider()
                }
                ForEach(page.rows.enumerated(), id: \.offset) { _, choice in
                    row(choice)
                }
                if case .more = page.panel {
                    Divider()
                    AudioOptions(model: model)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 22)
            .padding(.bottom, 8)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { contentHeight = $0 }
            .id(page.panel)
            .transition(reduced ? .opacity : .opacity.combined(with: .offset(y: 5)))
        }
        .onChange(of: model.panel, initial: true) { _, _ in
            if model.compactMenu { displayed = Page(model) }
        }
        .onChange(of: model.settings.shuffle) { if model.compactMenu { displayed = Page(model) } }
        .onChange(of: model.settings.loop) { if model.compactMenu { displayed = Page(model) } }
        .accessibilityAction(.escape) { model.present(nil) }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDragIndicator(.visible)
        .presentationDetents([.height(contentHeight > 0 ? contentHeight : initialHeight(page))])
        .presentationCompactAdaptation(.sheet)
        .animation(reduced ? KlangMotion.fade : KlangMotion.panel, value: page.panel)
        .animation(reduced ? KlangMotion.fade : KlangMotion.panel, value: contentHeight)
    }

    private func initialHeight(_ page: Page) -> CGFloat {
        let base = CGFloat(page.rows.count * 52 + 92)
        switch page.panel {
        case .more: return base + 300
        case .details: return base + 184
        default: return base
        }
    }

    @ViewBuilder private func row(_ choice: LibraryChoice) -> some View {
        let label = Label(choice.text, systemImage: choice.icon)
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        if case .portraits = choice.action {
            Toggle(isOn: Binding(get: { model.settings.onlinePortraits != false }, set: { _ in model.perform(.portraits) })) {
                label
            }.tint(Color(white: 0.42))
        } else if case .palette = choice.action {
            Toggle(isOn: Binding(get: { model.settings.albumColors == true }, set: { _ in model.perform(.palette) })) {
                label
            }
            .tint(Color(white: 0.42))
            .accessibilityIdentifier("albumColors")
        } else {
            Button(role: choice.destructive ? .destructive : nil) { model.perform(choice.action) } label: {
                HStack {
                    label
                    if case .show = choice.action {
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                    }
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(choice.text)
        }
    }
}
#endif
