#if os(iOS)
import SwiftUI

struct DownloadSheet: View {
    let model: PrototypeModel

    var body: some View {
        @Bindable var state = model.download
        NavigationStack {
            Form {
                Section {
                    TextField("https://…", text: $state.input, axis: .vertical)
                        .lineLimit(1...3).keyboardType(.URL).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().disabled(state.active)
                        .accessibilityLabel("Ссылка на файл")
                    if state.importing {
                        ProgressView("Импорт в медиатеку…")
                    } else if state.active {
                        ProgressView(value: state.fraction) {
                            Text(state.fraction?.formatted(.percent.precision(.fractionLength(0))) ?? "Загрузка…")
                        } currentValueLabel: {
                            Text(state.received.formatted(.byteCount(style: .file)))
                        }
                        Button("Отменить загрузку", role: .cancel) { state.cancel() }
                    } else {
                        Button("Загрузить") { state.start(model) }
                            .disabled(LinkDownload.link(state.input) == nil || model.importing)
                    }
                } footer: {
                    Text("Прямая HTTPS-ссылка на аудио или ZIP до 3 ГБ. Для автоматического импорта положите в архив обложку и файлы LRC или TTML с именами треков.")
                }
                if !state.message.isEmpty { Text(state.message) }
            }
            .navigationTitle("По ссылке").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(state.active ? "Свернуть" : "Готово") { state.presented = false } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
#endif
