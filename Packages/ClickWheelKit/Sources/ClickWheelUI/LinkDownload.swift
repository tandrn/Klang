#if os(iOS)
import Foundation
import Observation

final class LinkDownload: NSObject, URLSessionDownloadDelegate {
    enum Event: Sendable {
        case progress(Int64, Int64)
        case failed(String)
        case ready(URL)
    }

    private let report: @Sendable (Event) -> Void
    private let limit: Int64 = 3_221_225_472

    init(report: @escaping @Sendable (Event) -> Void) {
        self.report = report
    }

    static func link(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(Self.link(request.url?.absoluteString ?? "") == nil ? nil : request)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten done: Int64, totalBytesExpectedToWrite total: Int64) {
        if max(done, total) > limit {
            downloadTask.cancel()
            report(.failed("Файл больше 3 ГБ. Разделите его на несколько архивов."))
        } else {
            report(.progress(done, total))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { report(.failed(error.localizedDescription)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            guard let http = downloadTask.response as? HTTPURLResponse, http.statusCode == 200,
                  Self.link(http.url?.absoluteString ?? "") != nil,
                  let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size <= limit else {
                report(.failed("Сервер не вернул полный файл. Проверьте ссылку и доступ к ней."))
                return
            }
            let handle = try FileHandle(forReadingFrom: location)
            defer { try? handle.close() }
            let header = try handle.read(upToCount: 512) ?? Data()
            guard let name = Self.filename(http, header: header) else {
                report(.failed("Нужна прямая ссылка на аудиофайл или ZIP. Страницы сайтов не поддерживаются."))
                return
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let file = directory.appending(component: name)
            try FileManager.default.moveItem(at: location, to: file)
            report(.ready(file))
        } catch {
            try? FileManager.default.removeItem(at: directory)
            report(.failed(error.localizedDescription))
        }
    }

    static func filename(_ response: HTTPURLResponse, header: Data) -> String? {
        let prefix = String(decoding: header, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let mime = response.mimeType ?? ""
        guard !mime.hasPrefix("text/"), !prefix.hasPrefix("<"), !header.isEmpty else { return nil }
        let name = ((response.suggestedFilename ?? "Запись") as NSString).lastPathComponent
        let suffix = (name as NSString).pathExtension.lowercased()
        let types = ["audio/mpeg":"mp3", "audio/mp4":"m4a", "audio/x-m4a":"m4a", "audio/flac":"flac",
                     "audio/aac":"aac", "audio/wav":"wav", "audio/x-wav":"wav", "audio/aiff":"aiff"]
        let ext: String
        if header.starts(with: [80, 75, 3, 4]) { ext = "zip" }
        else if ["mp3","m4a","aac","flac","wav","aiff","aif","caf","alac","mp4"].contains(suffix) { ext = suffix }
        else if header.starts(with: Data("fLaC".utf8)) { ext = "flac" }
        else if header.starts(with: Data("ID3".utf8)) { ext = "mp3" }
        else if header.starts(with: Data("RIFF".utf8)) { ext = "wav" }
        else if header.dropFirst(4).starts(with: Data("ftyp".utf8)) { ext = "m4a" }
        else if let type = types[mime] { ext = type }
        else { return nil }
        var stem = (name as NSString).deletingPathExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.controlCharacters))
        while stem.utf8.count > 220 { stem.removeLast() }
        return (stem.isEmpty ? "Запись" : stem) + "." + ext
    }
}

@MainActor @Observable
final class DownloadState {
    var presented = false
    var input = ""
    var received: Int64 = 0
    var expected: Int64 = 0
    var message = ""
    var importing = false
    private var transfer: URLSessionDownloadTask?
    private var token = UUID()
    var active: Bool { transfer != nil || importing }
    var fraction: Double? { expected > 0 ? min(1, Double(received) / Double(expected)) : nil }

    func start(_ model: PrototypeModel, configuration: URLSessionConfiguration = .ephemeral) {
        guard !active, !model.importing, model.loaded, let url = LinkDownload.link(input) else { return }
        received = 0
        expected = 0
        message = ""
        let id = UUID()
        token = id
        let delegate = LinkDownload { [weak self, weak model] event in
            Task { @MainActor in
                guard let self, let model, self.token == id, self.transfer != nil else {
                    if case .ready(let file) = event { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
                    return
                }
                switch event {
                case .progress(let done, let total):
                    self.received = max(done, self.received)
                    self.expected = total
                case .failed(let reason):
                    self.transfer = nil
                    self.message = reason
                case .ready(let file):
                    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
                    self.transfer = nil
                    self.importing = true
                    while model.importing { try? await Task.sleep(for: .milliseconds(150)) }
                    self.message = await model.add([file], fromLink: true)
                    self.importing = false
                    self.input = ""
                }
            }
        }
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        transfer = session.downloadTask(with: url)
        transfer?.resume()
        session.finishTasksAndInvalidate()
    }

    func cancel() {
        token = UUID()
        transfer?.cancel()
        transfer = nil
        message = "Загрузка отменена"
    }
}
#endif
