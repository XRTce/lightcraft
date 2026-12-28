import XCTest

/// The info panel on the demo library: a title and keywords are written and stay.
final class InfoTests: XCTestCase {
    @MainActor
    func testWriteATitleAndAKeyword() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        let cell = app.descendants(matching: .any).matching(identifier: "photo-cell").firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        cell.tap()
        XCTAssertTrue(app.buttons["tool-info"].waitForExistence(timeout: 60))
        app.buttons["tool-info"].tap()

        let title = app.descendants(matching: .any)["info-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        title.tap()
        title.typeText("Morning\n")
        let keyword = app.textFields["keyword-field"]
        XCTAssertTrue(keyword.waitForExistence(timeout: 10))
        keyword.tap()
        keyword.typeText("Lakeside\n")
        XCTAssertTrue(app.staticTexts["Lakeside"].firstMatch.waitForExistence(timeout: 20) || app.buttons["Lakeside"].firstMatch.exists)

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "info"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
