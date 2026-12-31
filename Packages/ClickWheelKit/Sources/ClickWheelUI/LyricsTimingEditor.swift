#if os(iOS)
import SwiftUI

struct LyricsTimingEditor: View {
    let model: PrototypeModel
    let song: Track
    @Environment(\.dismiss) private var dismiss
    @State private var offset: Double

    init(model: PrototypeModel, song: Track) {
        self.model = model
        self.song = song
        _offset = State(initialValue: model.lyricsOffset(for: song.id))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(song.title).font(.headline)
                    Text(song.artist).foregroundStyle(.secondary)
                }
                Section("Предпросмотр") {
                    TimelineView(.periodic(from: .now, by: model.playback.playing ? 0.1 : 0.25)) { _ in
                        if let index = LyricsTiming.activeLine(in: model.lines, elapsed: model.playback.elapsed, offset: offset),
                           model.lines.indices.contains(index) {
                            Text(verbatim: model.lines[index].text)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("Текст ещё не начался").foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Stepper(value: $offset, in: LyricsTiming.limits, step: 0.1) {
                        Text(offset, format: .number.sign(strategy: .always()).precision(.fractionLength(1)))
                            .monospacedDigit()
                            .accessibilityIdentifier("lyricsOffsetValue")
                    }
                    .accessibilityLabel("Сдвиг текста, секунды")
                    .accessibilityValue(offset.formatted(.number.precision(.fractionLength(1))))
                    .accessibilityIdentifier("lyricsOffset")
                    Button("Сбросить сдвиг") { offset = 0 }.disabled(offset == 0)
                        .accessibilityIdentifier("resetLyricsOffset")
                } header: {
                    Text("Сдвиг, секунды")
                } footer: {
                    Text("Плюс показывает текст позже, минус — раньше. Поправка применяется сразу и сохраняется только для этой песни.")
                }
            }
            .navigationTitle("Сдвиг текста")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } }
            }
            .onChange(of: offset) { _, value in
                if !model.setLyricsOffset(value, for: song.id) { offset = model.lyricsOffset(for: song.id) }
            }
            .onChange(of: model.playback.current?.id) { dismiss() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
#endif
