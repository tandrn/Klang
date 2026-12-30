#if os(iOS)
import SwiftUI

struct AudioOptions: View {
    let model: PrototypeModel
    @AppStorage("automaticLRCLIB") private var automatic = true
    @State private var scanning = false
    @State private var result: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Искать тексты в LRCLIB", isOn: $automatic).tint(.gray)
            Text("Если текста нет, при открытии Klang отправит в LRCLIB название песни, исполнителя, альбом и длительность. Найденный текст сохранится на устройстве.")
                .font(.footnote).foregroundStyle(.secondary)
            Divider()
            Label("ReplayGain", systemImage: "waveform")
            Picker("ReplayGain", selection: Binding(get: { model.playback.gainMode }, set: { model.playback.gainMode = $0 })) {
                ForEach(GainMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Text("Снижает громкость по тегам FLAC. В режиме альбома сохраняет разницу громкости между песнями.")
                .font(.footnote).foregroundStyle(.secondary)
            Button {
                scanning = true
                Task {
                    let message = await model.library.scanLyrics(model.allTracks)
                    withAnimation(KlangMotion.fade) {
                        result = message
                        scanning = false
                    }
                }
            } label: {
                Label("Проверить тексты FLAC", systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }.disabled(scanning).accessibilityIdentifier("scanLyrics")
            if scanning { ProgressView() }
            else if let result { Text(result).font(.footnote).foregroundStyle(.secondary) }
        }.padding(.vertical, 12)
    }
}

struct SoundDetails: View {
    let model: PrototypeModel
    let song: Track
    @State private var values: [String] = []
    private let names = ["Кодек", "Средний битрейт", "Частота", "Разрядность", "Текст песни"]
    var body: some View {
        VStack(spacing: 10) {
            ForEach(names.indices, id: \.self) { i in
                LabeledContent(names[i], value: values.indices.contains(i) ? values[i] : "—")
            }
        }.font(.subheadline).padding(.vertical, 16)
        .task(id: song.id) {
            let info = await model.library.fileInfo(song)
            withAnimation(KlangMotion.fade) { values = info }
        }
    }
}
#endif
