#if os(iOS)
import SwiftUI

struct LyricsOptionsMenu: View {
    let model: PrototypeModel

    var body: some View {
        Menu {
            Button("Сдвиг текста", systemImage: "plusminus") { model.lyricsTimingSong = model.playback.current }
                .disabled(model.lines.first.map { $0.time < 0 } ?? true)
            Button("Заменить текст", systemImage: "doc.badge.plus") { model.requestLyrics() }
        } label: {
            Label("Настройки текста", systemImage: "slider.horizontal.3")
                .labelStyle(.iconOnly).frame(width: 30, height: 30)
        }
        .accessibilityIdentifier("lyricsOptions")
    }
}
#endif
