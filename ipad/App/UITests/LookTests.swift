import XCTest

/// The main screens in every shape a window takes, light and dark, to look at. It fails only when a screen is not there.
final class LookTests: XCTestCase {
    @MainActor
    func testEveryShape() {
        let device = XCUIDevice.shared
        addTeardownBlock { @MainActor in
            device.orientation = .portrait
            device.appearance = .light
        }
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        for (name, orientation) in [("landscape", UIDeviceOrientation.landscapeLeft), ("portrait", .portrait)] {
            device.orientation = orientation
            for appearance in [XCUIDevice.Appearance.light, .dark] {
                app.launch()
                device.appearance = appearance
                XCTAssertTrue(isShown(appearance, app), "\(name) does not turn \(appearance == .dark ? "dark" : "light")")
                look(app, "\(name)-\(appearance == .dark ? "dark" : "light")")
            }
        }
        device.appearance = .light
        for (name, width) in [("half", 0.65), ("narrow", 0.4), ("whole", 1)] {
            resize(app, to: width)
            if name != "whole" { look(app, name) }
        }
    }

    /// In a narrow window the sidebar and the photos take turns: the key, the button and a choice go back and forth.
    @MainActor
    func testTheSidebarOfANarrowWindow() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        let cell = app.descendants(matching: .any).matching(identifier: "photo-cell").firstMatch, settings = app.buttons["settings"]
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        resize(app, to: 0.4)
        addTeardownBlock { @MainActor in self.resize(app, to: 1) }
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        app.typeKey("l", modifierFlags: [.command, .shift])
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        keep("narrow-sidebar-key")
        app.staticTexts["Picks"].firstMatch.tap()
        XCTAssertTrue(cell.waitForExistence(timeout: 20))
        XCTAssertTrue(settings.waitForNonExistence(timeout: 20))
        app.typeKey("l", modifierFlags: [.command, .shift])
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        app.typeKey("l", modifierFlags: [.command, .shift])
        XCTAssertTrue(settings.waitForNonExistence(timeout: 20))
    }

    /// By its corner, as a person does it; 1 makes the window whole again.
    @MainActor
    private func resize(_ app: XCUIApplication, to width: Double) {
        let screen = XCUIApplication(bundleIdentifier: "com.apple.springboard").windows.firstMatch
        let corner = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -8, dy: -8))
        corner.press(forDuration: 0.2, thenDragTo: screen.coordinate(withNormalizedOffset: CGVector(dx: width, dy: 0.99)), withVelocity: .slow, thenHoldForDuration: 0.4)
    }

    /// The simulator tells the app some seconds later. Between the photos is the background: its brightness says what is shown.
    @MainActor
    private func isShown(_ appearance: XCUIDevice.Appearance, _ app: XCUIApplication) -> Bool {
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "photo-cell").firstMatch.waitForExistence(timeout: 60))
        let turned = expectation(for: NSPredicate { _, _ in
            guard let image = XCUIScreen.main.screenshot().image.cgImage, let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
            // (left in the status bar, before the clock)
            let at = 12 * image.bytesPerRow + 12 * image.bitsPerPixel / 8
            return (bytes[at] < 100) == (appearance == .dark)
        }, evaluatedWith: nil)
        return XCTWaiter.wait(for: [turned], timeout: 60) == .completed
    }

    @MainActor
    private func look(_ app: XCUIApplication, _ name: String) {
        let cell = app.descendants(matching: .any).matching(identifier: "photo-cell").firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        keep("\(name)-library")
        app.typeKey("e", modifierFlags: [])
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 60))
        keep("\(name)-editor")
        app.typeKey("g", modifierFlags: [])
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        app.typeKey("l", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 20))
        keep("\(name)-sidebar")
        app.typeKey("l", modifierFlags: [.command, .shift])
    }

    @MainActor
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
