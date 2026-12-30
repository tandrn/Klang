#if os(iOS)
import XCTest
@testable import ClickWheelUI

private final class StubLyrics: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"duration":60,"syncedLyrics":"[00:02.30]Test","plainLyrics":"Plain"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
final class LRCLIBTests: XCTestCase {
    func testCacheAndPriority() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let song = Track(id: "a", filename: "audio.wav", title: "Тест + &", artist: "A", album: "B", duration: 60, added: .now)
        let url = try XCTUnwrap(LRCLIB.request(song).url)
        XCTAssertTrue(url.absoluteString.contains("%2B%20%26"))
        let folder = root.appending(path: song.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try JSONEncoder().encode(song).write(to: folder.appending(path: "track.json"))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubLyrics.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let library = MusicLibrary(root: root)
        let found = try await library.fetchLyrics(song, session: session)
        XCTAssertEqual(found, [TimedLine(time: 2.3, text: "Test")])
        let offline = await MusicLibrary(root: root).lyrics(song.id)
        XCTAssertEqual(offline, found)
        try Data("[00:05]Local".utf8).write(to: folder.appending(path: "lyrics.lrc"))
        let local = try await library.fetchLyrics(song, session: session)
        XCTAssertEqual(local.first?.text, "Local")
    }

    func testPlainAndMismatch() {
        let record = LRCLIB.Record(duration: 100, instrumental: false, syncedLyrics: nil, plainLyrics: "Sample")
        XCTAssertEqual(record.lines(for: 100).first?.time, -1)
        XCTAssertTrue(record.lines(for: 120).isEmpty)
    }
}
#endif
