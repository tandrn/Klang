#if os(iOS)
import SwiftUI

struct LyricsView: View {
    let model: PrototypeModel
    var split = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("automaticLRCLIB") private var automatic = true
    @State private var retry = 0
    @State private var message: String?
    @State private var loadedTrackID: String?
    @State private var active: Int?
    @State private var touching = false
    @State private var visibleLine: Int?

    var body: some View {
        let trackID = model.playback.current?.id
        VStack(spacing: 0) {
            ZStack {
                page(trackID: trackID, lines: model.lines)
                    .id(trackID)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduced ? nil : .easeInOut(duration: 0.28), value: trackID)
            .animation(reduced ? nil : .easeOut(duration: 0.26), value: loadedTrackID)
            if !split { controls }
        }
        .task(id: "\(trackID ?? "")-\(retry)-\(automatic)") {
            message = nil
            loadedTrackID = nil
            touching = false
            active = nil
            model.lines = []
            model.lyricIndex = 0
            model.browsingLyrics = false
            guard let id = trackID, let song = model.playback.current, song.id == id else { return }
            var loaded = await model.library.lyrics(id)
            guard !Task.isCancelled else { return }
            if loaded.isEmpty && automatic && !ProcessInfo.processInfo.arguments.contains("-WheelUITest") {
                do {
                    loaded = try await model.library.fetchLyrics(song)
                    guard !Task.isCancelled else { return }
                    if loaded.isEmpty { message = "В LRCLIB нет подходящего текста" }
                } catch {
                    guard !Task.isCancelled else { return }
                    message = "Не удалось загрузить текст из LRCLIB"
                }
            }
            guard !Task.isCancelled, model.playback.current?.id == id else { return }
            model.lines = loaded
            loadedTrackID = id
            while !Task.isCancelled && !model.closingLyrics {
                if model.lines.isEmpty || model.lines.first?.time == -1 {
                    do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                    continue
                }
                let time = model.playback.elapsed
                var low = 0, high = model.lines.count
                while low < high {
                    let mid = low + (high - low) / 2
                    if model.lines[mid].time <= time { low = mid + 1 } else { high = mid }
                }
                let index = low == 0 ? nil : low - 1
                if active != index { active = index }
                if !model.browsingLyrics, model.lyricIndex != (index ?? 0) { model.lyricIndex = index ?? 0 }
                do { try await Task.sleep(for: .milliseconds(model.playback.playing ? 50 : 180)) } catch { return }
            }
        }
    }

    @ViewBuilder private func page(trackID: String?, lines: [TimedLine]) -> some View {
        if let trackID, loadedTrackID == trackID {
            if lines.isEmpty {
                VStack(spacing: 0) {
                    Image(systemName: "quote.bubble").font(.largeTitle).foregroundStyle(.secondary)
                    if let message {
                        Text(message).multilineTextAlignment(.center).padding()
                        Button("Повторить поиск") { retry += 1 }.buttonStyle(.glass)
                    }
                    Button("Выбрать LRC или TTML", systemImage: "plus") { model.requestLyrics() }
                        .buttonStyle(.glassProminent).padding()
                }
            } else {
                transcript(lines)
                    .transition(.opacity)
                    .clipped()
            }
        } else if automatic && trackID != nil {
            DelayedLyricsProgress().id(retry).transition(.opacity)
        }
    }

    private func transcript(_ lines: [TimedLine]) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines.enumerated(), id: \.offset) { index, line in
                        Button {
                            guard line.time >= 0 else { return }
                            model.playback.seek(line.time)
                            model.browsingLyrics = false
                            active = index
                            model.lyricIndex = index
                        } label: {
                            Group {
                                if index == active, let words = line.words, !words.isEmpty {
                                    WordHighlight(playback: model.playback, words: words)
                                } else {
                                    Text(verbatim: line.text)
                                }
                            }
                                .font(model.fullLyrics ? .title.bold() : split ? .title2.bold() : .title3.bold())
                                .multilineTextAlignment(.leading)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.vertical, model.fullLyrics ? 9 : 4)
                                .foregroundStyle(Color.primary.opacity(line.time < 0 || index == active ? 1 : 0.53))
                                .animation(reduced ? nil : .easeInOut(duration: 0.26), value: index == active)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .allowsHitTesting(line.time >= 0)
                        .accessibilityLabel(line.text)
                        .accessibilityAddTraits(index == active ? .isSelected : [])
                        .id(index)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, model.fullLyrics ? 26 : 20)
                .padding(.vertical, 16)
            }
            .scrollIndicators(.hidden)
            .scrollPosition(id: $visibleLine, anchor: .center)
            .onChange(of: visibleLine) { _, value in
                if touching, model.browsingLyrics, let value { model.lyricIndex = value }
            }
            .onChange(of: model.fullLyrics) {
                touching = false
                center(model.lyricIndex, reader)
            }
            .onChange(of: split) { _, _ in
                touching = false
                center(model.lyricIndex, reader)
            }
            .onScrollPhaseChange { _, phase in
                touching = phase == .interacting || phase == .decelerating
                if phase == .interacting { model.browsingLyrics = true }
            }
            .onAppear {
                var settled = Transaction(animation: nil)
                settled.disablesAnimations = true
                withTransaction(settled) { reader.scrollTo(model.lyricIndex, anchor: .center) }
            }
            .onChange(of: model.lyricIndex) { _, value in
                if !touching { center(value, reader) }
            }
            .onChange(of: model.browsingLyrics) { _, browsing in
                if !browsing {
                    let target = active ?? 0
                    if model.lyricIndex == target { center(target, reader) }
                    else { model.lyricIndex = target }
                }
            }

            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.055),
                                       .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }

    private func center(_ index: Int, _ reader: ScrollViewProxy) {
        guard !model.closingLyrics else { return }
        withAnimation(reduced ? nil : .smooth(duration: model.browsingLyrics ? 0.2 : 0.45)) {
            reader.scrollTo(index, anchor: .center)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { model.apply(.playPause) } label: {
                Image(systemName: model.playback.playing ? "pause.fill" : "play.fill")
                    .contentTransition(reduced ? .opacity : .symbolEffect(.replace)).frame(width: 30, height: 30)
            }.accessibilityLabel(model.playback.playing ? "Пауза" : "Воспроизвести")
            if model.seekDirection != 0 {
                let seconds = Int(model.playback.position)
                Label(String(format: "%d:%02d", seconds / 60, seconds % 60),
                      systemImage: model.seekDirection > 0 ? "forward.fill" : "backward.fill")
                    .font(.subheadline.monospacedDigit().bold())
                    .frame(maxWidth: .infinity)
            } else if model.browsingLyrics {
                Button("К текущей строке", systemImage: "waveform") { model.browsingLyrics = false }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("followLyrics")
            } else {
                MarqueeText(model.playback.current?.title ?? "").font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
            }
            Button { model.requestLyrics() } label: {
                Image(systemName: "doc.badge.plus").frame(width: 30, height: 30)
            }.accessibilityLabel("Заменить текст")
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .animation(KlangMotion.content, value: model.browsingLyrics)
        .animation(KlangMotion.fade, value: model.seekDirection)
        .animation(KlangMotion.feedback, value: model.playback.playing)
    }
}

private struct DelayedLyricsProgress: View {
    @State private var visible = false

    var body: some View {
        ProgressView("Поиск текста в LRCLIB…")
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(!visible)
            .task {
                do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
                withAnimation(KlangMotion.fade) { visible = true }
            }
    }
}
#endif
