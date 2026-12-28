import XCTest

/// Filters, albums and work on many photos, on the demo library, with screenshots.
final class LibraryActionsTests: XCTestCase {
    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-cull.hint", "NO", "-grid.size", "200", "-grid.style", "justified"] + arguments
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["photo-cell"].firstMatch.waitForExistence(timeout: 60))
        return app
    }

    @MainActor
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The bar with the active filters must not lie over the first photos or their date.
    @MainActor
    func testTheGridStartsBelowTheFilterBar() {
        let app = launch()
        app.buttons["filter"].firstMatch.tap()
        XCTAssertTrue(app.buttons["filter-flag-none"].waitForExistence(timeout: 10))
        app.buttons["filter-flag-none"].tap()
        app.buttons["filter-done"].tap()
        let clear = app.buttons["clear-filters"]
        XCTAssertTrue(clear.waitForExistence(timeout: 10))
        let cell = app.collectionViews["photo-grid"].cells.firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10))
        keep("filter-bar")
        XCTAssertGreaterThanOrEqual(cell.frame.minY, clear.frame.maxY)
        let date = app.collectionViews["photo-grid"].staticTexts.firstMatch
        XCTAssertGreaterThanOrEqual(date.frame.minY, clear.frame.maxY, "nor over the date")

        app.buttons["filter-off"].tap()
        XCTAssertTrue(app.buttons["filter-on"].waitForExistence(timeout: 10))
        app.buttons["filter-on"].tap()
        XCTAssertTrue(clear.waitForExistence(timeout: 10))
    }

    @MainActor
    func testFilterByCameraAndDate() {
        let app = launch()
        let cells = app.collectionViews["photo-grid"].cells
        let all = cells.count
        app.buttons["filter"].firstMatch.tap()
        let form = app.collectionViews["filter-form"].firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 10))
        let camera = app.buttons["facet-camera"]
        for _ in 0..<6 where !camera.isHittable { form.swipeUp(velocity: .slow) }
        keep("filter-lists")
        camera.tap()
        let value = app.buttons.matching(identifier: "facet-value").element(boundBy: 1)
        XCTAssertTrue(value.waitForExistence(timeout: 10))
        keep("cameras")
        value.tap()
        let year = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'timeline-2'")).firstMatch
        for _ in 0..<6 where !year.isHittable { form.swipeUp(velocity: .slow) }
        year.tap()
        XCTAssertTrue(app.buttons["timeline-all"].waitForExistence(timeout: 10))
        keep("timeline")
        app.buttons["filter-done"].tap()
        XCTAssertTrue(app.buttons["remove-filter-camera"].waitForExistence(timeout: 10))
        XCTAssertLessThan(cells.count, all)
    }

    @MainActor
    func testContextMenuOffersThePhotoCommands() {
        let app = launch()
        app.collectionViews["photo-grid"].cells.element(boundBy: 1).press(forDuration: 1.2)
        for title in ["Edit", "Rating", "Flag", "Color Label", "Settings", "Rotate and Flip", "File", "Delete"] {
            XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(timeout: 10), title)
        }
        keep("context-menu")
        app.buttons["Rating"].firstMatch.tap()
        let stars = app.buttons["★★★★★"].firstMatch
        XCTAssertTrue(stars.waitForExistence(timeout: 10))
        stars.tap()
        let rated = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'photo-cell' AND value CONTAINS '5 stars'"))
        XCTAssertTrue(rated.firstMatch.waitForExistence(timeout: 10))
    }

    /// Choosing by a mark, adjusting all of them, and the choice outliving a new sort.
    @MainActor
    func testAdjustChosenPhotosTogether() {
        let app = launch()
        app.buttons["select"].firstMatch.tap()
        let cells = app.collectionViews["photo-grid"].cells
        cells.element(boundBy: 0).tap()
        cells.element(boundBy: 1).tap()
        cells.element(boundBy: 2).tap()
        XCTAssertTrue(app.staticTexts["3 Selected"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["quick-adjust"].firstMatch.tap()
        let brighter = app.buttons["quick-light.exposure-up-large"]
        XCTAssertTrue(brighter.waitForExistence(timeout: 10))
        brighter.tap()
        keep("quick-adjust")
        app.descendants(matching: .any)["PopoverDismissRegion"].firstMatch.tap()

        app.buttons["sort-menu"].firstMatch.tap()
        app.buttons["File Name"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["3 Selected"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.collectionViews["photo-grid"].cells.matching(NSPredicate(format: "selected == YES")).count, 3)
        keep("selection-after-sort")
    }

    @MainActor
    func testDeletedAlbumComesBackWithUndo() {
        let app = launch()
        if !app.buttons["add-album"].firstMatch.exists { app.buttons["Show Sidebar"].firstMatch.tap() }
        let album = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'album-'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 10))
        let name = album.identifier
        album.press(forDuration: 1.2)
        keep("album-menu")
        let delete = app.buttons.matching(NSPredicate(format: "label IN {'Delete Album', 'Delete Folder'}")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        XCTAssertTrue(app.descendants(matching: .any)[name].firstMatch.waitForNonExistence(timeout: 10))
        app.buttons["more"].firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Undo'")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)[name].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testSmartAlbum() {
        let app = launch()
        if !app.buttons["add-album"].firstMatch.exists { app.buttons["Show Sidebar"].firstMatch.tap() }
        app.buttons["add-album"].firstMatch.tap()
        app.buttons["New Smart Album…"].firstMatch.tap()
        let name = app.textFields["smart-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Good Ones")
        keep("smart-album")
        app.buttons["smart-save"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["album-Good Ones"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testLabelNames() {
        let app = launch()
        app.buttons["more"].firstMatch.tap()
        app.buttons["Color Label Names…"].firstMatch.tap()
        let blue = app.textFields["label-name-blue"]
        XCTAssertTrue(blue.waitForExistence(timeout: 10))
        blue.tap()
        blue.typeText("Print")
        keep("label-names")
        app.buttons["label-names-done"].tap()
        app.collectionViews["photo-grid"].cells.element(boundBy: 0).press(forDuration: 1.2)
        app.buttons["Color Label"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Print"].firstMatch.waitForExistence(timeout: 10))
    }

    /// Into the editor and back to the same place, in portrait too.
    @MainActor
    func testOpenAPhotoAndComeBack() {
        let app = launch()
        let cell = app.collectionViews["photo-grid"].cells.element(boundBy: 4)
        let place = cell.frame
        cell.tap()
        XCTAssertTrue(app.collectionViews["filmstrip"].waitForExistence(timeout: 30))
        // (dragging down on the photo belongs to the editor: it must not close it)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.3))
        middle.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.8)))
        XCTAssertTrue(app.collectionViews["filmstrip"].exists)
        keep("editor-from-grid")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.collectionViews["photo-grid"].waitForExistence(timeout: 10))
        XCTAssertEqual(cell.frame.midY, place.midY, accuracy: 60)
    }

    @MainActor
    func testPortrait() {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .landscapeLeft }
        let app = launch()
        app.buttons["select"].firstMatch.tap()
        let cells = app.collectionViews["photo-grid"].cells
        cells.element(boundBy: 0).tap()
        cells.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["quick-adjust"].firstMatch.waitForExistence(timeout: 10))
        keep("portrait-selecting")
        app.buttons["compare"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["cull-photo"].firstMatch.waitForExistence(timeout: 30))
        keep("portrait-compare")
    }
}
