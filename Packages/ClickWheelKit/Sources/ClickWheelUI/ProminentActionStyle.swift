#if os(iOS)
import SwiftUI

struct ProminentActionStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .buttonStyle(.glassProminent)
            .tint(scheme == .dark ? Color.white : Color.black)
            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
    }
}
#endif
