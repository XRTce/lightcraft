import XCTest

/// The Edit panel, presets and versions on a demo photo.
final class EditTests: XCTestCase {
    @MainActor
    private func openPhoto(_ arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"] + arguments
        app.launch()
        let cell = element("photo-cell", in: app)
        XCTAssertTrue(cell.waitForExistence(timeout: 60))
        cell.tap()
        XCTAssertTrue(app.sliders["Exposure"].waitForExistence(timeout: 60))
        return app
    }

    /// The app remembers which sections were open the last time.
    @MainActor
    private func open(_ section: String, in app: XCUIApplication) {
        let header = app.buttons[section].firstMatch
        let panel = element("adjust-panel", in: app)
        for _ in 0..<12 where !header.isHittable { panel.swipeUp() }
        if header.value as? String == "Closed" { header.tap() }
        let isOpen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Open'"), object: header)
        XCTAssertEqual(XCTWaiter.wait(for: [isOpen], timeout: 10), .completed, "\(section) opens")
    }

    @MainActor
    func testEditAPhoto() {
        let app = openPhoto()
        XCTAssertTrue(element("histogram", in: app).exists)
        open("Tone Curve", in: app)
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
        XCTAssertTrue(app.alerts.buttons["Save"].waitForExistence(timeout: 10))
        app.alerts.buttons["Save"].tap()
        let version = app.buttons["version-0"]
        XCTAssertTrue(version.waitForExistence(timeout: 30))

        // Going back to a version is a step like any other: Undo returns from it.
        app.buttons["history-previous"].tap()
        XCTAssertTrue(app.buttons["history-0"].wait(for: \.isSelected, toEqual: true, timeout: 10))
        version.tap()
        let undo = app.navigationBars.buttons["Undo"]
        XCTAssertTrue(app.buttons["history-0"].wait(for: \.isSelected, toEqual: false, timeout: 10), "the version is back")
        undo.tap()
        XCTAssertTrue(app.buttons["history-0"].wait(for: \.isSelected, toEqual: true, timeout: 10), "undo leaves the version again")
        keep("edit-versions")
    }

    @MainActor
    func testOneDragIsOneUndoStepAndThePanelScrollsFromASlider() {
        let app = openPhoto()
        let exposure = app.sliders["Exposure"], undo = app.navigationBars.buttons["Undo"]
        let start = exposure.value as? String
        XCTAssertFalse(undo.isEnabled)
        exposure.dragThumb(by: 0.3)
        XCTAssertTrue(undo.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        undo.tap()
        XCTAssertTrue(undo.wait(for: \.isEnabled, toEqual: false, timeout: 10), "one step for the whole drag")
        XCTAssertEqual(exposure.value as? String, start)

        // Up and down on a slider is the panel's.
        let before = exposure.frame.minY
        let from = app.sliders["Contrast"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 6, dy: -200)))
        XCTAssertLessThan(exposure.frame.minY, before - 50)
        XCTAssertFalse(undo.isEnabled, "and changes nothing")
    }

    @MainActor
    func testCurvePointsMoveWithAFinger() {
        let app = openPhoto()
        open("Tone Curve", in: app)
        app.segmentedControls.buttons["RGB"].firstMatch.tap()
        let curve = element("curve", in: app)
        XCTAssertTrue(curve.waitForExistence(timeout: 10))
        let panel = element("adjust-panel", in: app)
        for _ in 0..<4 where curve.frame.maxY > panel.frame.maxY { panel.swipeUp(velocity: .slow) }
        // A tap adds a point, and a drag that starts beside it (22 points are within reach) takes it along, also straight down.
        let middle = curve.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.tap()
        XCTAssertTrue(app.buttons["Delete Point"].wait(for: \.isEnabled, toEqual: true, timeout: 10))
        let beside = middle.withOffset(CGVector(dx: 14, dy: 10))
        beside.press(forDuration: 0.05, thenDragTo: beside.withOffset(CGVector(dx: 0, dy: 50)))
        let point = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Point 2'")).firstMatch
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated { (point.value as? String)?.contains("128, output 128") == false && (point.value as? String)?.hasPrefix("Input 128") == true }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 10), .completed, "\(point.value ?? "")")
        keep("edit-curve-points")
    }

    @MainActor
    func testTEMPHold() {
        let app = openPhoto()
        let c = app.sliders["Contrast"]
        c.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).press(forDuration: 0.05, thenDragTo: c.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.75)), withVelocity: .default, thenHoldForDuration: 3)
        XCTFail("video")
    }

    @MainActor
    func testNumbersFollowTheRegion() {
        let app = openPhoto(["-AppleLocale", "de_DE"])
        XCTAssertEqual((app.sliders["Exposure"].value as? String)?.contains(","), true)
    }

    @MainActor
    func testProofFocusAndCompare() {
        let app = openPhoto()
        app.buttons["view-menu"].tap()
        app.buttons["Soft Proof"].tap()
        let options = app.buttons["proof-options"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        keep("edit-proof")
        options.tap()
        XCTAssertTrue(app.buttons["Choose Printer Profile…"].waitForExistence(timeout: 10))
        keep("edit-proof-menu")
        app.buttons["Rec. 2020"].tap()
        XCTAssertTrue(options.wait(for: \.label, toEqual: "Proof: Rec. 2020", timeout: 10))
        app.buttons["proof-close"].tap()
        XCTAssertTrue(options.waitForNonExistence(timeout: 10))

        app.buttons["view-menu"].tap()
        keep("edit-view-menu")
        app.buttons["Split"].firstMatch.tap()
        XCTAssertTrue(element("compare-split", in: app).waitForExistence(timeout: 20))
        keep("edit-split")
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
