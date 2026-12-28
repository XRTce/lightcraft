import XCTest

/// Launch time, and time, memory and processor use while the grid scrolls and a slider moves. The numbers are in the test
/// results (scripts/metrics.py prints them); only a crash fails here, because CI machines are noisy.
final class MetricsTests: XCTestCase {
    @MainActor
    func testLaunch() {
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            let app = XCUIApplication()
            app.launchArguments = ["-demo"]
            app.launch()
        }
    }

    @MainActor
    func testScrollTheGrid() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        let cell = app.descendants(matching: .any).matching(identifier: "photo-cell").firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTMemoryMetric(application: app), XCTCPUMetric(application: app)], options: options) {
            app.swipeUp()
            app.swipeDown()
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testDragASlider() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        let cell = app.descendants(matching: .any).matching(identifier: "photo-cell").firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        cell.tap()
        let exposure = app.sliders["Exposure"]
        XCTAssertTrue(exposure.waitForExistence(timeout: 60))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTMemoryMetric(application: app), XCTCPUMetric(application: app)], options: options) {
            exposure.dragThumb(by: 0.3)
            exposure.dragThumb(by: -0.3)
        }
        XCTAssertEqual(app.state, .runningForeground)
    }
}
