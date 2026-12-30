#if os(iOS)
import SwiftUI

struct CoverCarousel: View {
    let model: PrototypeModel
    var albums: [AlbumIndex.Album]?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.24))) private var drag: CGFloat = 0

    private var selected: Int { albums == nil ? model.state.selection : model.cursor }
    private var count: Int { albums?.count ?? model.tracks.count }

    private func song(_ index: Int) -> Track {
        albums?[index].cover ?? model.tracks[index]
    }

    var body: some View {
        if (0..<count).contains(selected) {
            let item = song(selected)
            VStack(spacing: 10) {
                GeometryReader { proxy in
                    let side = max(1, min(proxy.size.height - 8, proxy.size.width * (albums == nil ? 0.57 : 0.48)))
                    let range = max(0, selected - 4)..<min(count, selected + 5)
                    ZStack {
                        ForEach(range, id: \.self) { i in
                            cover(song(i), index: i, side: side)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .highPriorityGesture(DragGesture(minimumDistance: 12)
                        .updating($drag) { value, state, _ in
                            guard !reduced else { return }
                            let shift = value.translation.width / (side * 0.72)
                            state = min(CGFloat(selected), 1, max(CGFloat(selected - count + 1), -1, shift))
                        }
                        .onEnded { value in
                            let travel = value.predictedEndTranslation.width
                            if abs(travel) > 25 { model.apply(.scroll(travel < 0 ? 1 : -1)) }
                        })
                    .animation(reduced ? nil : .snappy(duration: 0.24), value: selected)
                }
                VStack(spacing: 3) {
                    MarqueeText(albums == nil ? item.title : item.albumTitle).font(.headline)
                    MarqueeText(albums == nil ? item.artist : item.credit)
                        .font(.subheadline).foregroundStyle(.primary.opacity(0.7))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .padding(.horizontal)
                .accessibilityElement(children: .combine)
                .id(item.id)
                .transition(.opacity)
                .animation(reduced ? nil : .easeOut(duration: 0.16), value: item.id)
            }
            .padding(.bottom, 18)
        } else {
            ContentUnavailableView("Нет альбомов", systemImage: "square.stack")
        }
    }

    private func cover(_ item: Track, index: Int, side: CGFloat) -> some View {
        let offset = index - selected
        let position = CGFloat(offset) + drag
        let distance = abs(position)
        let tilt = max(-1, min(1, position))
        let x = side * (0.415 * tilt + 0.16 * position)
        return Button {
            if offset == 0 { model.apply(.select) }
            else { model.apply(.scroll(offset)) }
        } label: {
            CoverView(track: item, root: model.library.root, small: offset != 0)
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.22), radius: 7, y: 5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(albums == nil ? item.title : item.albumTitle + " · " + item.credit)
        .accessibilityIdentifier(offset == 0 ? "activeCover" : "cover-\(index)")
        .scaleEffect(1 - 0.21 * abs(tilt))
        .rotation3DEffect(.degrees(-66 * Double(tilt)), axis: (0, 1, 0), perspective: 0.48)
        .opacity(max(0.15, 1 - 0.2 * Double(distance)))
        .offset(x: x)
        .zIndex(-Double(distance))
    }
}
#endif
