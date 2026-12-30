#if os(iOS)
import SwiftUI

struct CoverCarousel: View {
    let model: PrototypeModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var translation: CGFloat = 0

    var body: some View {
        if let track = model.selected {
            VStack(spacing: 10) {
                GeometryReader { proxy in
                    let side = max(1, min(proxy.size.height - 8, proxy.size.width * 0.57))
                    let selected = model.state.selection
                    let range = max(0, selected - 3)..<min(model.tracks.count, selected + 4)
                    ZStack {
                        ForEach(range, id: \.self) { i in
                            let offset = i - selected
                            let distance = abs(offset)
                            let direction: CGFloat = offset < 0 ? -1 : 1
                            let x = distance == 0 ? 0 : direction * side * (0.59 + 0.14 * CGFloat(distance - 1))
                            let item = model.tracks[i]
                            Button {
                                if i == selected { model.open(i) }
                                else { model.apply(.scroll(offset)) }
                            } label: {
                                CoverView(track: item, root: model.library.root, small: distance > 0)
                                    .frame(width: max(1, side), height: max(1, side))
                                    .shadow(color: .black.opacity(0.24), radius: 7, y: 5)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.title)
                            .accessibilityIdentifier(distance == 0 ? "activeCover" : "cover-\(i)")
                            .scaleEffect(distance == 0 ? 1 : 0.77)
                            .rotation3DEffect(.degrees(distance == 0 ? 0 : -61 * direction),
                                              axis: (0, 1, 0), perspective: 0.48)
                            .opacity(distance == 0 ? 1 : 0.92 - 0.17 * Double(distance))
                            .offset(x: x)
                            .zIndex(-Double(distance))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(x: reduced ? 0 : translation * 0.35)
                    .contentShape(Rectangle())
                    .highPriorityGesture(DragGesture(minimumDistance: 12)
                        .updating($translation) { value, state, _ in state = value.translation.width }
                        .onEnded { value in
                            let travel = value.predictedEndTranslation.width
                            if abs(travel) > 25 { model.apply(.scroll(travel < 0 ? 1 : -1)) }
                        })
                    .animation(reduced ? nil : .snappy(duration: 0.22), value: selected)
                }
                VStack(spacing: 3) {
                    Text(track.title).font(.headline)
                    Text(track.artist).font(.subheadline).foregroundStyle(.primary.opacity(0.7))
                }
                .lineLimit(1)
                .padding(.horizontal)
                .accessibilityElement(children: .combine)
            }
            .padding(.bottom, 18)
        }
    }
}
#endif
