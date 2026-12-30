#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers

struct FolderAccess: Codable {
    let name: String
    let bookmark: Data
    var imported: [String: Stamp] = [:]

    struct Stamp: Codable, Equatable {
        let size: Int
        let date: Date
    }

    static let types: Set<String> = ["zip","mp3","m4a","aac","flac","wav","aiff","aif","caf","alac"]
}

extension MusicLibrary {
    func folderAccess(_ url: URL) throws -> FolderAccess {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try FolderAccess(name: url.lastPathComponent, bookmark: url.bookmarkData(options: .minimalBookmark))
    }

    func pendingFiles(_ directory: URL, access: FolderAccess) throws -> [(URL, FolderAccess.Stamp)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey,.isSymbolicLinkKey,.contentModificationDateKey,.fileSizeKey]
        let items = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys),
                                                                options: .skipsHiddenFiles)
        return items.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap { url in
                guard FolderAccess.types.contains(url.pathExtension.lowercased()),
                      let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
                      info.isSymbolicLink != true, let size = info.fileSize, size > 0 else { return nil }
                let stamp = FolderAccess.Stamp(size: size, date: info.contentModificationDate ?? .distantPast)
                return access.imported[url.lastPathComponent] == stamp ? nil : (url, stamp)
            }
    }
}

@Observable @MainActor
final class ImportFolder {
    var presented = false
    var scanning = false
    var status = ""

    func connect(_ url: URL, model: PrototypeModel) async {
        do {
            model.settings.folder = try await model.library.folderAccess(url)
            model.save()
            await scan(model)
        } catch { status = "Нет доступа к папке. Выберите её ещё раз." }
    }

    func scan(_ model: PrototypeModel) async {
        guard model.loaded, !scanning, !model.importing, var access = model.settings.folder else { return }
        scanning = true
        defer { scanning = false }
        do {
            var stale = false
            let directory = try URL(resolvingBookmarkData: access.bookmark, options: .withoutUI,
                                    relativeTo: nil, bookmarkDataIsStale: &stale)
            let scoped = directory.startAccessingSecurityScopedResource()
            defer { if scoped { directory.stopAccessingSecurityScopedResource() } }
            if stale {
                let fresh = try await model.library.folderAccess(directory)
                access = FolderAccess(name: fresh.name, bookmark: fresh.bookmark, imported: access.imported)
                model.settings.folder = access
                model.save()
            }
            let pending = try await model.library.pendingFiles(directory, access: access)
            let before = model.allTracks.count
            var failures: [String] = []
            for (index, item) in pending.enumerated() {
                guard !Task.isCancelled, !model.importing else { break }
                status = "Импорт \(index + 1) из \(pending.count)"
                let (url, stamp) = item
                var success = false
                let summary = await model.add([url], fromLink: true) { success = true }
                if success {
                    model.settings.folder?.imported[url.lastPathComponent] = stamp
                    model.save()
                } else { failures.append(summary) }
            }
            status = pending.isEmpty ? "Новых файлов нет" : "Добавлено треков: \(model.allTracks.count - before)"
            if let first = failures.first { status += "\nОшибок: \(failures.count)\n" + first }
        } catch {
            status = "Папка недоступна. Проверьте подключение или выберите её заново."
        }
    }
}

struct FolderSheet: View {
    let model: PrototypeModel
    @State private var choosing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let folder = model.folder
        NavigationStack {
            Form {
                Section {
                    if let access = model.settings.folder {
                        Label(access.name, systemImage: "folder")
                        if folder.scanning { ProgressView() }
                        if !folder.status.isEmpty { Text(folder.status).foregroundStyle(.secondary) }
                        Button("Проверить сейчас") { Task { await folder.scan(model) } }
                        Button("Отключить папку", role: .destructive) {
                            model.settings.folder = nil
                            model.save()
                            folder.status = ""
                        }
                    } else {
                        Button("Выбрать папку", systemImage: "folder.badge.plus") { choosing = true }
                        if !folder.status.isEmpty { Text(folder.status) }
                    }
                } footer: {
                    Text("Выберите отдельную папку для музыки. Плеер добавит все аудиофайлы и ZIP из неё сейчас и проверит новые при открытии приложения. Вложенные папки пропускаются. Оригиналы останутся на месте.")
                }.disabled(folder.scanning || model.importing)
            }
            .navigationTitle("Автоимпорт").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): Task { await folder.connect(url, model: model) }
            case .failure(let error): folder.status = error.localizedDescription
            }
        }
        .tint(.primary)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
#endif
