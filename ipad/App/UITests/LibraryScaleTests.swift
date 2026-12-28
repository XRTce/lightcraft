import XCTest

/// The grid with 20 000 photos: the demo library many times over.
final class LibraryScaleTests: XCTestCase {
    @MainActor
    func testScroll20000Photos() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-photos", "20000", "-grid.style", "justified", "-grid.size", "200"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["photo-cell"].firstMatch.waitForExistence(timeout: 120))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label LIKE '20?000 photos'")).firstMatch.waitForExistence(timeout: 120))
        let grid = app.collectionViews["photo-grid"]
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        options.invocationOptions = [.manuallyStop]
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: options) {
            grid.swipeUp(velocity: .fast)
            stopMeasuring()
            grid.swipeDown(velocity: .fast)
        }
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.descendants(matching: .any)["photo-cell"].firstMatch.waitForExistence(timeout: 30))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "grid-20000"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// From the key press until the next photo is on screen.
    @MainActor
    func testNextPhotoWhileCulling() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-cull.hint", "NO"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["photo-cell"].firstMatch.waitForExistence(timeout: 60))
        app.buttons["cull"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["cull-photo"].firstMatch.waitForExistence(timeout: 30))
        // (slower than the engine's answers, and faster)
        for place in 2...7 {
            app.typeKey(.rightArrow, modifierFlags: [])
            XCTAssertTrue(app.navigationBars["\(place) of 24"].waitForExistence(timeout: 10), "every key press goes one photo on: \(place)")
        }
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        let next = XCTOSSignpostMetric(subsystem: "io.github.xrtce.LightCraftPad", category: "culling", name: "NextPhoto")
        measure(metrics: [next], options: options) { app.typeKey(.rightArrow, modifierFlags: []) }
        // (a first run comes before the five that are measured)
        XCTAssertTrue(app.navigationBars["13 of 24"].waitForExistence(timeout: 10), "every key press goes one photo on")
    }
}
