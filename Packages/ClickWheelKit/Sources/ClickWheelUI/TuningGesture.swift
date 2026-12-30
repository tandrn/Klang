#if os(iOS) && DEBUG
import SwiftUI

struct TuningGesture: ViewModifier {
    let model: PrototypeModel
    @Binding var presented: Bool

    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.8).onEnded { _ in present() })
            .accessibilityAction(named: Text("Настройка колеса"), present)
    }

    private func present() {
        model.cancel()
        presented = true
    }
}
#endif
