#if os(iOS)
import SwiftUI
import ClickWheelCore
import UniformTypeIdentifiers


@MainActor
public struct PrototypeScreen: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var model: PrototypeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var showTuning = false
    #endif

    public init() {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-WheelUITest") {
            _model = State(initialValue: PrototypeModel(haptics: SilentWheelHaptics(),
                            library: MusicLibrary(root: SimulatorLibrary.root)))
            return
        }
        #endif
        _model = State(initialValue: PrototypeModel(haptics: SystemWheelHaptics()))
    }

    init(haptics: any WheelHaptics) {
        _model = State(initialValue: PrototypeModel(haptics: haptics))
    }

    public var body: some View {
        @Bindable var model = model
        GeometryReader { proxy in
            layout(proxy)
        }
        .background { WheelPalette(scheme).body.ignoresSafeArea() }
        .ignoresSafeArea(.keyboard)
        .task {
            #if DEBUG && targetEnvironment(simulator)
            if !model.loaded && model.library.root == SimulatorLibrary.root && !ProcessInfo.processInfo.arguments.contains("-Resume") {
                do { try await SimulatorLibrary.prepare(empty: ProcessInfo.processInfo.arguments.contains("-Empty")) }
                catch { model.notice = error.localizedDescription }
            }
            #endif
            await model.load()
        }
        .task(id: model.playback.playing) {
            guard model.playback.playing else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                model.checkpoint()
            }
        }
        .fileImporter(isPresented: $model.filePicker, allowedContentTypes: model.lyricsTarget != nil ? [.data] : model.coverTarget == nil ? [.audio, .zip] : [.image],
                      allowsMultipleSelection: model.coverTarget == nil && model.lyricsTarget == nil) { result in
            let lyrics = model.lyricsTarget
            model.lyricsTarget = nil
            let cover = model.coverTarget
            model.coverTarget = nil
            switch result {
            case .success(let urls):
                Task {
                    if let lyrics, let first = urls.first { await model.importLyrics(first, id: lyrics) }
                    else if let cover, let first = urls.first { await model.refresh(cover, image: first) }
                    else { await model.add(urls) }
                }
            case .failure(let error): model.notice = error.localizedDescription
            }
        } onCancellation: {
            model.lyricsTarget = nil
            model.coverTarget = nil
        }
        .alert("Медиатека", isPresented: Binding(get: { model.notice != nil || model.playback.error != nil },
            set: { if !$0 { model.notice = nil; model.playback.error = nil } })) {
            Button("Закрыть", role: .cancel) {}
        } message: { Text(model.playback.error ?? model.notice ?? "") }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.cancel(); model.checkpoint() }
            else { Task { await model.playback.synchronize() } }
        }
        #if DEBUG
        .sheet(isPresented: $showTuning) {
            DebugTuningView(model: model)
                .presentationDetents([.medium, .large])
        }
        #endif
    }

    // Keep a single player, lyric scroller and wheel identity through rotation.
    private func layout(_ proxy: GeometryProxy) -> some View {
        let size = proxy.size
        let wide = size.width > size.height
        let wideLyrics = wide && model.panel == .lyrics
        let expanded = model.fullLyrics
        let split = wideLyrics && !expanded
        let edgeToEdge = expanded || wideLyrics
        let side = wide ? max(0, min(size.height - 32, size.width * 0.41, 340))
                        : max(0, min(320, size.width - 88, size.height * 0.41))
        let margin: CGFloat = edgeToEdge ? 0 : wide ? 10 : 16
        let bottom = wide ? (wideLyrics ? 6.0 : 10.0) : expanded ? 0 : side + 56
        let top: CGFloat = wide && !wideLyrics ? 10 : 6
        let inset = edgeToEdge ? proxy.safeAreaInsets : EdgeInsets()
        let motion: Animation? = reduceMotion ? nil : .smooth(duration: 0.36)

        return ZStack {
            if !edgeToEdge {
                ClickWheelView(model: model)
                    .frame(width: side, height: side)
                    .offset(x: wide ? (size.width - side) / 2 - margin : 0,
                            y: wide ? 0 : (size.height - side) / 2 - 22)
                    .transition(.opacity)
            }
            HStack(spacing: 0) {
                if split, let track = model.playback.current {
                    LandscapeTransport(model: model, track: track)
                        .frame(width: size.width * 0.41)
                        .transition(.opacity)
                }
                display(split: split)
            }
            .padding(.top, inset.top + (edgeToEdge ? top : 0))
            .padding(.bottom, inset.bottom + (edgeToEdge ? bottom : 0))
            .padding(.leading, inset.leading)
            .padding(.trailing, inset.trailing)
            .background { artworkBackground }
            .clipShape(.rect(cornerRadius: edgeToEdge ? 0 : 28))
            .padding(.leading, margin - inset.leading)
            .padding(.trailing, margin - inset.trailing + (wide && !wideLyrics ? side + 22 : 0))
            .padding(.top, edgeToEdge ? -inset.top : top)
            .padding(.bottom, edgeToEdge ? -inset.bottom : bottom)
            .frame(maxWidth: wide || expanded ? size.width : 450)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(motion, value: wide)
        .animation(motion, value: edgeToEdge)
        .animation(motion, value: expanded)
    }

    private func display(split: Bool) -> some View {
        VStack(spacing: 0) {
            if !model.loaded {
                ProgressView()
            } else if model.panel != nil {
                LibraryPanelView(model: model, splitLyrics: split)
            } else if model.allTracks.isEmpty && model.filter == .all {
                emptyLibrary
            } else {
                header
                if model.inPlayer, let track = model.playback.current {
                    ItemDetailView(model: model, track: track)
                        .transition(.opacity)
                } else if model.tracks.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list").font(.largeTitle).foregroundStyle(.secondary)
                        Text(model.filter.isSearch ? "Ничего не найдено" : "Пока нет песен").font(.headline)
                        if case .playlist(let id) = model.filter, !model.allTracks.isEmpty {
                            Button("Добавить песни", systemImage: "plus") { model.present(.pick(id)) }
                                .buttonStyle(.glass)
                        } else {
                            Button(model.filter.isSearch ? "Изменить запрос" : "Все песни") {
                                if model.filter.isSearch { model.present(.edit(.search)) }
                                else { model.browse(.all) }
                            }.buttonStyle(.glass)
                        }
                    }.frame(maxHeight: .infinity)
                } else if model.listMode {
                    MenuListView(model: model)
                } else {
                    CoverCarousel(model: model)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.inPlayer)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.17), value: model.panel)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.listMode)
    }

    private var artworkBackground: some View {
        let id = model.playback.current?.id
        return ZStack {
            artworkLayer
                .id(id)
                .transition(.opacity)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: id)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var artworkLayer: some View {
            if !opaque, (model.panel == .lyrics || (model.panel == nil && model.inPlayer)), let art = model.playback.current?.artwork(in: model.library.root, small: true) {
                Image(uiImage: art).resizable().scaledToFill().scaleEffect(1.45).blur(radius: 42, opaque: true)
                    .overlay { Rectangle().fill(scheme == .dark ? Color.black.opacity(0.61) : Color.white.opacity(0.79)) }
                    .accessibilityHidden(true)
            } else {
                Rectangle().fill(WheelPalette(scheme).display)
            }
    }

    private var emptyLibrary: some View {
        VStack(spacing: 14) {
            RecordView()
                .clipShape(.circle)
                .frame(maxWidth: 132, maxHeight: 132)
                .shadow(color: .black.opacity(0.24), radius: 8, y: 5)
                .accessibilityHidden(true)
            Text("Медиатека").font(.title2.bold())
                #if DEBUG
                .modifier(TuningGesture(model: model, presented: $showTuning))
                #endif
            if model.importing { ProgressView("Импорт…") }
            else {
                Button("Добавить из «Файлов»", systemImage: "plus") { model.perform(.importFiles) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("import")
            }
        }
        .padding()
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button { if model.inPlayer || model.insideAlbum { model.apply(.menu) } else { model.listMode.toggle() } } label: {
                Image(systemName: (model.inPlayer || model.insideAlbum) ? "chevron.left" : model.listMode ? "square.stack" : "list.bullet")
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel((model.inPlayer || model.insideAlbum) ? "Назад" : model.listMode ? "Обложки" : "Список")
            .accessibilityIdentifier("layout")
            if !model.inPlayer, model.playback.current != nil {
                Button { model.present(.edit(.search)) } label: {
                    Image(systemName: "magnifyingglass").frame(width: 30, height: 30)
                }
                .accessibilityLabel("Поиск")
            }
            if model.inPlayer { Color.clear.frame(width: 44, height: 1).accessibilityHidden(true) }
            Spacer(minLength: 0)
            Button {
                #if DEBUG
                guard !showTuning else { return }
                #endif
                if model.inPlayer { model.apply(.options) } else { model.present(.home) }
            } label: {
                HStack(spacing: 4) {
                    MarqueeText(model.panelTitle)
                    Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
                }
            }
                .buttonStyle(.plain)
                .accessibilityLabel(model.panelTitle)
                .accessibilityIdentifier("libraryMenu")
                .font(.headline)
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .minimumScaleFactor(0.75)
                .frame(minHeight: 44)
                #if DEBUG
                .modifier(TuningGesture(model: model, presented: $showTuning))
                #endif
            Spacer(minLength: 0)
            if !model.inPlayer, model.playback.current != nil {
                Button { model.showCurrent() } label: {
                    Image(systemName: "waveform").frame(width: 30, height: 30)
                }
                .accessibilityLabel("Текущий трек")
                .accessibilityIdentifier("nowPlaying")
            }
            if model.inPlayer {
                Button { model.present(.queue) } label: {
                    Image(systemName: "list.bullet").frame(width: 30, height: 30)
                }
                .accessibilityLabel("Далее")
                .accessibilityIdentifier("queue")
                RoutePicker().frame(width: 44, height: 44).glassEffect(.regular, in: .circle)
            } else if model.importing { ProgressView().frame(width: 44, height: 44) }
            else {
                Button { model.perform(.importFiles) } label: {
                    Image(systemName: "plus").frame(width: 30, height: 30)
                }
                .accessibilityLabel("Добавить из «Файлов»")
                .accessibilityIdentifier("import")
            }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
#endif
