#if os(iOS)
import SwiftUI
import ClickWheelCore

struct ModernPlayer: View {
    let model: PrototypeModel
    let track: Track
    let wide: Bool
    @Binding var coverFrame: CGRect
    let source: CGRect
    let progress: CGFloat
    let swipe: CoverSwipe
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let reveal = reduced ? 1 : progress
        VStack(spacing: 0) {
            HStack {
                Button { model.apply(.menu) } label: {
                    Image(systemName: "chevron.down").frame(width: 30, height: 30)
                }
                .accessibilityLabel("Свернуть плеер")
                .accessibilityIdentifier("minimize")
                Spacer(minLength: 8)
                Button { model.navigate(.album(AlbumID(track))) } label: {
                    ZStack {
                        MarqueeText(track.albumTitle).font(.subheadline.weight(.semibold))
                            .id(track.albumTitle).transition(.trackLabel)
                    }
                    .animation(KlangMotion.feedback, value: track.albumTitle)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(track.albumTitle)
                .accessibilityIdentifier("playerAlbum")
                Spacer(minLength: 8)
                Button { model.present(.track(track.id)) } label: {
                    Image(systemName: "ellipsis").frame(width: 30, height: 30)
                }
                .accessibilityLabel("Действия с песней")
                .accessibilityIdentifier("modernActions")
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .padding(.vertical, 6)
            .offset(y: (source.minY - coverFrame.minY) * (1 - progress))
            .modifier(FlightOpacity(progress: reveal, range: 0.72...0.98))

            let layout = wide ? AnyLayout(HStackLayout(spacing: 32)) : AnyLayout(VStackLayout(spacing: 20))
            layout {
                Color.clear.aspectRatio(1, contentMode: .fit)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("playerSurface")) } action: {
                        coverFrame = $0
                    }
                    .contentShape([.interaction, .accessibility], Rectangle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Обложка")
                    .accessibilityValue(track.title)
                    .accessibilityIdentifier("modernCover")
                    .accessibilityAction(named: "Следующая песня") { swipe.turn(.next, in: model) }
                    .accessibilityAction(named: "Предыдущая песня") { swipe.turn(.previous, in: model) }
                    .accessibilityAction(named: "Открыть очередь") { model.present(.queue) }
                    .accessibilityElement(children: .contain)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scaleEffect(model.playback.playing || reduced ? 1 : 0.91)
                    .animation(reduced ? nil : .smooth(duration: 0.3), value: model.playback.playing)
                VStack(spacing: wide ? 10 : 20) {
                    HStack(spacing: 12) {
                        ZStack(alignment: .leading) {
                            VStack(alignment: .leading, spacing: 4) {
                                MarqueeText(track.title).font(.title2.bold()).accessibilityIdentifier("trackTitle")
                                if track.artistNames.count > 1 {
                                    Menu {
                                        ForEach(track.artistNames, id: \.self) { name in
                                            Button(name) { model.navigate(.artist(name)) }
                                        }
                                    } label: { artistLabel }
                                } else {
                                    Button { model.navigate(.artist(track.artistNames[0])) } label: { artistLabel }
                                        .accessibilityIdentifier("playerArtist")
                                }
                            }
                            .id(track.id)
                            .transition(.trackLabel)
                        }
                        .animation(KlangMotion.feedback, value: track.id)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button { model.perform(.favorite(track.id)) } label: {
                            Image(systemName: model.isFavorite ? "heart.fill" : "heart")
                                .font(.title2)
                                .contentTransition(reduced ? .opacity : .symbolEffect(.replace))
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(model.isFavorite ? "Убрать из избранного" : "В избранное")
                    }
                    .modifier(FlightOpacity(progress: reveal, range: 0.24...0.66))
                    Playhead(playback: model.playback)
                        .modifier(FlightOpacity(progress: reveal, range: 0.38...0.77))
                    HStack(spacing: 0) {
                        Button { model.perform(.shuffle) } label: {
                            Image(systemName: "shuffle").frame(width: 44, height: 44)
                                .background(.primary.opacity(model.settings.shuffle ? 0.16 : 0), in: .circle)
                        }.accessibilityLabel("Перемешать").accessibilityValue(model.settings.shuffle ? "Вкл." : "Выкл.")
                        .contextMenu {
                            Button("По порядку", systemImage: "list.number") {
                                if model.settings.shuffle { model.perform(.shuffle) }
                            }
                            Button("Перемешать заново", systemImage: "shuffle") {
                                if model.settings.shuffle { model.perform(.shuffle) }
                                model.perform(.shuffle)
                            }
                            Button("Вся медиатека", systemImage: "music.note.list") {
                                model.shuffleFrom(.all)
                            }
                            Button("Этот альбом", systemImage: "square.stack") {
                                model.shuffleFrom(.album(AlbumID(track), nil))
                            }
                        }
                        Spacer(minLength: 0)
                        transport("Предыдущий", "backward.fill", .previous)
                        Spacer(minLength: 0)
                        transport(model.playback.playing ? "Пауза" : "Воспроизвести",
                                  model.playback.playing ? "pause.fill" : "play.fill", .playPause)
                            .accessibilityIdentifier("toggle")
                        Spacer(minLength: 0)
                        transport("Следующий", "forward.fill", .next)
                        Spacer(minLength: 0)
                        Button { model.perform(.loop) } label: {
                            Image(systemName: model.settings.loop == .one ? "repeat.1" : "repeat")
                                .frame(width: 44, height: 44)
                                .background(.primary.opacity(model.settings.loop == .off ? 0 : 0.16), in: .circle)
                        }.accessibilityLabel("Повтор") .accessibilityValue(model.settings.loop.rawValue)
                        .contextMenu {
                            ForEach([LibrarySettings.Loop.off, .all, .one], id: \.rawValue) { mode in
                                Button {
                                    model.settings.loop = mode
                                    model.save()
                                } label: {
                                    Label(mode == .off ? "Без повтора" : mode == .all ? "Повтор очереди" : "Повтор песни",
                                          systemImage: mode == model.settings.loop ? "checkmark" : mode == .one ? "repeat.1" : "repeat")
                                }
                            }
                        }
                    }
                    .modifier(FlightOpacity(progress: reveal, range: 0.52...0.88))
                    HStack(spacing: wide ? 4 : 16) {
                        Button { model.present(.lyrics) } label: {
                            Image(systemName: "quote.bubble").frame(width: 44, height: 44)
                        }.accessibilityLabel("Текст песни").accessibilityIdentifier("lyrics")
                        RoutePicker().frame(width: 44, height: 44)
                        SleepControl(model: model, identifier: "playerSleepTimer")
                        Button { model.present(.queue) } label: {
                            Image(systemName: "list.bullet").frame(width: 44, height: 44)
                        }.accessibilityLabel("Далее").accessibilityIdentifier("queue")
                    }
                    .font(.title3)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
                    .glassEffect(.regular, in: .capsule)
                    .modifier(FlightOpacity(progress: reveal, range: 0.73...0.98))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .layoutPriority(wide ? 0 : 1)
                .offset(y: (source.maxY - coverFrame.maxY) * (1 - progress))
            }
            .padding(.vertical, wide ? 4 : 20)
        }
        .padding(.horizontal, wide ? 20 : 26)
        .animation(reduced ? nil : KlangMotion.feedback, value: model.settings.shuffle)
        .animation(reduced ? nil : KlangMotion.feedback, value: model.settings.loop)
        .animation(reduced ? nil : KlangMotion.feedback, value: model.isFavorite)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var artistLabel: some View {
        HStack(spacing: 5) {
            MarqueeText(track.artist.isEmpty ? track.credit : track.artist).font(.title3)
            Image(systemName: "chevron.right").font(.caption.bold())
        }
        .foregroundStyle(.secondary)
        .contentShape(Rectangle())
    }

    private func transport(_ title: String, _ symbol: String, _ action: WheelAction) -> some View {
        Button {
            if action == .playPause { model.apply(action) }
            else { swipe.turn(action, in: model) }
        } label: {
            Image(systemName: symbol)
                .contentTransition(reduced ? .opacity : .symbolEffect(.replace))
                .font(.system(size: action == .playPause ? 38 : 25, weight: .semibold))
                .frame(width: 52, height: 56)
                .animation(KlangMotion.feedback, value: symbol)
        }.accessibilityLabel(title)
    }
}
#endif
