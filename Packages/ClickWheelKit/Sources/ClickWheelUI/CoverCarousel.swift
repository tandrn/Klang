#if os(iOS)
import SwiftUI

struct CoverCarousel: View {
    let model: PrototypeModel
    var albums: [AlbumIndex.Album]?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState(resetTransaction: Transaction(animation: .smooth(duration: 0.22))) private var drag: CGFloat = 0

    var body: some View {
        let selected = albums == nil ? model.state.selection : model.cursor
        let tracks = model.tracks
        let count = albums?.count ?? tracks.count
        if (0..<count).contains(selected) {
            Strip(model: model, tracks: tracks, albums: albums, selected: selected,
                  position: CGFloat(selected) - drag) { side in
                swipe(side: side, selected: selected, count: count)
            }
            .animation(reduced ? nil : .smooth(duration: 0.22), value: selected)
        } else {
            ContentUnavailableView("Нет альбомов", systemImage: "square.stack")
        }
    }

    private func swipe(side: CGFloat, selected: Int, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($drag) { value, state, _ in
                guard !reduced else { return }
                let shift = value.translation.width / (side * 0.72)
                state = min(CGFloat(selected), 1, max(CGFloat(selected - count + 1), -1, shift))
            }
            .onEnded { value in
                let travel = value.predictedEndTranslation.width
                if abs(travel) > 25 { model.apply(.scroll(travel < 0 ? 1 : -1)) }
            }
    }

    private struct Strip<Swipe: Gesture>: View, Animatable {
        let model: PrototypeModel
        let tracks: [Track]
        let albums: [AlbumIndex.Album]?
        let selected: Int
        nonisolated var position: CGFloat
        let swipe: (CGFloat) -> Swipe

        nonisolated var animatableData: CGFloat {
            get { position }
            set { position = newValue }
        }

        private func song(_ index: Int) -> Track {
            albums?[index].cover ?? tracks[index]
        }

        var body: some View {
            let count = albums?.count ?? tracks.count
            if let frame = CarouselPosition(position, count: count) {
                VStack(spacing: 10) {
                    GeometryReader { proxy in
                        let side = max(1, min(proxy.size.height - 8, proxy.size.width * (albums == nil ? 0.57 : 0.48)))
                        ZStack {
                            ForEach(frame.visible, id: \.self) { i in
                                tile(i, side: side, frame: frame)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .highPriorityGesture(swipe(side))
                    }
                    Caption(item: song(frame.center), album: albums != nil)
                        .id(song(frame.center).id)
                        .transition(.identity)
                }
                .padding(.bottom, 18)
            }
        }

        private func tile(_ index: Int, side: CGFloat, frame: CarouselPosition) -> some View {
            let offset = CGFloat(index) - frame.value
            let distance = abs(offset)
            let tilt = max(-1, min(1, offset))
            let x = side * (0.415 * tilt + 0.16 * offset)
            return Tile(model: model, item: song(index), index: index, side: side, album: albums != nil,
                        focused: index == frame.center, fullSize: index == selected && index == frame.center)
                .scaleEffect(1 - 0.21 * abs(tilt))
                .rotation3DEffect(.degrees(-66 * Double(tilt)), axis: (0, 1, 0), perspective: 0.48)
                .opacity(max(0, min(1 - 0.2 * Double(distance), 4.5 - Double(distance))))
                .offset(x: x)
                .zIndex(-Double(distance))
                .transition(.identity)
        }
    }

    private struct Tile: View {
        let model: PrototypeModel
        let item: Track
        let index: Int
        let side: CGFloat
        let album: Bool
        let focused: Bool
        let fullSize: Bool

        var body: some View {
            Button {
                let current = album ? model.cursor : model.state.selection
                if current == index { model.apply(.select) }
                else { model.apply(.scroll(index - current)) }
            } label: {
                CoverView(track: item, root: model.library.root, small: !fullSize)
                    .frame(width: side, height: side)
                    .shadow(color: .black.opacity(0.22), radius: 7, y: 5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(album ? item.albumTitle + " · " + item.credit : item.title)
            .accessibilityIdentifier(focused ? "activeCover" : "cover-\(index)")
            .contextMenu {
                if album { LibraryPinButton(model: model, pin: .album(AlbumID(item))) }
            }
        }
    }

    private struct Caption: View {
        let item: Track
        let album: Bool

        var body: some View {
            VStack(spacing: 3) {
                MarqueeText(album ? item.albumTitle : item.title).font(.headline)
                MarqueeText(album ? item.credit : item.artist)
                    .font(.subheadline).foregroundStyle(.primary.opacity(0.7))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .padding(.horizontal)
            .accessibilityElement(children: .combine)
        }
    }
}
#endif
