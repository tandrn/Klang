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
        @Bindable var download = model.download
        @Bindable var folder = model.folder
        GeometryReader { proxy in
            ZStack {
                if model.modern && model.loaded {
                    ModernScreen(model: model, wide: proxy.size.width > proxy.size.height) {
                        artworkBackground
                    }
                    .accessibilityHidden(true, isEnabled: !model.modernBase)
                    .allowsHitTesting(model.modernBase)
                }
                if !model.loaded {
                    ProgressView().accessibilityLabel("Загрузка медиатеки")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else if !model.modernBase {
                    layout(proxy)
                        .modifier(FlightOpacity(progress: model.closingLyrics ? 0 : 1, range: KlangMotion.lyricsReveal))
                        .offset(y: model.closingLyrics && !reduceMotion ? 12 : 0)
                        .allowsHitTesting(!model.closingLyrics)
                        .transition(panelTransition)
                        .zIndex(1)
                }
            }
            .animation(KlangMotion.fade, value: model.loaded)
            .animation(reduceMotion ? KlangMotion.fade : KlangMotion.lyrics, value: model.modernBase)
            .animation(reduceMotion ? KlangMotion.fade : KlangMotion.panel, value: model.modern)
        }
        .background { WheelPalette(scheme).body.ignoresSafeArea() }
        .background { DisplayRefresh(active: scenePhase == .active).allowsHitTesting(false) }
        .tint(scheme == .dark ? .white : .black)
        .ignoresSafeArea(.keyboard, edges: model.modern ? [] : .bottom)
        .sheet(isPresented: Binding(get: { model.modern && model.panel == .queue }, set: { shown in
            if !shown && model.panel == .queue { model.present(nil) }
        })) {
            ModernQueue(model: model).tint(scheme == .dark ? .white : .black)
        }
        .sheet(item: $model.pickingSongs) { list in
            PlaylistPicker(model: model, listID: list.id)
                .tint(scheme == .dark ? .white : .black)
        }
        .sheet(item: $model.lyricsTimingSong) { song in
            LyricsTimingEditor(model: model, song: song)
                .tint(scheme == .dark ? .white : .black)
        }
        .onChange(of: model.playback.current?.id) { _, id in
            if model.lyricsTimingSong?.id != id { model.lyricsTimingSong = nil }
        }
        .sheet(isPresented: $folder.presented) { FolderSheet(model: model) }
        .sheet(isPresented: $download.presented) { DownloadSheet(model: model) }
        .sheet(isPresented: Binding(get: { model.compactMenu }, set: { shown in
            if !shown && model.compactMenu { model.present(nil) }
        })) {
            ModernMenu(model: model)
                .tint(scheme == .dark ? .white : .black)
        }
        .task {
            #if DEBUG && targetEnvironment(simulator)
            if !model.loaded && model.library.root == SimulatorLibrary.root && !ProcessInfo.processInfo.arguments.contains("-Resume") {
                do { try await SimulatorLibrary.prepare(empty: ProcessInfo.processInfo.arguments.contains("-Empty")) }
                catch { model.notice = error.localizedDescription }
            }
            #endif
            await model.load()
            await folder.scan(model)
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
        .onOpenURL { url in
            guard url.isFileURL else { return }
            Task {
                while !model.loaded || model.importing || model.folder.scanning {
                    do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                }
                let message = await model.add([url], fromLink: true)
                model.notice = message
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.cancel(); model.checkpoint() }
            else { Task { await model.playback.synchronize(); await folder.scan(model) } }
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
        let edgeToEdge = expanded || wideLyrics || model.modern
        let side = wide ? max(0, min(size.height - 32, size.width * 0.41, 340))
                        : max(0, min(320, size.width - 88, size.height * 0.41))
        let margin: CGFloat = edgeToEdge ? 0 : wide ? 10 : 16
        let bottom = edgeToEdge ? (wide ? 6.0 : 0) : wide ? 10 : side + 56
        let top: CGFloat = wide && !wideLyrics ? 10 : 6
        let inset = edgeToEdge ? proxy.safeAreaInsets : EdgeInsets()
        let motion: Animation? = reduceMotion ? nil : .smooth(duration: 0.36)

        return ZStack {
            if !edgeToEdge {
                ClickWheelView(model: model)
                    .frame(width: side, height: side)
                    .overlay(alignment: .topTrailing) {
                        if model.inPlayer && model.panel == nil {
                            Button { model.present(.lyrics) } label: {
                                Image(systemName: "quote.bubble").font(.title3).frame(width: 30, height: 30)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .accessibilityLabel("Текст песни")
                            .accessibilityIdentifier("lyrics")
                            .offset(x: wide ? 0 : 20)
                            .transition(.opacity)
                        }
                    }
                    .animation(reduceMotion ? KlangMotion.fade : KlangMotion.content, value: model.panel == nil && model.inPlayer)
                    .offset(x: wide ? (size.width - side) / 2 - margin : 0,
                            y: wide ? 0 : (size.height - side) / 2 - 22)
                    .transition(.opacity)
            }
            HStack(spacing: 0) {
                // Keep the column host stable so the transcript never changes
                // identity. Remove hidden controls from both UIKit and accessibility.
                if model.panel == .lyrics, let track = model.playback.current {
                    ZStack {
                        if split {
                            LandscapeTransport(model: model, track: track)
                                .transition(.opacity)
                        }
                    }
                        .environment(\.playbackMotionActive, split && !model.closingLyrics)
                        .frame(width: size.width * 0.41)
                        .frame(width: split ? size.width * 0.41 : 0)
                        .clipped()
                        .opacity(split ? 1 : 0)
                        .allowsHitTesting(split)
                        .accessibilityHidden(!split)
                }
                display(split: split)
                    .clipped()
            }
            .padding(.top, inset.top + (edgeToEdge ? top : 0))
            .padding(.bottom, inset.bottom + (edgeToEdge ? bottom : 0))
            .padding(.leading, inset.leading)
            .padding(.trailing, inset.trailing)
            .background {
                // In Modern the expanded player owns the backdrop throughout the dissolve.
                if !(model.modern && model.inPlayer && model.panel == .lyrics && model.playback.current != nil) {
                    artworkBackground
                }
            }
            .clipShape(.rect(cornerRadius: edgeToEdge ? 0 : 28))
            .padding(.leading, margin - inset.leading)
            .padding(.trailing, margin - inset.trailing + (wide && !edgeToEdge ? side + 22 : 0))
            .padding(.top, edgeToEdge ? -inset.top : top)
            .padding(.bottom, edgeToEdge ? -inset.bottom : bottom)
            .frame(maxWidth: wide || edgeToEdge ? size.width : 450)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Let rotation use the system layout transaction. A separate animation
        // for geometry changes makes the transcript lag behind its new column.
        .animation(motion, value: expanded)
    }

    private var panelTransition: AnyTransition {
        if model.modern && model.inPlayer && model.panel == .lyrics {
            return .lyricsEntrance(reduced: reduceMotion)
        }
        return reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity)
    }

    private func display(split: Bool) -> some View {
        VStack(spacing: 0) {
            if model.panel != nil {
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
        .animation(reduceMotion ? KlangMotion.fade : KlangMotion.content, value: model.inPlayer)
        .animation(reduceMotion ? KlangMotion.fade : KlangMotion.content, value: model.panel)
        .animation(reduceMotion ? KlangMotion.fade : KlangMotion.content, value: model.listMode)
    }

    private var artworkBackground: some View {
        let id = model.playback.current?.id
        return ZStack {
            artworkLayer
                .id(id)
                .transition(.opacity)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: id)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.42), value: model.settings.albumColors)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var artworkLayer: some View {
            if !opaque, (model.panel == .lyrics || model.modern || (model.panel == nil && model.inPlayer)), let art = model.playback.current?.artwork(in: model.library.root, small: true) {
                ArtworkWash(image: art, saturation: model.modern && model.settings.albumColors == true ? 1.35 : 0)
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
                Button("По ссылке", systemImage: "link") { model.download.presented = true }
                Button("Добавить из «Файлов»", systemImage: "plus") { model.perform(.importFiles) }
                    .modifier(ProminentActionStyle())
                    .controlSize(.large)
                    .accessibilityIdentifier("import")
                Button("Настройки", systemImage: "gearshape") { model.present(.more) }
                    .buttonStyle(.glass)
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
