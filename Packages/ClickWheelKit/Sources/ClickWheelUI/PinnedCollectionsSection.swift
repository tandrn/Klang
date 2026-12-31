#if os(iOS)
import SwiftUI

struct PinnedCollectionsSection: View {
    let model: PrototypeModel

    var body: some View {
        let pins = model.pinnedCollections
        if !pins.isEmpty {
            Section("Закреплено") {
                ForEach(pins) { pin in
                    NavigationLink(value: model.pinRoute(pin)) {
                        HStack(spacing: 14) {
                            Image(systemName: pin.icon)
                                .font(.title3)
                                .frame(width: 44, height: 44)
                                .background(.quaternary, in: .rect(cornerRadius: 9))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.pinTitle(pin)).font(.headline)
                                Text(pin.kind).font(.caption).foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityIdentifier("pinnedCollection")
                    .contextMenu { LibraryPinButton(model: model, pin: pin) }
                    .swipeActions {
                        Button("Открепить", systemImage: "pin.slash") { model.togglePin(pin) }.tint(.gray)
                    }
                }
            }
        }
    }
}
#endif
