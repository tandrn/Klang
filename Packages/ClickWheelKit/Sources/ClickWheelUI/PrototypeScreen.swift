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
            // Geometry is inside the safe area; wheel ends >= 22pt above it.
            let side = max(0, min(320, proxy.size.width - 88, proxy.size.height * 0.41))
            VStack(spacing: 34) {
                display
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                ClickWheelView(model: model)
                    .frame(width: side, height: side)
                    .padding(.bottom, 22)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .frame(maxWidth: 450)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { WheelPalette(scheme).body.ignoresSafeArea() }
        .ignoresSafeArea(.keyboard)
        .task {
            #if DEBUG && targetEnvironment(simulator)
            if !model.loaded && model.library.root == SimulatorLibrary.root {
                do { try await SimulatorLibrary.prepare(empty: ProcessInfo.processInfo.arguments.contains("-Empty")) }
                catch { model.notice = error.localizedDescription }
            }
            #endif
            await model.load()
        }
        .fileImporter(isPresented: $model.filePicker, allowedContentTypes: model.coverTarget == nil ? [.audio, .zip] : [.image],
                      allowsMultipleSelection: model.coverTarget == nil) { result in
            let cover = model.coverTarget
            model.coverTarget = nil
            switch result {
            case .success(let urls):
                Task {
                    if let cover, let first = urls.first { await model.refresh(cover, image: first) }
                    else { await model.add(urls) }
                }
            case .failure(let error): model.notice = error.localizedDescription
            }
        }
        .alert("Медиатека", isPresented: Binding(get: { model.notice != nil || model.playback.error != nil },
            set: { if !$0 { model.notice = nil; model.playback.error = nil } })) {
            Button("Закрыть", role: .cancel) {}
        } message: { Text(model.playback.error ?? model.notice ?? "") }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.cancel() }
            else { Task { await model.playback.synchronize() } }
        }
        #if DEBUG
        .sheet(isPresented: $showTuning) {
            DebugTuningView(model: model)
                .presentationDetents([.medium, .large])
        }
        #endif
    }

    private var display: some View {
        VStack(spacing: 0) {
            if !model.loaded {
                ProgressView()
            } else if model.panel != nil {
                LibraryPanelView(model: model)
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
        .background {
            if !opaque, model.panel == nil, model.inPlayer, let art = model.playback.current?.artwork(in: model.library.root, small: true) {
                Image(uiImage: art).resizable().scaleEffect(1.45).blur(radius: 42, opaque: true)
                    .overlay { Rectangle().fill(scheme == .dark ? Color.black.opacity(0.61) : Color.white.opacity(0.79)) }
                    .accessibilityHidden(true)
            } else {
                Rectangle().fill(WheelPalette(scheme).display)
            }
        }
        .clipShape(.rect(cornerRadius: 28))
        .padding(model.settings.showBezel == true ? (scheme == .dark ? 6 : 3) : 0)
        .background {
            if model.settings.showBezel != true { EmptyView() }
            else if scheme == .dark {
                RoundedRectangle(cornerRadius: 34).fill(.black)
            } else {
                RoundedRectangle(cornerRadius: 31)
                    .fill(.linearGradient(colors: [Color(white: 0.69), Color(white: 0.81), Color(white: 0.94)],
                                          startPoint: .top, endPoint: .bottom))
                    .strokeBorder(.black.opacity(0.13), lineWidth: 0.5)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 34)
                .strokeBorder(.white.opacity(scheme == .dark && model.settings.showBezel == true ? 0.13 : 0), lineWidth: 0.5)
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
