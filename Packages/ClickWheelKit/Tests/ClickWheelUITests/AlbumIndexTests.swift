#if os(iOS)
import XCTest
@testable import ClickWheelUI

final class AlbumIndexTests: XCTestCase {
    private func song(_ id: String, _ artist: String, _ album: String, credit: String? = nil,
                      disc: Int = 1, number: Int = 1) -> Track {
        Track(id: id, filename: id, title: id, artist: artist, album: album,
              duration: 1, added: .now, albumArtist: credit, trackNumber: number, discNumber: disc)
    }

    func testCompilationAndNamesakes() {
        let songs = [song("2", "А", " Сборник ", credit: "Радио", number: 2),
                     song("3", "Б", "сборник", credit: "РАДИО", disc: 2),
                     song("1", "А", "Сборник", credit: "Радио"),
                     song("4", "Б", "Сборник")]
        let index = AlbumIndex(songs)
        XCTAssertEqual(index.albums.count, 2)
        XCTAssertEqual(index.artists.count, 3)
        XCTAssertEqual(index.albums(for: "Б").count, 2)
        XCTAssertEqual(index.albums(for: "а").first?.count, 3)
        let filter = CollectionFilter.album(AlbumID(songs[0]), "А")
        XCTAssertEqual(filter.songs(in: songs, settings: .init()).map(\.id), ["1", "2", "3"])
    }

    func testFLACAlbumTags() throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".flac")
        defer { try? FileManager.default.removeItem(at: file) }
        var block = Data([0,0,0,0,3,0,0,0])
        for field in ["AlbumArtist=Мята", "TRACKNUMBER=03/12", "DISCNUMBER=2"] {
            block.append(contentsOf: [UInt8(field.utf8.count),0,0,0])
            block.append(contentsOf: field.utf8)
        }
        var fileData = Data("fLaC".utf8)
        fileData.append(contentsOf: [0,0,0,1,0,132,0,0,UInt8(block.count)])
        fileData.append(block)
        try fileData.write(to: file)
        let fields = try FLACComments.read(file)
        XCTAssertEqual(fields["ALBUMARTIST"]?.first, "Мята")
        XCTAssertEqual(fields["TRACKNUMBER"]?.first, "03/12")
        XCTAssertEqual(fields["DISCNUMBER"]?.first, "2")
        XCTAssertTrue(FLACComments.parse(Data([255,255,255,255])).isEmpty)
    }

    func testMissingTags() {
        let songs = [song("a", "Мята", ""), song("b", " мята  ", "  "), song("c", "Анна", "")]
        let index = AlbumIndex(songs)
        XCTAssertEqual(index.albums.count, 2)
        XCTAssertEqual(index.albums(for: "Мята").first?.count, 2)
        XCTAssertEqual(index.albums.first?.cover.albumTitle, "Без альбома")
        XCTAssertTrue(AlbumIndex([]).artists.isEmpty)
    }
}
#endif
