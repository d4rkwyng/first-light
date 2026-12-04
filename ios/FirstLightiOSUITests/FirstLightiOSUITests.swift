import XCTest

/// Drives the real on-screen keyboard with injected taps, the power and
/// screen-only controls, and a hardware keyboard (typeText key events), and
/// reads the Apple-1 screen's text back through accessibility.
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

    // MARK: Power

    @MainActor
    private func bootedApp() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launch()
        let screen = app.otherElements["apple1-screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 20), "Apple-1 screen element")
        let booted = NSPredicate(format: "value CONTAINS %@", "\\")
        wait(for: [expectation(for: booted, evaluatedWith: screen)], timeout: 20)
        return (app, screen)
    }

    @MainActor
    func testPowerOffAndOn() throws {
        let (app, screen) = bootedApp()
        let power = app.buttons["power"]
        XCTAssertTrue(power.waitForExistence(timeout: 5), "power button")

        power.tap()
        let dark = NSPredicate(format: "value == %@", "")
        wait(for: [expectation(for: dark, evaluatedWith: screen)], timeout: 10)
        XCTAssertEqual((screen.value as? String) ?? "", "", "screen text after power off")
        XCTAssertTrue(screen.label.contains("dark"), "label after power off: \(screen.label)")

        power.tap()
        let back = NSPredicate(format: "value CONTAINS %@", "\\")
        wait(for: [expectation(for: back, evaluatedWith: screen)], timeout: 20)
        let shown = (screen.value as? String) ?? ""
        XCTAssertTrue(shown.contains("\\"), "prompt after power on, screen text was:\n\(shown)")
        XCTAssertEqual(screen.label, "Apple-1 screen")
    }

    // MARK: Screen-only mode

    /// Enters screen-only mode (no on-screen keyboard) and types with
    /// XCUIElement.typeText (no taps) at the HardwareKeyCapture element. In the
    /// simulator XCUITest delivers this to the capture view as keyboard text
    /// (`UIKeyInput.insertText`), not as `pressesBegan` UIPress events; `typeKey`
    /// reached neither. So this proves the capture view is the keyboard target
    /// and that its text path drives the machine; the `pressesBegan` path
    /// needs a real hardware keyboard.
    @MainActor
    func testScreenOnlyHardwareKeyboardTyping() throws {
        let (app, screen) = bootedApp()
        app.buttons["screen-only"].tap()
        XCTAssertTrue(app.buttons["exit-screen-only"].waitForExistence(timeout: 5), "exit button after entering")
        XCTAssertFalse(app.buttons["Return"].exists, "no on-screen keyboard in screen-only mode")

        let keys = app.descendants(matching: .any)["hardware-keyboard"]
        XCTAssertTrue(keys.waitForExistence(timeout: 5), "hardware key capture element")
        keys.typeText("FF00.FF0F\n")
        let dump = NSPredicate(format: "value CONTAINS %@", "FF00: D8 58 A0 7F")
        wait(for: [expectation(for: dump, evaluatedWith: screen)], timeout: 20)
        let shown = (screen.value as? String) ?? ""
        XCTAssertTrue(shown.contains("FF00: D8 58 A0 7F"), "screen text was:\n\(shown)")
    }

    /// Both ways out: tap the screen to bring back the auto-hidden button,
    /// and the two-finger tap.
    @MainActor
    func testScreenOnlyExits() throws {
        let (app, screen) = bootedApp()
        let enter = app.buttons["screen-only"]
        let exit = app.buttons["exit-screen-only"]

        enter.tap()
        XCTAssertTrue(exit.waitForExistence(timeout: 5), "exit button shows on entry")
        // it fades by itself, then a tap on the screen brings it back
        let hidden = NSPredicate(format: "hittable == false")
        wait(for: [expectation(for: hidden, evaluatedWith: exit)], timeout: 10)
        screen.tap()
        let shownAgain = NSPredicate(format: "hittable == true")
        wait(for: [expectation(for: shownAgain, evaluatedWith: exit)], timeout: 5)
        exit.tap()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5), "keyboard is back after the button")

        enter.tap()
        XCTAssertTrue(exit.waitForExistence(timeout: 5))
        screen.twoFingerTap()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5), "keyboard is back after a two-finger tap")
    }
}
