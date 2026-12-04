import XCTest

/// Drives the real on-screen keyboard with injected taps and reads the
/// Apple-1 screen's text back through accessibility.
final class FirstLightiOSUITests: XCTestCase {
    @MainActor
    func testTypingOnTouchKeyboardReachesAppleOneScreen() throws {
        let app = XCUIApplication()
        app.launch()

        let screen = app.otherElements["apple1-screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 20), "Apple-1 screen element")
        // let the machine boot to the monitor's backslash prompt
        let booted = NSPredicate(format: "value CONTAINS %@", "\\")
        wait(for: [expectation(for: booted, evaluatedWith: screen)], timeout: 20)

        // FF00.FF0F RET : examine a range of the Woz Monitor ROM
        for label in ["F", "F", "0", "0", "Period", "F", "F", "0", "F", "Return"] {
            let key = app.buttons[label]
            XCTAssertTrue(key.waitForExistence(timeout: 5), "key \(label)")
            key.tap()
        }
        let dump = NSPredicate(format: "value CONTAINS %@", "FF00: D8 58 A0 7F")
        wait(for: [expectation(for: dump, evaluatedWith: screen)], timeout: 20)
        let shown = (screen.value as? String) ?? ""
        XCTAssertTrue(shown.contains("FF00: D8 58 A0 7F"), "screen text was:\n\(shown)")
    }

    @MainActor
    func testSwipeFlipsBetweenKeyboardAndBoard() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 20), "keyboard is the default page")
        XCTAssertFalse(app.otherElements["apple1-board"].exists)
        app.buttons["Return"].swipeLeft()
        XCTAssertTrue(app.otherElements["apple1-board"].waitForExistence(timeout: 5), "board page after swipe")
        app.otherElements["apple1-board"].swipeRight()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5), "back to keyboard")
    }
}
