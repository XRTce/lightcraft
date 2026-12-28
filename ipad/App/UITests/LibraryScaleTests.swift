import XCTest

/// The grid with 20 000 photos: the demo library many times over.
final class LibraryScaleTests: XCTestCase {
    @MainActor
    func testScroll20000Photos() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-photos", "20000", "-grid.style", "justified", "-grid.size", "200"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["photo-cell"].firstMatch.waitForExistence(timeout: 120))
        XCTAssertTrue(app.staticTexts["20,000 photos"].firstMatch.waitForExistence(timeout: 120))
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
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        let next = XCTOSSignpostMetric(subsystem: "io.github.xrtce.LightCraftPad", category: "culling", name: "NextPhoto")
        measure(metrics: [next], options: options) { app.typeKey(.rightArrow, modifierFlags: []) }
    }
}
