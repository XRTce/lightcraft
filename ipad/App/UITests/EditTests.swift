import XCTest

/// The Edit panel, presets and versions on a demo photo.
final class EditTests: XCTestCase {
    @MainActor
    func testEditAPhoto() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        let cell = element("photo-cell", in: app)
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        cell.tap()

        XCTAssertTrue(app.sliders["Exposure"].waitForExistence(timeout: 60))
        XCTAssertTrue(element("histogram", in: app).exists)
        let panel = element("adjust-panel", in: app)
        let curve = app.buttons["Tone Curve"]
        for _ in 0..<6 where !curve.isHittable { panel.swipeUp() }
        curve.tap()
        XCTAssertTrue(element("curve", in: app).waitForExistence(timeout: 10))
        keep("edit-curve")

        app.buttons["tool-presets"].tap()
        let look = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'look-'")).firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 30))
        look.tap()
        XCTAssertTrue(app.sliders.matching(NSPredicate(format: "label ENDSWITH 'Amount'")).firstMatch.waitForExistence(timeout: 30))
        keep("edit-presets")

        app.buttons["tool-history"].tap()
        XCTAssertTrue(app.buttons["history-0"].waitForExistence(timeout: 30), "applying a preset is a step")
        app.buttons["version-add"].tap()
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["version-0"].waitForExistence(timeout: 30))
        keep("edit-versions")
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
