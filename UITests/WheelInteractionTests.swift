import XCTest

@MainActor
final class WheelInteractionTests: XCTestCase {
    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: name.hasPrefix("Wide") ? XCUIScreen.main.screenshot() : app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
        app.buttons["Вид и импорт"].tap()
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
        app.buttons["Следующий"].tap()
        XCTAssertTrue(app.buttons["Другой трек"].waitForExistence(timeout: 4))
        app.buttons["expandLyrics"].tap()
        XCTAssertTrue(app.buttons["Следующий"].waitForNonExistence(timeout: 3))
        XCUIDevice.shared.orientation = .landscapeRight
        try await Task.sleep(for: .milliseconds(850))
        capture("WideFull", app)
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
        second.coordinate(withNormalizedOffset: grip).press(forDuration: 0.45,
            thenDragTo: first.coordinate(withNormalizedOffset: .init(dx: 0.972, dy: 0.25)))
        capture("Dragged", app)
        XCTAssertLessThan(app.buttons["Перевал · Анна Вальц"].frame.minY, app.buttons["Полдень · Мята"].frame.minY)
        first.coordinate(withNormalizedOffset: grip).press(forDuration: 0.45,
            thenDragTo: second.coordinate(withNormalizedOffset: .init(dx: 0.972, dy: 0.75)))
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
