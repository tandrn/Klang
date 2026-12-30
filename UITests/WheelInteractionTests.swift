import XCTest

@MainActor
final class WheelInteractionTests: XCTestCase {
    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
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

    func testLongLabelsAndBezel() async throws {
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
        capture("StartTitle", app)
        try await Task.sleep(for: .seconds(4.5))
        capture("EndTitle", app)
        app.buttons["layout"].tap()
        app.buttons["libraryMenu"].tap()
        app.scrollViews.firstMatch.swipeUp()
        app.buttons["Показать рамку"].tap()
        XCTAssertTrue(app.buttons["Скрыть рамку"].exists)
        capture("Bezel", app)
        app.buttons["Скрыть рамку"].tap()
        XCTAssertTrue(app.buttons["Показать рамку"].exists)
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

    func testLibraryControls() throws {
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
