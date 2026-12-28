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
                look(app, "\(name)-\(appearance == .dark ? "dark" : "light")")
            }
        }
        // By its corner, as a person makes a window smaller; the last step makes it whole again.
        device.appearance = .light
        for (name, width) in [("half", 0.65), ("narrow", 0.4), ("whole", 1)] {
            let window = app.windows.firstMatch
            let screen = XCUIApplication(bundleIdentifier: "com.apple.springboard").windows.firstMatch
            let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -8, dy: -8))
            corner.press(forDuration: 0.2, thenDragTo: screen.coordinate(withNormalizedOffset: CGVector(dx: width, dy: 0.99)))
            if name != "whole" { look(app, name) }
        }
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
