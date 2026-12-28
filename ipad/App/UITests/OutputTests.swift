import XCTest

/// Export, print, slideshow and the import menu on the demo library.
final class OutputTests: XCTestCase {
    @MainActor
    func testExportPrintAndSlideshow() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        let any = app.descendants(matching: .any)
        let cell = any.matching(identifier: "photo-cell").firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        cell.tap()
        XCTAssertTrue(any["loupe"].waitForExistence(timeout: 60))

        func choose(_ item: String) {
            any.matching(identifier: "export-menu").firstMatch.tap()
            XCTAssertTrue(app.buttons[item].waitForExistence(timeout: 10))
            app.buttons[item].tap()
        }

        choose("export-open")
        XCTAssertTrue(any["export-preview"].waitForExistence(timeout: 60), "the exported photo is shown")
        XCTAssertTrue(any["export-size"].waitForExistence(timeout: 30))
        keep("export")
        app.segmentedControls.buttons["Share"].tap()
        app.buttons["export-start"].tap()
        XCTAssertTrue(any["ActivityListView"].waitForExistence(timeout: 60), "the finished file reaches the share sheet")
        keep("export-shared")
        app.terminate()

        app.launch()
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        cell.tap()
        XCTAssertTrue(any["loupe"].waitForExistence(timeout: 60))
        choose("print-open")
        XCTAssertTrue(any["print-preview"].waitForExistence(timeout: 60))
        keep("print")
        app.segmentedControls.buttons["Contact Sheet"].tap()
        XCTAssertTrue(app.steppers.firstMatch.waitForExistence(timeout: 30))
        keep("print-contact-sheet")
        app.buttons["print-start"].tap()
        XCTAssertTrue(app.navigationBars["Options"].waitForExistence(timeout: 60) || app.staticTexts["Printer"].waitForExistence(timeout: 30), "the system's print panel")
        keep("print-system")
        app.navigationBars["Options"].buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["print-start"].waitForExistence(timeout: 30))
        app.buttons["Cancel"].tap()

        choose("slideshow-open")
        XCTAssertTrue(any["slide"].waitForExistence(timeout: 60))
        keep("slideshow")
        app.buttons["slideshow-settings"].tap()
        XCTAssertTrue(app.navigationBars["Slideshow"].waitForExistence(timeout: 30))
        keep("slideshow-settings")
        for (page, title) in [
            ("slideshow-templates", "Templates"), ("slideshow-layout", "Layout and Background"), ("slideshow-overlays", "Text and Ratings"),
            ("slideshow-titles", "Intro and Ending"),
        ] {
            reveal(app, any[page].firstMatch)
            any[page].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 30))
            keep(page)
            if page == "slideshow-overlays" {
                reveal(app, any["slide-add-text"].firstMatch)
                any["slide-add-text"].firstMatch.tap()
                reveal(app, app.buttons["Remove This Text"].firstMatch)
                keep("slideshow-text")
            }
            if page == "slideshow-titles" {
                any["title-enabled"].switches.firstMatch.tap()
                XCTAssertTrue(any["slide"].waitForExistence(timeout: 30))
                keep("slideshow-intro")
            }
            app.navigationBars[title].buttons.firstMatch.tap()
        }
        app.navigationBars["Slideshow"].buttons["Done"].tap()
        XCTAssertTrue(any["slide"].waitForExistence(timeout: 30))
        keep("slideshow-styled")
        app.buttons["slideshow-close"].tap()
        XCTAssertTrue(any["loupe"].waitForExistence(timeout: 30))
    }

    @MainActor
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func reveal(_ app: XCUIApplication, _ element: XCUIElement) {
        for _ in 0..<12 where !(element.exists && element.isHittable) { app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
    }
}
