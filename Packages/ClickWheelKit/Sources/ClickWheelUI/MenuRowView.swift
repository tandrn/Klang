#if os(iOS)
import SwiftUI

struct MenuRowView: View {
    let track: Track
    let root: URL
    let selected: Bool
    let playing: Bool
    let favorite: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        HStack(spacing: 12) {
            if !size.isAccessibilitySize {
                CoverView(track: track, root: root, small: true).frame(width: 40, height: 40)
            }
            VStack(alignment: .leading, spacing: 1) {
                MarqueeText(track.title, active: selected).font(.body.weight(selected ? .medium : .regular))
                MarqueeText(track.artist, active: selected).font(.footnote).foregroundStyle(.primary.opacity(selected ? 1 : 0.72))
            }
            .lineLimit(nil)
            .frame(maxWidth: .infinity, alignment: .leading)
            if favorite {
                Image(systemName: "heart.fill").font(.footnote)
                    .foregroundStyle(selected ? Color.white : .primary)
                    .accessibilityLabel("В избранном")
            }
            if playing || selected {
                Image(systemName: playing ? "waveform" : "chevron.right")
                    .font(.footnote.bold()).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .foregroundStyle(selected ? Color.white : .primary)
        .background { if selected { Rectangle().fill(WheelPalette(scheme).accent) } }
        .animation(KlangMotion.fade, value: selected)
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
