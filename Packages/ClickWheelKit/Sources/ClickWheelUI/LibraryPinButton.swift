#if os(iOS)
import SwiftUI

struct LibraryPinButton: View {
    let model: PrototypeModel
    let pin: LibraryPin

    var body: some View {
        let pinned = model.isPinned(pin)
        Button(pinned ? "Открепить" : "Закрепить", systemImage: pinned ? "pin.slash" : "pin") {
            model.togglePin(pin)
        }
        .accessibilityIdentifier("togglePin")
    }
}
#endif
