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
        app.buttons["Cancel"].tap()

        choose("slideshow-open")
        XCTAssertTrue(any["slide"].waitForExistence(timeout: 60))
        keep("slideshow")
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
}
