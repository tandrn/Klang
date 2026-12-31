import XCTest

@MainActor
final class WheelInteractionTests: XCTestCase {
    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: (name.hasPrefix("Wide") || name.hasPrefix("LyricsRotation")) ? XCUIScreen.main.screenshot() : app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAudioOptions() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf"]
        app.launch()
        app.buttons["Действия с песней"].firstMatch.tap()
        app.buttons["Файлы песни"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Перечитать теги"].firstMatch.waitForExistence(timeout: 4))
        capture("SoundDetails", app)
        app.terminate()
        app.launch()
        app.buttons["modernSettings"].tap()
        XCTAssertTrue(app.switches["albumColors"].waitForExistence(timeout: 4))
        capture("AudioOptions", app)
        app.buttons["scanLyrics"].firstMatch.tap()
        capture("AudioOptions", app)
    }

    func testListening() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf", "-ShortListen"]
        app.launch()
        XCTAssertTrue(app.buttons["song-0"].waitForExistence(timeout: 10))
        app.buttons["song-0"].tap()
        app.buttons["miniQueue"].tap()
        XCTAssertTrue(app.buttons["sleepTimer"].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 4))
        capture("ModernQueue", app)
        app.buttons["sleepTimer"].firstMatch.tap()
        capture("Timer", app)
        app.buttons["До конца песни"].firstMatch.tap()
        app.buttons["Закрыть"].firstMatch.tap()
        app.buttons["history"].firstMatch.tap()
        XCTAssertFalse(app.buttons["catalogSong-0"].exists)
        XCTAssertTrue(app.buttons["catalogSong-0"].waitForExistence(timeout: 16))
        capture("History", app)
        app.tabBars.buttons["Плейлисты"].firstMatch.tap()
        app.buttons["smart-calendar.badge.plus"].firstMatch.tap()
        capture("Smart", app)
    }

    func testFavoritesClearance() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf", "-LongFavorites"]
        app.launch()
        XCTAssertTrue(app.buttons["song-0"].waitForExistence(timeout: 12))
        app.buttons["song-0"].tap()
        let mini = app.buttons["miniPlayer"]
        for title in ["Избранное", "Медиатека", "Поиск"] {
            app.tabBars.buttons[title].firstMatch.tap()
            let point = app.collectionViews.firstMatch
            point.swipeUp(velocity: .fast)
            let last = app.buttons["song-15"]
            XCTAssertTrue(last.waitForExistence(timeout: 3))
            capture("FavoritesBottom" + title, app)
            XCTAssertLessThan(last.frame.maxY, mini.frame.minY)
            if title == "Избранное" {
                last.tap()
                XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 3))
                app.buttons["minimize"].tap()
                XCTAssertTrue(mini.label.contains("Платформа"))
            }
        }
    }

    func testLyricsReturn() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf", "-Lyrics"]
        app.launch()
        app.buttons["song-0"].tap()
        let mini = app.buttons["miniPlayer"]
        XCTAssertTrue(mini.waitForExistence(timeout: 4))
        mini.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5)).tap()
        for expanded in [false, true] {
            let lyrics = app.buttons["lyrics"]
            XCTAssertTrue(lyrics.waitForExistence(timeout: 4))
            lyrics.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(app.buttons["Первая строка"].waitForExistence(timeout: 4))
            if expanded { app.buttons["expandLyrics"].tap() }
            app.buttons["Закрыть"].tap()
            XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.buttons["Закрыть"].exists)
        }
    }

    func testInteractivePlayerTransition() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf"]
        app.launch()
        app.buttons["song-0"].tap()
        let mini = app.buttons["miniPlayer"]
        let minimize = app.buttons["minimize"]
        let cover = app.descendants(matching: .any)["modernCover"]
        XCTAssertTrue(mini.waitForExistence(timeout: 4))
        let title = mini.label
        let origin = mini.frame.midY
        XCTAssertTrue(mini.isHittable)
        XCTAssertFalse(minimize.isHittable)
        capture("PlayerCollapsed", app)

        func drag(_ element: XCUIElement, by dy: CGFloat) {
            let start = element.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.08, thenDragTo: start.withOffset(.init(dx: 0, dy: dy)),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
        }

        drag(mini, by: -48)
        XCTAssertTrue(mini.isHittable)
        XCTAssertFalse(minimize.isHittable)
        XCTAssertEqual(mini.label, title)
        drag(mini, by: -app.frame.height * 0.4)
        XCTAssertTrue(minimize.wait(for: \.isHittable, toEqual: true, timeout: 3))
        XCTAssertFalse(mini.isHittable)
        let expanded = minimize.frame
        capture("PlayerExpanded", app)
        drag(cover, by: 62)
        XCTAssertTrue(minimize.wait(for: \.frame, toEqual: expanded, timeout: 2))
        XCTAssertTrue(minimize.isHittable)
        drag(cover, by: app.frame.height * 0.44)
        XCTAssertTrue(mini.wait(for: \.isHittable, toEqual: true, timeout: 3))
        XCTAssertFalse(minimize.isHittable)
        XCTAssertEqual(mini.frame.midY, origin, accuracy: 1)
        XCTAssertEqual(mini.label, title)
        mini.tap()
        XCTAssertTrue(minimize.wait(for: \.isHittable, toEqual: true, timeout: 3))
        minimize.tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 3))
        let toggle = app.buttons["miniToggle"]
        toggle.tap()
        XCTAssertEqual(toggle.label, "Воспроизвести")
    }

    func testModernPlayback() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf"]
        app.launch()
        app.buttons["song-0"].tap()
        app.buttons["miniPlayer"].tap()
        let toggle = app.buttons["toggle"]
        let elapsed = app.staticTexts["elapsed"]
        let slider = app.sliders["seek"]
        let cover = app.descendants(matching: .any)["modernCover"]
        XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertEqual(toggle.label, "Пауза")
        let area = cover.frame
        capture("ModernPlaying", app)
        toggle.tap()
        XCTAssertEqual(toggle.label, "Воспроизвести")
        let paused = elapsed.label
        capture("ModernPaused", app)
        XCTAssertEqual(area, cover.frame)
        XCTAssertEqual(elapsed.label, paused)
        toggle.tap()
        XCTAssertEqual(toggle.label, "Пауза")
        toggle.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        XCTAssertEqual(toggle.label, "Воспроизвести")
        func point(_ x: CGFloat) -> XCUICoordinate {
            slider.coordinate(withNormalizedOffset: .init(dx: x, dy: 0.5))
        }
        func position() throws -> Int {
            let parts = elapsed.label.split(separator: ":").compactMap { Int($0) }
            XCTAssertEqual(parts.count, 2)
            return try XCTUnwrap(parts.first) * 60 + XCTUnwrap(parts.last)
        }
        XCTAssertGreaterThanOrEqual(slider.frame.height, 44)
        point(0.12).press(forDuration: 0.18, thenDragTo: point(0.68), withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertEqual(toggle.label, "Воспроизвести")
        XCTAssertEqual(elapsed.label, "0:52")
        XCTAssertEqual(app.staticTexts["remaining"].label, "−0:25")
        XCTAssertEqual(slider.value as? String, elapsed.label)
        capture("ModernSeek", app)
        toggle.tap()
        XCTAssertEqual(toggle.label, "Пауза")
        point(0.69).press(forDuration: 0.18, thenDragTo: point(0.3), withVelocity: .slow, thenHoldForDuration: 0.32)
        XCTAssertEqual(toggle.label, "Пауза")
        XCTAssertEqual(try position(), 23, accuracy: 4)
        toggle.tap()
        XCTAssertEqual(toggle.label, "Воспроизвести")
        point(0.50).tap()
        XCTAssertEqual(elapsed.label, "0:38")
        let fine = point(0.81).withOffset(.init(dx: 0, dy: 146))
        point(0.50).press(forDuration: 0.12, thenDragTo: fine, withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertTrue(toggle.isHittable)
        let selected = try position()
        XCTAssertEqual(selected, 51, accuracy: 3)
        XCTAssertEqual(toggle.label, "Воспроизвести")
        XCTAssertEqual(slider.value as? String, elapsed.label)
        toggle.tap()
        XCTAssertEqual(toggle.label, "Пауза")
        let resumed = (2...4).map { "0:\(selected + $0)" }
        let advances = expectation(for: NSPredicate(format: "label IN %@", resumed), evaluatedWith: elapsed)
        wait(for: [advances], timeout: 5)
    }

    func testModernSeekContinuity() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf", "-LongLabels"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        app.buttons["song-0"].tap()
        app.buttons["miniToggle"].tap()
        app.buttons["miniPlayer"].tap()
        let elapsed = app.staticTexts["elapsed"]
        let slider = app.sliders["seek"]
        let toggle = app.buttons["toggle"]
        let cover = app.descendants(matching: .any)["modernCover"]
        XCTAssertTrue(slider.wait(for: \.isHittable, toEqual: true, timeout: 4))
        slider.coordinate(withNormalizedOffset: .init(dx: 0.6, dy: 0.5)).tap()
        XCTAssertEqual(elapsed.label, "0:46")
        cover.swipeDown()
        XCTAssertTrue(app.buttons["miniPlayer"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["miniToggle"].label, "Воспроизвести")
        app.buttons["miniPlayer"].tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 3))
        XCTAssertEqual(elapsed.label, "0:46")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(slider.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertLessThan(cover.frame.maxX, slider.frame.minX)
        XCTAssertEqual(elapsed.label, "0:46")
        let start = slider.coordinate(withNormalizedOffset: .init(dx: 0.6, dy: 0.5))
        let end = slider.coordinate(withNormalizedOffset: .init(dx: 0.20, dy: 0.5))
        start.press(forDuration: 0.12, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        XCTAssertEqual(elapsed.label, "0:15")
        XCTAssertEqual(toggle.label, "Воспроизвести")
        XCTAssertEqual(app.staticTexts["trackTitle"].label, "До самого последнего маяка")
        capture("WideModernSeek", app)
        cover.swipeLeft()
        XCTAssertEqual(cover.value as? String, "Перевал")
        XCTAssertEqual(toggle.label, "Пауза")
        XCTAssertTrue(["0:00", "0:01", "0:02"].contains(elapsed.label))
    }

    func testModernCoverPaging() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf"]
        app.launch()
        app.buttons["song-0"].tap()
        app.buttons["miniPlayer"].tap()
        let cover = app.descendants(matching: .any)["modernCover"]
        let title = app.staticTexts["trackTitle"]
        let album = app.buttons["playerAlbum"]
        XCTAssertTrue(cover.waitForExistence(timeout: 4))
        XCTAssertTrue(app.frame.contains(cover.frame), "Обложка выходит за экран: \(cover.frame)")
        XCTAssertEqual(cover.frame.width, cover.frame.height, accuracy: 1)

        func drag(from x: CGFloat, by distance: CGFloat) {
            let start = cover.coordinate(withNormalizedOffset: .init(dx: x, dy: 0.5))
            start.press(forDuration: 0.08, thenDragTo: start.withOffset(.init(dx: distance, dy: 0)),
                        withVelocity: .slow, thenHoldForDuration: 0.32)
        }

        drag(from: 0.55, by: -32)
        XCTAssertEqual(title.label, "Прилив")
        drag(from: 0.85, by: -cover.frame.width * 0.58)
        XCTAssertEqual(title.label, "Перевал")
        XCTAssertEqual(album.label, "Атлас")
        XCTAssertEqual(cover.value as? String, title.label)
        capture("NextCover", app)
        drag(from: 0.15, by: cover.frame.width * 0.5)
        XCTAssertEqual(title.label, "Прилив")
        cover.swipeRight(velocity: .fast)
        XCTAssertEqual(title.label, "Тишина")
        cover.swipeLeft(velocity: .fast)
        XCTAssertEqual(title.label, "Прилив")
        app.buttons["Предыдущий"].firstMatch.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        XCTAssertEqual(title.label, "Поздний поезд")
        XCTAssertEqual(album.label, "Город")
        capture("RapidCoverChange", app)
        cover.swipeUp()
        XCTAssertTrue(app.navigationBars["Очередь"].waitForExistence(timeout: 3))
        app.buttons["Закрыть"].firstMatch.tap()
        cover.swipeDown()
        let mini = app.buttons["miniPlayer"]
        XCTAssertTrue(mini.wait(for: \.isHittable, toEqual: true, timeout: 3))
        XCTAssertTrue(mini.label.contains("Поздний поезд"), mini.label)
    }

    func testTwoSongCoverPaging() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf"]
        app.launch()
        app.tabBars.buttons["Плейлисты"].tap()
        let pair = app.buttons.matching(identifier: "playlistLink")
            .matching(NSPredicate(format: "label CONTAINS %@", "В наушниках")).firstMatch
        XCTAssertTrue(pair.waitForExistence(timeout: 4))
        pair.tap()
        app.buttons["Слушать"].firstMatch.tap()
        app.buttons["miniToggle"].tap()
        app.buttons["miniPlayer"].tap()
        let cover = app.descendants(matching: .any)["modernCover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 4))
        let start = cover.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.08, thenDragTo: start.withOffset(.init(dx: 32, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.25)
        XCTAssertEqual(app.buttons["toggle"].label, "Воспроизвести")
        XCTAssertEqual(cover.value as? String, "Прилив")
        for _ in 0..<2 {
            cover.swipeLeft()
            XCTAssertEqual(cover.value as? String, "Перевал")
            cover.swipeLeft()
            XCTAssertEqual(cover.value as? String, "Прилив")
            cover.swipeRight()
            XCTAssertEqual(cover.value as? String, "Перевал")
            cover.swipeRight()
            XCTAssertEqual(cover.value as? String, "Прилив")
        }
    }

    func testMiniGestures() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf"]
        app.launch()
        app.tabBars.buttons["Плейлисты"].firstMatch.tap()
        app.buttons["playlistLink"].firstMatch.tap()
        app.buttons["catalogSong-0"].tap()
        let mini = app.buttons["miniPlayer"]
        XCTAssertTrue(mini.waitForExistence(timeout: 4))
        app.buttons["catalogSong-2"].swipeUp()
        capture("PlaylistBottom", app)
        XCTAssertLessThan(app.buttons["catalogSong-5"].frame.maxY, mini.frame.minY)
        mini.swipeLeft()
        XCTAssertTrue(mini.label.contains("Перевал"), mini.label)
        mini.swipeRight()
        XCTAssertTrue(mini.label.contains("Прилив"), mini.label)
        mini.swipeUp()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 3))
        app.buttons["lyrics"].tap()
        app.buttons["Закрыть"].tap()
        app.buttons["minimize"].tap()
        app.tabBars.buttons["Альбомы"].tap()
        app.buttons["albumTile"].firstMatch.swipeUp()
        capture("AlbumBottom", app)
        let tiles = app.buttons.matching(identifier: "albumTile")
        XCTAssertLessThan(tiles.element(boundBy: tiles.count - 1).frame.maxY, mini.frame.minY)
        app.tabBars.buttons["Медиатека"].tap()
        app.buttons["sortDirection"].tap()
        capture("Sorting", app)
        app.buttons["miniToggle"].tap()
        mini.swipeDown()
        XCTAssertTrue(mini.waitForNonExistence(timeout: 3))
        app.buttons["song-0"].tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["sortMenu"].isHittable)
        XCTAssertTrue(mini.label.contains("Тишина"))
        app.buttons["sortMenu"].tap()
        app.buttons["Случайный порядок"].tap()
        app.buttons["sortAgain"].tap()
        capture("RandomOrder", app)
        app.buttons["sortMenu"].tap()
        app.buttons["Порядок импорта"].tap()
        XCTAssertTrue(app.buttons["song-0"].label.contains("Прилив"))
        app.buttons["song-0"].tap()
        XCTAssertTrue(mini.label.contains("Прилив"))
        XCTAssertTrue(app.buttons["sortMenu"].isHittable)
        capture("LibraryInline", app)
        mini.tap()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 3))
    }

    func testShelf() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Плейлисты"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Плейлисты"].firstMatch.tap()
        XCTAssertTrue(app.buttons["playlistLink"].firstMatch.waitForExistence(timeout: 4))
        capture("Shelf", app)
        app.buttons["playlistLink"].firstMatch.tap()
        XCTAssertTrue(app.buttons["catalogSong-0"].waitForExistence(timeout: 4))
        app.buttons["catalogSong-0"].tap()
        XCTAssertTrue(app.buttons["miniQueue"].waitForExistence(timeout: 3))
        capture("PlaylistDetail", app)
        app.buttons["catalogSong-1"].swipeLeft()
        app.buttons["Убрать из плейлиста"].firstMatch.tap()
        app.buttons["addSongs"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        capture("AddTracks", app)
        field.tap()
        field.typeText("Перевал")
        let add = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pick-'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        capture("PickedTracks", app)
        app.buttons["applySongs"].tap()
        app.buttons["playlistMenu"].tap()
        app.buttons["Изменить порядок"].tap()
        XCTAssertTrue(app.buttons["Готово"].waitForExistence(timeout: 3))
        capture("Reorder", app)
        let first = app.buttons["Reorder Прилив"]
        let second = app.buttons["Reorder Полдень"]
        XCTAssertLessThan(first.frame.midY, second.frame.midY)
        let origin = first.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        let destination = second.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 1.4))
        origin.press(forDuration: 0.6, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.65)
        XCTAssertLessThan(second.frame.midY, first.frame.midY)
        capture("MovedSong", app)
        app.buttons["Готово"].tap()
        app.buttons["miniQueue"].tap()
        capture("ModernQueue", app)
        app.buttons["queueAdd"].tap()
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("Перевал")
        app.buttons["queueCandidate"].firstMatch.tap()
        app.buttons["Закрыть"].tap()
        app.tabBars.buttons["Альбомы"].tap()
        XCTAssertTrue(app.buttons["albumTile"].firstMatch.waitForExistence(timeout: 4))
        app.tabBars.buttons["Медиатека"].tap()
        app.buttons["importMenu"].tap()
        app.buttons["Автоимпорт"].tap()
        XCTAssertTrue(app.buttons["Выбрать папку"].waitForExistence(timeout: 3))
        capture("AutoImport", app)
    }

    func testModernCatalog() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-LongLabels"]
        app.launch()
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        app.buttons["activeCover"].tap()
        app.buttons["libraryMenu"].tap()
        app.buttons["Настройки"].tap()
        app.buttons["Интерфейс"].tap()
        app.buttons["Modern"].tap()
        XCTAssertTrue(app.buttons["playerAlbum"].waitForExistence(timeout: 5))
        app.buttons["playerAlbum"].tap()
        XCTAssertTrue(app.staticTexts["albumHeading"].waitForExistence(timeout: 5))
        app.buttons["catalogSong-0"].tap()
        XCTAssertTrue(app.staticTexts["albumHeading"].waitForExistence(timeout: 3))
        capture("AlbumPage", app)
        XCTAssertTrue(app.buttons["miniPlayer"].exists)
        XCTAssertTrue(app.buttons["albumArtist"].isHittable)
        app.buttons["albumArtist"].tap()
        XCTAssertTrue(app.staticTexts["artistHeading"].waitForExistence(timeout: 5))
        capture("ArtistPage", app)
        app.buttons["playCollection"].tap()
        XCTAssertTrue(app.buttons["playerArtist"].waitForExistence(timeout: 5))
        app.buttons["playerArtist"].tap()
        XCTAssertTrue(app.staticTexts["artistHeading"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Поиск"].tap()
        XCTAssertTrue(app.buttons["importMenu"].waitForExistence(timeout: 4))
        app.buttons["importMenu"].tap()
        app.buttons["По ссылке"].tap()
        XCTAssertTrue(app.buttons["Загрузить"].waitForExistence(timeout: 4))
        capture("DownloadPanel", app)
        app.buttons["Готово"].tap()
        XCTAssertTrue(app.tabBars.buttons["Альбомы"].waitForExistence(timeout: 4))
        app.tabBars.buttons["Альбомы"].tap()
        XCTAssertTrue(app.buttons["albumTile"].firstMatch.waitForExistence(timeout: 4))
        capture("GridAlbums", app)
        app.tabBars.buttons["Поиск"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Мята")
        app.buttons["searchAlbum"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["albumHeading"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Мята"].waitForExistence(timeout: 4))
        app.buttons["Мята"].tap()
        XCTAssertTrue(app.staticTexts["artistHeading"].waitForExistence(timeout: 5))
        app.buttons["catalogSong-0"].tap()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["trackTitle"].label, "Полдень")
    }

    func testSearchDismissesKeyboardForPlayer() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf"]
        app.launch()
        XCTAssertTrue(app.buttons["song-0"].waitForExistence(timeout: 10))
        app.buttons["song-0"].tap()
        let mini = app.buttons["miniPlayer"]
        XCTAssertTrue(mini.waitForExistence(timeout: 4))
        mini.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5)).tap()
        let minimize = app.buttons["minimize"]
        let cover = app.descendants(matching: .any)["modernCover"]
        XCTAssertTrue(minimize.wait(for: \.isHittable, toEqual: true, timeout: 4))
        let expandedFrame = cover.frame
        minimize.tap()
        XCTAssertTrue(mini.wait(for: \.isHittable, toEqual: true, timeout: 4))
        app.tabBars.buttons["Поиск"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText("Мята")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["song-0"].waitForExistence(timeout: 4))
        app.buttons["song-0"].tap()
        XCTAssertTrue(minimize.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertTrue(cover.wait(for: \.frame, toEqual: expandedFrame, timeout: 4))
        capture("SearchPlayerExpanded", app)
        minimize.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "Мята")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        mini.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5)).tap()
        XCTAssertTrue(minimize.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertTrue(cover.wait(for: \.frame, toEqual: expandedFrame, timeout: 4))
    }

    func testModernSwitch() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Lyrics"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        app.buttons["activeCover"].tap()
        app.buttons["toggle"].tap()
        app.buttons["libraryMenu"].tap()
        app.buttons["Настройки"].tap()
        app.buttons["Интерфейс"].tap()
        capture("StyleSettings", app)
        app.buttons["Modern"].tap()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.descendants(matching: .any)["wheel"].exists)
        capture("ModernPlayer", app)
        app.buttons["modernActions"].tap()
        let colors = app.switches["albumColors"]
        XCTAssertTrue(colors.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Назад"].exists)
        capture("SongSheet", app)
        colors.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(colors.value as? String, "1")
        XCTAssertFalse(app.buttons["Закрыть"].exists)
        let grip = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.405))
        grip.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.96)))
        XCTAssertTrue(colors.waitForNonExistence(timeout: 4))
        capture("AlbumTone", app)
        app.buttons["lyrics"].tap()
        XCTAssertTrue(app.buttons["Первая строка"].waitForExistence(timeout: 4))
        app.buttons["Закрыть"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        try await Task.sleep(for: .milliseconds(850))
        capture("WideModern", app)
        let cover = app.descendants(matching: .any)["modernCover"]
        XCTAssertGreaterThan(cover.frame.width, 120)
        cover.swipeLeft()
        XCTAssertTrue(app.staticTexts["trackTitle"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["trackTitle"].label, "Перевал")
        XCUIDevice.shared.orientation = .portrait
        try await Task.sleep(for: .milliseconds(850))
        app.buttons["minimize"].tap()
        XCTAssertTrue(app.buttons["miniPlayer"].waitForExistence(timeout: 4))
        capture("ModernLibrary", app)
        app.buttons["miniPlayer"].tap()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 4))
        app.descendants(matching: .any)["modernCover"].swipeDown()
        XCTAssertTrue(app.buttons["miniPlayer"].waitForExistence(timeout: 4))
        app.tabBars.buttons["Поиск"].tap()
        capture("ModernSearch", app)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText("Мята")
        capture("Search", app)
        XCTAssertTrue(app.buttons["Мята"].exists)
        XCTAssertTrue(app.buttons["song-0"].exists)
        XCTAssertFalse(app.buttons["song-1"].exists)
        app.buttons["song-0"].tap()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 4))
        app.terminate()
        app.launchArguments += ["-Resume"]
        app.launch()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 8))
        app.buttons["minimize"].tap()
        app.buttons["modernSettings"].tap()
        XCTAssertTrue(app.switches["albumColors"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Назад"].exists)
        capture("ModernSettings", app)
        app.buttons["Интерфейс"].tap()
        app.buttons["Classic"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["wheel"].waitForExistence(timeout: 4))
    }

    func testEmptyAndFiles() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Empty"]
        app.launch()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 6))
        capture("Empty", app)
        app.buttons["import"].tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 7))
        capture("Picker", app)
    }

    func testScrollTransportAndSeek() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest"]
        app.launch()
        let wheel = app.descendants(matching: .any)["wheel"]
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            wheel.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        XCTAssertEqual(wheel.value as? String, "Прилив")
        capture("Library", app)
        app.buttons["activeCover"].swipeLeft()
        XCTAssertEqual(wheel.value as? String, "Перевал")
        capture("Selection", app)
        point(0.5, 0.5).tap()
        let title = app.staticTexts["trackTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        XCTAssertEqual(title.label, "Перевал")
        point(0.14, 0.5).tap()
        XCTAssertEqual(title.label, "Прилив")
        point(0.5, 0.86).tap()
        XCTAssertEqual(app.buttons["toggle"].label, "Пауза")
        point(0.5, 0.5).tap()
        XCTAssertEqual(app.buttons["toggle"].label, "Воспроизвести")
        let slider = app.sliders["seek"]
        slider.adjust(toNormalizedSliderPosition: 0.48)
        XCTAssertGreaterThan(slider.normalizedSliderPosition, 0.25)
        capture("Track", app)
        point(0.86, 0.5).tap()
        XCTAssertEqual(title.label, "Перевал")
        app.buttons["toggle"].tap()
        XCTAssertEqual(app.buttons["toggle"].label, "Воспроизвести")
        point(0.5, 0.135).tap()
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 3))
        point(0.82, 0.32).press(forDuration: 0.1, thenDragTo: point(0.82, 0.68))
        XCTAssertNotEqual(wheel.value as? String, "Перевал")
        app.buttons["layout"].tap()
        capture("List", app)
        app.buttons.containing(.staticText, identifier: "Полдень").firstMatch.tap()
        XCTAssertEqual(title.label, "Полдень")
        try await Task.sleep(for: .milliseconds(600))
        capture("Detail", app)
        let before = slider.normalizedSliderPosition
        XCUIDevice.shared.press(.home)
        try await Task.sleep(for: .seconds(3))
        app.activate()
        XCTAssertTrue(app.buttons["layout"].wait(for: \.isHittable, toEqual: true, timeout: 4))
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertGreaterThan(slider.normalizedSliderPosition, before + 0.025)
        app.buttons["layout"].tap()
        app.buttons["nowPlaying"].tap()
        XCTAssertEqual(title.label, "Полдень")
        app.buttons["layout"].tap()
        app.buttons["libraryMenu"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 3))
        app.buttons["Done"].tap()
    }

    func testAlbumsAndArtists() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest"]
        app.launch()
        let wheel = app.descendants(matching: .any)["wheel"]
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            wheel.coordinate(withNormalizedOffset: .init(dx: x, dy: y))
        }
        let cover = app.buttons["activeCover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 10))
        point(0.5, 0.14).tap()
        app.buttons["Музыка"].tap()
        app.buttons["Альбомы"].tap()
        XCTAssertEqual(wheel.value as? String, "Атлас · Анна Вальц")
        cover.swipeLeft()
        XCTAssertEqual(wheel.value as? String, "Волны · Северный берег")
        point(0.82, 0.32).press(forDuration: 0.1, thenDragTo: point(0.82, 0.68))
        XCTAssertNotEqual(wheel.value as? String, "Волны · Северный берег")
        if wheel.value as? String == "Снег · Двор" { cover.swipeRight() }
        if wheel.value as? String == "Сады · Мята" { cover.swipeRight() }
        let album = try XCTUnwrap(wheel.value as? String)
        capture("Albums", app)
        point(0.5, 0.5).tap()
        XCTAssertTrue(app.buttons["layout"].waitForExistence(timeout: 3))
        capture("AlbumSongs", app)
        app.buttons["layout"].tap()
        XCTAssertEqual(wheel.value as? String, album)
        point(0.5, 0.14).tap()
        app.buttons["Исполнители"].tap()
        capture("Artists", app)
        app.buttons["Мята"].tap()
        XCTAssertEqual(wheel.value as? String, "Сады · Мята")
        cover.tap()
        XCTAssertEqual(wheel.value as? String, "Полдень")
        point(0.5, 0.5).tap()
        XCTAssertEqual(app.staticTexts["trackTitle"].label, "Полдень")
    }

    func testAdaptiveLabels() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-LongLabels"]
        app.launch()
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        app.buttons["activeCover"].tap()
        XCTAssertTrue(app.buttons["toggle"].waitForExistence(timeout: 4))
        capture("Wrapped", app)
        app.buttons["layout"].tap()
        app.buttons["libraryMenu"].tap()
        app.buttons["Настройки"].tap()
        app.buttons["Бегущая строка"].tap()
        XCTAssertTrue(app.buttons["Переносить названия"].exists)
        app.buttons["Закрыть"].tap()
        app.buttons["nowPlaying"].tap()
        capture("StartTitle", app)
        try await Task.sleep(for: .seconds(4.5))
        capture("EndTitle", app)
    }

    func testWordHighlight() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Words"]
        app.launch()
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        app.buttons["activeCover"].tap()
        app.buttons["lyrics"].tap()
        XCTAssertTrue(app.buttons["Первая строка для проверки"].waitForExistence(timeout: 5))
        capture("WordStart", app)
        try await Task.sleep(for: .seconds(2.6))
        capture("WordMiddle", app)
        app.buttons["expandLyrics"].tap()
        try await Task.sleep(for: .seconds(1))
        capture("WordFull", app)
        app.buttons["Строка без меток слов"].tap()
        try await Task.sleep(for: .milliseconds(500))
        capture("LineFallback", app)
        app.buttons["Закрыть"].tap()
        XCTAssertGreaterThan(app.sliders["seek"].normalizedSliderPosition, 0.14)
    }

    func testWheelHold() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Lyrics"]
        app.launch()
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        app.buttons["activeCover"].tap()
        app.buttons["toggle"].tap()
        let wheel = app.descendants(matching: .any)["wheel"]
        let left = wheel.coordinate(withNormalizedOffset: .init(dx: 0.14, dy: 0.5))
        let right = wheel.coordinate(withNormalizedOffset: .init(dx: 0.86, dy: 0.5))
        let slider = app.sliders["seek"]
        right.press(forDuration: 1.1)
        let forward = slider.normalizedSliderPosition
        XCTAssertGreaterThan(forward, 0.035)
        XCTAssertEqual(app.staticTexts["trackTitle"].label, "Прилив")
        left.press(forDuration: 0.75)
        XCTAssertLessThan(slider.normalizedSliderPosition, forward)
        app.buttons["lyrics"].tap()
        app.buttons["Третья строка"].tap()
        right.press(forDuration: 1.2)
        app.buttons["Закрыть"].tap()
        let afterLyrics = slider.normalizedSliderPosition
        XCTAssertGreaterThan(afterLyrics, 0.42)
        app.buttons["lyrics"].tap()
        left.press(forDuration: 0.95)
        app.buttons["Закрыть"].tap()
        XCTAssertLessThan(slider.normalizedSliderPosition, afterLyrics)
        XCTAssertEqual(app.buttons["toggle"].label, "Воспроизвести")
        app.buttons["lyrics"].tap()
        right.tap()
        XCTAssertTrue(app.staticTexts["Перевал"].waitForExistence(timeout: 4))
        left.tap()
        XCTAssertTrue(app.staticTexts["Прилив"].waitForExistence(timeout: 4))
    }

    override func setUp() async throws {
        try await super.setUp()
        await MainActor.run { XCUIDevice.shared.orientation = .portrait }
    }

    func testRotateWhileReading() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Lyrics"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        app.buttons["activeCover"].tap()
        app.buttons["toggle"].tap()
        app.buttons["lyrics"].tap()
        let first = app.buttons["Первая строка"]
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        app.buttons["Четвёртая строка"].swipeUp()
        XCTAssertTrue(app.buttons["followLyrics"].waitForExistence(timeout: 4))
        try await Task.sleep(for: .milliseconds(850))
        let wheel = app.descendants(matching: .any)["wheel"]
        let line = try XCTUnwrap(wheel.value as? String)
        XCTAssertNotEqual(line, "Первая строка")
        XCUIDevice.shared.orientation = .landscapeLeft
        try await Task.sleep(for: .milliseconds(850))
        XCTAssertTrue(app.buttons["followLyrics"].exists)
        XCTAssertTrue(app.buttons[line].isHittable)
        XCUIDevice.shared.orientation = .portrait
        try await Task.sleep(for: .milliseconds(850))
        XCTAssertEqual(wheel.value as? String, line)
        XCTAssertTrue(app.buttons[line].isHittable)
        app.buttons["followLyrics"].tap()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(first.isHittable)
    }

    func testModernLyricsRotation() async throws {
        try checkLyricsRotation(modern: true, veryLong: false)
    }

    func testModernLongLyricsRotation() throws {
        try checkLyricsRotation(modern: true, veryLong: true)
    }

    func testClassicLongLyricsRotation() throws {
        try checkLyricsRotation(modern: false, veryLong: true)
    }

    private func checkLyricsRotation(modern: Bool, veryLong: Bool) throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Lyrics", veryLong ? "-VeryLongLyrics" : "-LongLyrics"]
        if modern { app.launchArguments.append("-Shelf") }
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        if modern {
            XCTAssertTrue(app.buttons["song-0"].waitForExistence(timeout: 10))
            app.buttons["song-0"].tap()
            let mini = app.buttons["miniPlayer"]
            XCTAssertTrue(mini.waitForExistence(timeout: 4))
            let toggle = app.buttons["miniToggle"]
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 4))
            if toggle.label == "Пауза" { toggle.tap() }
            XCTAssertEqual(toggle.label, "Воспроизвести")
            mini.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5)).tap()
        } else {
            XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
            app.buttons["activeCover"].tap()
            let toggle = app.buttons["toggle"]
            if toggle.label == "Пауза" { toggle.tap() }
            XCTAssertEqual(toggle.label, "Воспроизвести")
        }
        let lyrics = app.buttons["lyrics"]
        XCTAssertTrue(lyrics.wait(for: \.isHittable, toEqual: true, timeout: 4))
        lyrics.tap()
        let first = app.buttons["Первая строка"]
        XCTAssertTrue(first.waitForExistence(timeout: 4))

        let transcript = app.scrollViews["lyricsTranscript"]
        for expanded in [false, true] {
            if expanded { app.buttons["expandLyrics"].tap() }
            XCTAssertTrue(transcript.wait(for: \.isHittable, toEqual: true, timeout: 4))
            for _ in 0..<(veryLong ? 8 : 1) { transcript.swipeUp() }
            let follow = app.buttons["followLyrics"]
            XCTAssertTrue(follow.waitForExistence(timeout: 4))
            let middle = transcript.frame.midY
            let readingLabel = try XCTUnwrap(transcript.buttons.allElementsBoundByIndex.filter(\.isHittable).min {
                abs($0.frame.midY - middle) < abs($1.frame.midY - middle)
            }).label
            let reading = transcript.buttons[readingLabel]

            for orientation: UIDeviceOrientation in [.landscapeLeft, .portrait, .landscapeRight, .portrait] {
                XCUIDevice.shared.orientation = orientation
                XCTAssertTrue(reading.wait(for: \.isHittable, toEqual: true, timeout: 4))
                XCTAssertTrue(follow.exists)
                let landscape = orientation == .landscapeLeft || orientation == .landscapeRight
                if landscape && !expanded {
                    XCTAssertTrue(app.buttons["landscapeNext"].isHittable)
                } else {
                    XCTAssertTrue(app.buttons["landscapeNext"].waitForNonExistence(timeout: 3))
                    XCTAssertFalse(app.buttons["landscapeToggle"].exists)
                }
                assertLyricsRowsDoNotOverlap(transcript)
                capture("LyricsRotation-\(expanded)-\(orientation.rawValue)", app)
            }
            // Changing the presentation must preserve manual reading as well.
            for _ in 0..<2 {
                app.buttons["expandLyrics"].tap()
                XCTAssertTrue(reading.wait(for: \.isHittable, toEqual: true, timeout: 4))
                XCTAssertTrue(follow.exists)
            }
            follow.tap()
            XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 4))
        }
    }

    private func assertLyricsRowsDoNotOverlap(_ transcript: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let frames = transcript.buttons.allElementsBoundByIndex.filter(\.isHittable)
            .map(\.frame).sorted { $0.minY < $1.minY }
        for (previous, next) in zip(frames, frames.dropFirst()) {
            XCTAssertLessThanOrEqual(previous.maxY, next.minY + 1, "Lyrics rows overlap", file: file, line: line)
        }
    }

    func testLandscapeLyrics() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Lyrics", "-SwitchLyrics"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        let wheel = app.descendants(matching: .any)["wheel"]
        try await Task.sleep(for: .milliseconds(850))
        XCTAssertGreaterThan(wheel.frame.minX, app.buttons["activeCover"].frame.maxX)
        capture("WideLibrary", app)
        app.buttons["activeCover"].tap()
        XCTAssertTrue(app.buttons["lyrics"].waitForExistence(timeout: 4))
        capture("WidePlayer", app)
        app.buttons["lyrics"].tap()
        XCTAssertTrue(app.buttons["Первая строка"].waitForExistence(timeout: 4))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        capture("WideLyrics", app)
        let next = app.buttons["landscapeNext"]
        XCTAssertTrue(next.isHittable)
        next.tap()
        XCTAssertTrue(app.buttons["Другой трек"].waitForExistence(timeout: 4))
        let transcript = app.scrollViews["lyricsTranscript"]
        let splitWidth = transcript.frame.width
        let expand = app.buttons["expandLyrics"]
        expand.tap()
        XCTAssertEqual(expand.label, "Свернуть")
        XCTAssertTrue(next.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.buttons["landscapePrevious"].exists)
        XCTAssertFalse(app.buttons["landscapeToggle"].exists)
        XCTAssertGreaterThan(transcript.frame.width, splitWidth)
        XCTAssertTrue(app.buttons["Другой трек"].isHittable)
        XCUIDevice.shared.orientation = .landscapeRight
        try await Task.sleep(for: .milliseconds(850))
        capture("WideFull", app)
        XCTAssertFalse(next.exists)
        expand.tap()
        XCTAssertEqual(expand.label, "На весь экран")
        XCTAssertTrue(next.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertTrue(app.buttons["landscapePrevious"].isHittable)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["Другой трек"].waitForExistence(timeout: 4))
    }

    func testLyricsTrackChange() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Lyrics", "-SwitchLyrics"]
        app.launch()
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        app.buttons["activeCover"].tap()
        app.buttons["lyrics"].tap()
        let picker = app.buttons["Выбрать LRC или TTML"]
        XCTAssertTrue(app.buttons["Первая строка"].waitForExistence(timeout: 4))
        let wheel = app.descendants(matching: .any)["wheel"]
        let next = wheel.coordinate(withNormalizedOffset: .init(dx: 0.86, dy: 0.5))
        next.tap()
        XCTAssertTrue(app.buttons["Другой трек"].waitForExistence(timeout: 4))
        XCTAssertFalse(picker.exists)
        next.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 4))
        XCTAssertTrue(picker.isHittable)
    }

    func testResumeAndLyrics() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Lyrics"]
        app.launch()
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        app.buttons["activeCover"].tap()
        app.buttons["queue"].tap()
        app.buttons["queueAdd"].tap()
        app.buttons["Полдень · Мята"].tap()
        app.buttons["Закрыть"].tap()
        app.buttons["toggle"].tap()
        app.buttons["lyrics"].tap()
        XCTAssertTrue(app.buttons["Третья строка"].waitForExistence(timeout: 4))
        app.buttons["Третья строка"].tap()
        try await Task.sleep(for: .milliseconds(500))
        capture("Lyrics", app)
        let wheel = app.descendants(matching: .any)["wheel"]
        wheel.coordinate(withNormalizedOffset: .init(dx: 0.82, dy: 0.32))
            .press(forDuration: 0.1, thenDragTo: wheel.coordinate(withNormalizedOffset: .init(dx: 0.82, dy: 0.68)))
        XCTAssertTrue(app.buttons["followLyrics"].waitForExistence(timeout: 3))
        XCTAssertNotEqual(wheel.value as? String, "Третья строка")
        capture("Browsing", app)
        app.buttons["followLyrics"].tap()
        app.buttons["expandLyrics"].tap()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(wheel.exists)
        capture("FullLyrics", app)
        app.buttons["expandLyrics"].tap()
        XCTAssertTrue(wheel.waitForExistence(timeout: 3))
        app.buttons["Закрыть"].tap()
        XCTAssertEqual(app.staticTexts["elapsed"].label, "0:30")
        app.terminate()
        app.launchArguments = ["-WheelUITest", "-Resume"]
        app.launch()
        XCTAssertTrue(app.buttons["toggle"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["toggle"].label, "Воспроизвести")
        XCTAssertEqual(app.staticTexts["trackTitle"].label, "Прилив")
        XCTAssertEqual(app.staticTexts["elapsed"].label, "0:30")
        capture("Restored", app)
        app.buttons["queue"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["wheel"].value as? String, "Полдень")
    }

    func testLyricsTimingTrackChange() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Shelf", "-Lyrics", "-SwitchLyrics", "-ShortFirstTrack"]
        app.launch()
        XCTAssertTrue(app.buttons["song-0"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["song-1"].exists)
        app.buttons["song-0"].tap()
        let mini = app.buttons["miniPlayer"]
        XCTAssertTrue(mini.waitForExistence(timeout: 4))
        mini.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5)).tap()
        let lyrics = app.buttons["lyrics"]
        XCTAssertTrue(lyrics.wait(for: \.isHittable, toEqual: true, timeout: 4))
        lyrics.tap()
        XCTAssertTrue(app.buttons["expandLyrics"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Первая строка"].waitForExistence(timeout: 4))
        app.buttons["lyricsOptions"].tap()
        app.buttons["Сдвиг текста"].tap()
        let stepper = app.steppers["lyricsOffset"]
        XCTAssertTrue(stepper.waitForExistence(timeout: 4))
        stepper.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["Другой трек"].waitForExistence(timeout: 20))
        XCTAssertFalse(stepper.exists)
        app.buttons["lyricsOptions"].tap()
        app.buttons["Сдвиг текста"].tap()
        XCTAssertTrue(stepper.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["resetLyricsOffset"].isEnabled)
        capture("StageOne-Timing-NewTrack", app)
    }

    func testModernConveniences() throws {
        try checkConveniences(modern: true)
    }

    func testClassicConveniences() throws {
        try checkConveniences(modern: false)
    }

    private func checkConveniences(modern: Bool) throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest", "-Lyrics"] + (modern ? ["-Shelf"] : [])
        app.launch()
        if modern {
            XCTAssertTrue(app.buttons["song-0"].waitForExistence(timeout: 10))
            app.buttons["song-0"].tap()
            let toggle = app.buttons["miniToggle"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 4))
            if toggle.label == "Пауза" { toggle.tap() }
            app.buttons["miniQueue"].tap()
        } else {
            XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
            app.buttons["activeCover"].tap()
            let toggle = app.buttons["toggle"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 4))
            if toggle.label == "Пауза" { toggle.tap() }
            app.buttons["queue"].tap()
        }
        let save = app.buttons["saveQueuePlaylist"]
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        save.tap()
        let input = app.textFields["libraryInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText("Saved queue\n")
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        capture("StageOne-Queue-\(modern)", app)
        app.buttons["Закрыть"].tap()
        if modern {
            app.tabBars.buttons["Плейлисты"].tap()
            let list = app.buttons.matching(identifier: "playlistLink")
                .matching(NSPredicate(format: "label CONTAINS %@", "Saved queue")).firstMatch
            for _ in 0..<4 where !list.exists { app.swipeUp() }
            XCTAssertTrue(list.waitForExistence(timeout: 4))
            list.tap()
            XCTAssertTrue(app.buttons["catalogSong-0"].waitForExistence(timeout: 4))
            app.buttons["playlistMenu"].tap()
            app.buttons["togglePin"].tap()
            app.tabBars.buttons["Медиатека"].tap()
            XCTAssertTrue(app.buttons["pinnedCollection"].firstMatch.waitForExistence(timeout: 4))
            capture("StageOne-Pins-Modern", app)
            app.buttons["miniPlayer"].coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.5)).tap()
        } else {
            let wheel = app.descendants(matching: .any)["wheel"]
            wheel.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.14)).tap()
            app.buttons["libraryMenu"].tap()
            app.buttons["Плейлисты"].tap()
            XCTAssertTrue(app.buttons["Saved queue"].waitForExistence(timeout: 4))
            app.buttons["Saved queue"].tap()
            app.buttons["libraryMenu"].tap()
            app.buttons["Закрепить"].tap()
            app.buttons["Закреплено"].tap()
            XCTAssertTrue(app.buttons["Saved queue"].waitForExistence(timeout: 4))
            capture("StageOne-Pins-Classic", app)
            app.buttons["Закрыть"].tap()
            app.buttons["nowPlaying"].tap()
        }
        let lyrics = app.buttons["lyrics"]
        XCTAssertTrue(lyrics.waitForExistence(timeout: 4))
        lyrics.tap()
        XCTAssertTrue(app.buttons["Первая строка"].waitForExistence(timeout: 4))
        app.buttons["lyricsOptions"].tap()
        app.buttons["Сдвиг текста"].tap()
        let stepper = app.steppers["lyricsOffset"]
        XCTAssertTrue(stepper.waitForExistence(timeout: 4))
        let reset = app.buttons["resetLyricsOffset"]
        XCTAssertFalse(reset.isEnabled)
        stepper.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(reset.isEnabled)
        let savedValue = stepper.value as? String
        XCTAssertNotNil(savedValue)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(stepper.waitForExistence(timeout: 4))
        XCTAssertEqual(stepper.value as? String, savedValue)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(stepper.waitForExistence(timeout: 4))
        XCTAssertEqual(stepper.value as? String, savedValue)
        capture("StageOne-Timing-\(modern)", app)
        app.buttons["Готово"].tap()
        app.terminate()
        app.launchArguments = ["-WheelUITest", "-Resume"]
        app.launch()
        XCTAssertTrue(lyrics.waitForExistence(timeout: 10))
        lyrics.tap()
        XCTAssertTrue(app.buttons["Первая строка"].waitForExistence(timeout: 4))
        app.buttons["lyricsOptions"].tap()
        app.buttons["Сдвиг текста"].tap()
        XCTAssertTrue(stepper.waitForExistence(timeout: 4))
        XCTAssertEqual(stepper.value as? String, savedValue)
        XCTAssertTrue(reset.isEnabled)
        reset.tap()
        XCTAssertFalse(reset.isEnabled)
        app.buttons["Готово"].tap()
        app.buttons["Закрыть"].tap()
        if modern {
            app.buttons["minimize"].tap()
            app.tabBars.buttons["Медиатека"].tap()
            XCTAssertTrue(app.buttons["pinnedCollection"].firstMatch.waitForExistence(timeout: 4))
        } else {
            let wheel = app.descendants(matching: .any)["wheel"]
            wheel.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.14)).tap()
            app.buttons["libraryMenu"].tap()
            app.buttons["Закреплено"].tap()
            XCTAssertTrue(app.buttons["Saved queue"].waitForExistence(timeout: 4))
        }
    }

    func testQueue() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest"]
        app.launch()
        let wheel = app.descendants(matching: .any)["wheel"]
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            wheel.coordinate(withNormalizedOffset: .init(dx: x, dy: y))
        }
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        point(0.5, 0.5).tap()
        XCTAssertTrue(app.buttons["queue"].waitForExistence(timeout: 5))
        capture("QueuePlayer", app)
        app.buttons["queue"].tap()
        XCTAssertEqual(wheel.value as? String, "Перевал")
        app.buttons["queueAdd"].tap()
        app.buttons["Полдень · Мята"].tap()
        XCTAssertEqual(wheel.value as? String, "Полдень")
        capture("Queue", app)
        let first = app.cells.element(boundBy: 0)
        let second = app.cells.element(boundBy: 1)
        let grip = CGVector(dx: 0.972, dy: 0.5)
        second.coordinate(withNormalizedOffset: grip).press(forDuration: 0.65,
            thenDragTo: first.coordinate(withNormalizedOffset: .init(dx: 0.972, dy: 0.25)),
            withVelocity: .slow, thenHoldForDuration: 0.4)
        capture("Dragged", app)
        XCTAssertLessThan(app.buttons["Перевал · Анна Вальц"].frame.minY, app.buttons["Полдень · Мята"].frame.minY)
        first.coordinate(withNormalizedOffset: grip).press(forDuration: 0.65,
            thenDragTo: second.coordinate(withNormalizedOffset: .init(dx: 0.972, dy: 0.75)),
            withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertLessThan(app.buttons["Полдень · Мята"].frame.minY, app.buttons["Перевал · Анна Вальц"].frame.minY)
        point(0.5, 0.14).tap()
        app.buttons["queue"].tap()
        XCTAssertEqual(wheel.value as? String, "Полдень")
        point(0.5, 0.5).press(forDuration: 0.8)
        XCTAssertTrue(app.staticTexts["Перемещение"].waitForExistence(timeout: 2))
        point(0.82, 0.32).press(forDuration: 0.1, thenDragTo: point(0.82, 0.68))
        XCTAssertEqual(wheel.value as? String, "Полдень")
        capture("QueueMoving", app)
        point(0.5, 0.5).tap()
        point(0.5, 0.14).tap()
        point(0.86, 0.5).tap()
        XCTAssertEqual(app.staticTexts["trackTitle"].label, "Перевал")
        app.buttons["queue"].tap()
        app.buttons["Поздний поезд · Депо"].tap()
        XCTAssertEqual(app.staticTexts["queueCurrent"].label, "Поздний поезд")
    }

    func testLibraryControls() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator fixtures only")
        #endif
        let app = XCUIApplication()
        app.launchArguments = ["-WheelUITest"]
        app.launch()
        continueAfterFailure = false
        let wheel = app.descendants(matching: .any)["wheel"]
        let center = wheel.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        let top = wheel.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.14))
        XCTAssertTrue(app.buttons["activeCover"].waitForExistence(timeout: 10))
        center.press(forDuration: 0.76)
        XCTAssertTrue(app.buttons["В избранное"].waitForExistence(timeout: 3))
        capture("Actions", app)
        center.tap()
        top.tap()
        try await Task.sleep(for: .milliseconds(350))
        capture("Menu", app)
        app.buttons["Избранное"].tap()
        XCTAssertEqual(wheel.value as? String, "Прилив")
        center.tap()
        app.buttons["shuffle"].tap()
        XCTAssertEqual(app.buttons["shuffle"].value as? String, "Вкл.")
        app.buttons["repeat"].tap()
        XCTAssertEqual(app.buttons["repeat"].value as? String, "Все")
        capture("Favorite", app)
        app.buttons["libraryMenu"].tap()
        app.buttons["В плейлист"].tap()
        app.buttons["Новый плейлист"].tap()
        center.tap()
        capture("Editor", app)
        wheel.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.86)).tap()
        top.tap()
        app.buttons["libraryMenu"].tap()
        app.buttons["Плейлисты"].tap()
        XCTAssertTrue(app.buttons["а"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Закрыть"].exists)
        capture("Playlists", app)
        app.buttons["а"].tap()
        XCTAssertEqual(wheel.value as? String, "Прилив")
        top.tap()
        app.buttons["Поиск"].tap()
        let input = app.textFields["libraryInput"]
        input.tap()
        input.typeText("Мята\n")
        XCTAssertTrue(app.buttons["libraryMenu"].waitForExistence(timeout: 5))
        XCTAssertEqual(wheel.value as? String, "Полдень")
        capture("Search", app)
        center.press(forDuration: 0.75)
        app.buttons["Удалить песню"].tap()
        capture("Confirm", app)
        app.buttons["Удалить из медиатеки"].tap()
        XCTAssertTrue(app.staticTexts["Ничего не найдено"].waitForExistence(timeout: 4))
    }
}
