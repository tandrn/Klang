#if os(iOS)
import SwiftUI
import PhotosUI

struct ArtistPortrait: View {
    let model: PrototypeModel
    let name: String
    let fallback: Track?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var portrait: UIImage?
    @State private var refresh = UUID()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if let portrait {
                    Image(uiImage: portrait).resizable().scaledToFill().id(ObjectIdentifier(portrait)).transition(.opacity)
                } else if let fallback {
                    CoverView(track: fallback, root: model.library.root)
                } else {
                    Color.secondary.opacity(0.12).overlay { Image(systemName: "music.mic") }
                }
            }.clipShape(.circle).accessibilityHidden(true)
            .animation(reduced ? nil : .easeInOut(duration: 0.28), value: portrait.map(ObjectIdentifier.init))
            .onChange(of: phase) { if phase == .active && portrait == nil { refresh = UUID() } }
            .task(id: "\(name)-\(model.avatarRevision)-\(model.settings.onlinePortraits != false)-\(refresh)") {
                var data = await model.library.portrait(name)
                if data == nil, model.settings.onlinePortraits != false,
                   !ProcessInfo.processInfo.arguments.contains("-WheelUITest"),
                   let photo = await PortraitService.shared.lookup(name), !Task.isCancelled {
                    try? await model.library.storePortrait(photo.bytes, artist: name, credit: photo.credit)
                    data = await model.library.portrait(name)
                    if data != nil { model.photoRevision += 1 }
                }
                guard !Task.isCancelled else { return }
                portrait = data.flatMap { UIImage(data: $0) }
            }
    }
}

struct PortraitPicker: View {
    let model: PrototypeModel
    let name: String
    let fallback: Track
    @State private var selection: PhotosPickerItem?

    var body: some View {
        let image = ArtistPortrait(model: model, name: name, fallback: fallback)
        PhotosPicker(selection: $selection, matching: .images) {
            image
                .overlay(alignment: .bottom) {
                    Image(systemName: "camera.fill").font(.footnote).padding(9)
                        .background(.regularMaterial, in: .circle).padding(.bottom, 6)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Изменить фото исполнителя")
        .task(id: selection) {
            guard let selection else { return }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try Task.checkCancellation()
                try await model.library.storePortrait(data, artist: name)
                model.avatarRevision += 1
            } catch {
                if !Task.isCancelled { model.notice = "Не удалось сохранить фото исполнителя." }
            }
        }
    }
}
#endif
