#if os(iOS)
import SwiftUI

/// Only the overflowing, focused label schedules motion.
struct MarqueeText: View {
    let text: String
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var contentWidth: CGFloat = 0
    @State private var viewport: CGFloat = 0
    @State private var atEnd = false

    init(_ text: String, active: Bool = true) {
        self.text = text
        self.active = active
    }

    private struct Run: Equatable {
        let text: String
        let travel: CGFloat
    }

    @Environment(\.playbackMotionActive) private var motionActive

    var body: some View {
        if active {
            ViewThatFits(in: .horizontal) {
                Text(text).fixedSize(horizontal: true, vertical: false)
                if reduceMotion {
                    ScrollView(.horizontal) { Text(text).fixedSize() }
                        .scrollIndicators(.hidden)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    movingLabel
                }
            }
            .lineLimit(1)
            .id(text)
        } else {
            Text(text).lineLimit(nil).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var movingLabel: some View {
        let distance = motionActive && phase == .active ? max(0, contentWidth - viewport) : 0
        return Text(text).hidden()
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
            .overlay(alignment: .leading) {
                Text(text)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
                    .offset(x: atEnd ? -distance : 0)
            }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [atEnd ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 10)
                    Color.black
                    LinearGradient(colors: [.black, atEnd ? .black : .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 10)
                }
            }
            .clipped()
            .task(id: Run(text: text, travel: distance)) {
                atEnd = false
                guard distance > 0 else { return }
                let duration = Double(distance) / 30
                do {
                    try await Task.sleep(for: .seconds(1.6))
                    while !Task.isCancelled {
                        withAnimation(.linear(duration: duration)) { atEnd.toggle() }
                        try await Task.sleep(for: .seconds(duration + 1.8))
                    }
                } catch { return }
            }
    }
}
#endif
