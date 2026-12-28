import XCTest

extension XCUIElement {
    /// Drags one of the app's sliders by a part of its width, as a finger does, and checks that its value follows.
    /// (`adjust(toNormalizedSliderPosition:)` needs a system slider's thumb.)
    @MainActor
    func dragThumb(by part: Double) {
        let before = value as? String
        // Below the title, where the track is.
        let start = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        start.press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.5 + part, dy: 0.75)))
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in MainActor.assumeIsolated { self.value as? String != before } }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 10), .completed, "the slider moved")
    }
}
