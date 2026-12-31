import XCTest
import UIKit

/// Drives the real on-screen keyboard with injected taps, the power and
/// screen-only controls, and a hardware keyboard (typeText key events), and
/// reads the Apple-1 screen's text back through accessibility.
final class FirstLightiOSUITests: XCTestCase {
    /// Every test's app: saved settings cleared (Debug hook `--reset-defaults`,
    /// ignored by Release builds), and the welcome card marked as already
    /// shown through Foundation's argument domain (`-tourOffered YES`, read by
    /// any build), so the bench comes up powered with nothing over it. The
    /// welcome tests launch without these.
    @MainActor
    private func makeApp(resetDefaults: Bool = true, skipWelcome: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        if resetDefaults { app.launchArguments += ["--reset-defaults"] }
        if skipWelcome { app.launchArguments += ["-tourOffered", "YES"] }
        return app
    }

    @MainActor
    func testTypingOnTouchKeyboardReachesAppleOneScreen() throws {
        let app = makeApp()
        app.launch()

        let screen = app.descendants(matching: .any)["apple1-screen"]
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

    /// Show the board. On a big window on its side it is always out, next to
    /// the keyboard, and there is no switch.
    @MainActor
    private func flipToBoard(_ app: XCUIApplication) {
        XCTAssertTrue(app.otherElements["apple1-keyboard"].waitForExistence(timeout: 20), "keyboard element")
        let board = app.segmentedControls.buttons["Board"]
        if board.exists { board.tap() }
    }

    @MainActor
    private func flipToKeyboard(_ app: XCUIApplication) {
        let keyboard = app.segmentedControls.buttons["Keyboard"]
        if keyboard.exists { keyboard.tap() }
    }

    @MainActor
    func testSwitchFlipsBetweenKeyboardAndBoard() throws {
        let app = makeApp()
        app.launch()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 20), "keyboard is out at launch")
        guard app.segmentedControls.buttons["Board"].exists else {
            XCTAssertTrue(app.otherElements["apple1-board"].exists, "no switch: board and keyboard are both out")
            return
        }
        XCTAssertFalse(app.otherElements["apple1-board"].exists)
        flipToBoard(app)
        XCTAssertTrue(app.otherElements["apple1-board"].waitForExistence(timeout: 5), "board after the switch")
        flipToKeyboard(app)
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5), "back to keyboard")
    }

    /// As on the Mac: a chip dragged off its socket goes to the shelf and the
    /// machine stops hearing keys; let go short of its spot it stays out; let go
    /// on its spot it seats, and the monitor prompt comes back.
    @MainActor
    func testDragChipOffTheBoardAndBackFromTheShelf() throws {
        let (app, screen) = bootedApp()
        flipToBoard(app)
        let board = app.otherElements["apple1-board"]
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        let cpu = app.buttons["shelf-cpu"]
        XCTAssertTrue(cpu.waitForExistence(timeout: 5), "the 6502 is on the shelf's list")
        XCTAssertTrue(cpu.label.hasSuffix("in the machine"), cpu.label)
        let onShelf = cpu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // the 6502's socket: BoardView.zone(for: .cpu), centered at (339, 500) of 1000 x 582
        let socket = board.coordinate(withNormalizedOffset: CGVector(dx: 0.339, dy: 0.859))
        let bare = board.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.42))
        socket.press(forDuration: 0.05, thenDragTo: bare)
        let out = NSPredicate(format: "label ENDSWITH %@", "on the shelf")
        wait(for: [expectation(for: out, evaluatedWith: cpu)], timeout: 5)

        onShelf.press(forDuration: 0.05, thenDragTo: bare)
        sleep(1)
        XCTAssertTrue(cpu.label.hasSuffix("on the shelf"), "a miss leaves it on the shelf: \(cpu.label)")

        app.buttons["clear-screen"].tap()
        onShelf.press(forDuration: 0.05, thenDragTo: socket)
        let back = NSPredicate(format: "label ENDSWITH %@", "in the machine")
        wait(for: [expectation(for: back, evaluatedWith: cpu)], timeout: 5)
        let prompt = NSPredicate(format: "value CONTAINS %@", "\\")
        wait(for: [expectation(for: prompt, evaluatedWith: screen)], timeout: 20)
        shoot("bench-reseated-\(device)")
    }

    /// How much of a screenshot of `board` is in the color of the ring around a tapped part.
    @MainActor
    private func ringPixels(_ board: XCUIElement) throws -> Int {
        let image = try XCTUnwrap(board.screenshot().image.cgImage)
        let w = image.width, h = image.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try XCTUnwrap(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return stride(from: 0, to: px.count, by: 4).filter { px[$0] < 120 && px[$0 + 1] > 215 && px[$0 + 2] > 225 }.count
    }

    /// A tapped part gets a ring on the board, on the board itself and from the
    /// shelf; pulling a part takes the ring away.
    @MainActor
    func testTappedPartIsRinged() throws {
        let (app, _) = bootedApp()
        flipToBoard(app)
        let board = app.otherElements["apple1-board"], cpu = app.buttons["shelf-cpu"]
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertLessThan(try ringPixels(board), 20, "nothing is ringed before a tap")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.339, dy: 0.85)).tap() // the 6502
        XCTAssertTrue(cpu.wait(for: \.isSelected, toEqual: true, timeout: 5), "the shelf marks the tapped chip's set")
        shoot("part-tapped-\(device)")
        XCTAssertGreaterThan(try ringPixels(board), 200, "a ring around the tapped chip")
        app.buttons["shelf-ramW"].tap()
        XCTAssertTrue(cpu.wait(for: \.isSelected, toEqual: false, timeout: 5))
        shoot("part-tapped-shelf-\(device)")
        XCTAssertGreaterThan(try ringPixels(board), 800, "a ring around each chip of the set")
        app.buttons["shelf-ramW"].doubleTap()
        let out = NSPredicate(format: "label ENDSWITH %@", "on the shelf")
        wait(for: [expectation(for: out, evaluatedWith: app.buttons["shelf-ramW"])], timeout: 5)
        XCTAssertLessThan(try ringPixels(board), 20, "pulled: the ring is gone")
    }

    /// The button at the end of the shelf gives the board the whole window: it
    /// grows, parts still come out and go back, and the same button returns to
    /// the bench with the machine still hearing keys.
    @MainActor
    func testBoardOnTheWholeScreenAndBack() throws {
        let (app, screen) = bootedApp()
        flipToBoard(app)
        let board = app.otherElements["apple1-board"], full = app.buttons["board-full"]
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        let before = board.frame
        full.tap()
        XCTAssertTrue(app.buttons["power"].waitForNonExistence(timeout: 5), "the control bar makes room")
        XCTAssertGreaterThan(board.frame.width * board.frame.height, before.width * before.height * 1.05)
        shoot("board-full-\(device)")
        let cpu = app.buttons["shelf-cpu"]
        cpu.doubleTap()
        wait(for: [expectation(for: NSPredicate(format: "label ENDSWITH %@", "on the shelf"), evaluatedWith: cpu)], timeout: 5)
        cpu.doubleTap()
        wait(for: [expectation(for: NSPredicate(format: "label ENDSWITH %@", "in the machine"), evaluatedWith: cpu)], timeout: 5)
        full.tap()
        XCTAssertTrue(app.buttons["power"].waitForExistence(timeout: 5), "back to the bench")
        XCTAssertEqual(board.frame.width, before.width, accuracy: 1)
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS %@", "\\"), evaluatedWith: screen)], timeout: 20)
        app.buttons["clear-screen"].tap()
        screen.typeText("FF00")
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS %@", "FF00"), evaluatedWith: screen)], timeout: 20)
    }

    /// Pull the keyboard's plug from the shelf (double-tap): typing then says
    /// why nothing happens instead of staying silent.
    @MainActor
    func testUnpluggedKeyboardExplainsItself() throws {
        let (app, _) = bootedApp()
        flipToBoard(app)
        let plug = app.buttons["shelf-keyboard"]
        XCTAssertTrue(plug.waitForExistence(timeout: 5))
        plug.doubleTap()
        let out = NSPredicate(format: "label ENDSWITH %@", "on the shelf")
        wait(for: [expectation(for: out, evaluatedWith: plug)], timeout: 5)
        flipToKeyboard(app)
        app.buttons["F"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["typing-hint"].waitForExistence(timeout: 5))
    }

    // MARK: The Sanyo monitor (the Mac's MonitorView)

    /// The bench scene's monitor: its three knobs are on screen, inside the
    /// window, outside the tube, and dragging BRIGHT up turns it (the value
    /// moves off the 50% center); the tube still types after.
    @MainActor
    func testMonitorKnobsTurn() throws {
        let (app, screen) = bootedApp()
        var knobs: [XCUIElement] = []
        for name in ["BRIGHT", "CONTR", "V-HOLD"] {
            let knob = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "\(name) monitor knob")).firstMatch
            XCTAssertTrue(knob.waitForExistence(timeout: 5), "\(name) knob")
            XCTAssertTrue(app.windows.firstMatch.frame.contains(knob.frame), "\(name) knob \(knob.frame) inside the window")
            XCTAssertFalse(knob.frame.intersects(screen.frame), "\(name) knob \(knob.frame) clear of the tube \(screen.frame)")
            knobs.append(knob)
        }
        let bright = knobs[0]
        XCTAssertEqual(bright.value as? String, "50%")
        let start = bright.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -40)))
        let turned = NSPredicate(format: "value != %@", "50%")
        wait(for: [expectation(for: turned, evaluatedWith: bright)], timeout: 5)
        XCTAssertNotEqual(bright.value as? String, "50%", "BRIGHT after a drag up")
        // the knobs never steal the keyboard: type a line after turning
        typeDumpOnCaps(app, screen)
    }

    /// The Debug `--type` hook (the screenshot runs use it) reaches the tube
    /// inside the monitor, and RETURN on the cap then dumps the Woz Monitor ROM.
    /// XCUIApplication strips a trailing "\n" or "\r" from a launch argument
    /// (seen 2026-12-04: the line typed, RETURN never came), so the RETURN is
    /// the cap here; `simctl launch ... --type $'FF00.FF0F\n'` covers the hook's
    /// own RETURN.
    @MainActor
    func testTypeHookDumpsROMInsideMonitor() throws {
        let app = makeApp()
        app.launchArguments += ["--type", "FF00.FF0F"]
        app.launch()
        let screen = app.descendants(matching: .any)["apple1-screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 20), "Apple-1 screen element")
        let typed = NSPredicate(format: "value CONTAINS %@", "FF00.FF0F")
        wait(for: [expectation(for: typed, evaluatedWith: screen)], timeout: 20)
        app.buttons["Return"].tap()
        let dump = NSPredicate(format: "value CONTAINS %@", "FF00: D8 58 A0 7F")
        wait(for: [expectation(for: dump, evaluatedWith: screen)], timeout: 30)
        let shown = (screen.value as? String) ?? ""
        XCTAssertTrue(shown.contains("FF00: D8 58 A0 7F"), "screen text was:\n\(shown)\nargs: \(app.launchArguments)")
    }

    /// Landscape (rotated with XCUIDevice, which also turns an iPad simulator
    /// that ignores the app's own geometry request): the monitor's knobs stay
    /// on screen and clear of the tube, typing still works, and a screenshot
    /// is attached (exported for the parity record).
    @MainActor
    func testLandscapeSceneTypesAndKeepsKnobs() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let (app, screen) = bootedApp()
        try skipIfOuterScreenStaysUpright(app)
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(window.width, window.height, "rotated to landscape: \(window)")
        for name in ["BRIGHT", "CONTR", "V-HOLD"] {
            let knob = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "\(name) monitor knob")).firstMatch
            XCTAssertTrue(knob.waitForExistence(timeout: 5), "\(name) knob")
            XCTAssertTrue(window.contains(knob.frame), "\(name) knob \(knob.frame) inside \(window)")
            XCTAssertFalse(knob.frame.intersects(screen.frame), "\(name) knob clear of the tube")
        }
        typeDumpOnCaps(app, screen)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "landscape-scene"
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: Power

    /// XCUIDevice.orientation does not turn a closed iPhone Duo's outer screen
    /// (466x678 pt). Turn the simulator itself first, and these tests run there.
    @MainActor
    private func skipIfOuterScreenStaysUpright(_ app: XCUIApplication) throws {
        let size = app.windows.firstMatch.frame.size
        if size == CGSize(width: 466, height: 678) {
            throw XCTSkip("closed iPhone Duo: rotate the simulator to landscape to run this")
        }
    }

    @MainActor
    private func bootedApp() -> (XCUIApplication, XCUIElement) {
        let app = makeApp()
        app.launch()
        let screen = app.descendants(matching: .any)["apple1-screen"]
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
        XCTAssertEqual(screen.label, "Apple-1 screen, accepts keyboard input")
    }

    /// A booted app; an iPad is turned on its side, for the desk layout.
    @MainActor
    private func sidewaysOnIPad() -> (XCUIApplication, XCUIElement) {
        let (app, screen) = bootedApp()
        if device == "ipad" {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(app.buttons["toggle-board"].waitForExistence(timeout: 10), "the desk layout on its side")
            sleep(1)
        }
        return (app, screen)
    }

    /// BOARD on the control panel puts the board away, gives the monitor its
    /// room, and brings it back. Only the desk layout has the board out beside
    /// the monitor.
    @MainActor
    func testBoardHidesAndComesBack() throws {
        let (app, screen) = sidewaysOnIPad()
        defer { XCUIDevice.shared.orientation = .portrait }
        let key = app.buttons["toggle-board"], board = app.otherElements["apple1-board"]
        guard key.waitForExistence(timeout: 5) else {
            XCTAssertTrue(app.segmentedControls.buttons["Board"].exists, "no BOARD key only where the switch is")
            throw XCTSkip("this layout keeps the board behind the Keyboard/Board switch")
        }
        XCTAssertTrue(board.exists, "board out at launch")
        let before = screen.frame.width
        shoot("board-out-\(device)")
        key.tap()
        XCTAssertTrue(board.waitForNonExistence(timeout: 5), "board put away")
        XCTAssertTrue(app.buttons["Return"].isHittable, "keyboard still out")
        XCTAssertGreaterThan(screen.frame.width, before, "the monitor grows")
        typeDumpOnCaps(app, screen)
        shoot("board-hidden-\(device)")
        key.tap()
        XCTAssertTrue(board.waitForExistence(timeout: 5), "board back")
    }

    // MARK: Screen-only mode

    /// Enters screen-only mode (no on-screen keyboard) and types with
    /// XCUIElement.typeText (no taps) at the shipped screen element itself: the
    /// view covering the tube is the keyboard target and the one accessibility
    /// element (label "Apple-1 screen, accepts keyboard input"); there is no
    /// separate keyboard stub and no test-only configuration. In the simulator
    /// XCUITest delivers this to the view as keyboard text
    /// (`UIKeyInput.insertText`), not as `pressesBegan` UIPress events; `typeKey`
    /// reached neither. So this proves the screen view is the keyboard target
    /// and that its text path drives the machine; the `pressesBegan` path
    /// needs a real hardware keyboard.
    @MainActor
    func testScreenOnlyHardwareKeyboardTyping() throws {
        let (app, screen) = bootedApp()
        app.buttons["screen-only"].tap()
        XCTAssertTrue(app.buttons["exit-screen-only"].waitForExistence(timeout: 5), "exit button after entering")
        XCTAssertFalse(app.buttons["Return"].exists, "no on-screen keyboard in screen-only mode")

        XCTAssertEqual(screen.label, "Apple-1 screen, accepts keyboard input")
        XCTAssertFalse(app.descendants(matching: .any)["hardware-keyboard"].exists, "no separate keyboard element")
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Apple-1 screen'")).count, 1,
                       "VoiceOver sees exactly one screen element")
        screen.typeText("FF00.FF0F\n")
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

    // MARK: Board and credits

    /// The shared Mac board reflects the machine:
    /// powering off changes its accessibility label.
    @MainActor
    func testBoardPageIsLive() throws {
        let (app, _) = bootedApp()
        sleep(1)
        shoot("parity5-bench-\(device)")
        flipToBoard(app)
        let board = app.otherElements["apple1-board"]
        XCTAssertTrue(board.waitForExistence(timeout: 5), "board on screen")
        XCTAssertTrue(board.label.hasSuffix("Powered."), "label: \(board.label)")
        sleep(1)
        shoot("parity5-board-\(device)")
        app.buttons["power"].tap()
        let off = NSPredicate(format: "label ENDSWITH %@", "Unpowered.")
        wait(for: [expectation(for: off, evaluatedWith: board)], timeout: 10)
    }

    /// Switch-to-board wall time, first visit and again. Reported, not asserted
    /// tightly: XCUITest adds its own settle time on top of the app's work.
    @MainActor
    func testBoardPageTimeToElement() throws {
        let (app, _) = bootedApp()
        let board = app.otherElements["apple1-board"]
        var ms: [Double] = []
        for _ in 0..<3 {
            let start = Date()
            flipToBoard(app)
            XCTAssertTrue(board.waitForExistence(timeout: 5))
            ms.append(Date().timeIntervalSince(start) * 1000)
            flipToKeyboard(app)
            XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5))
        }
        print("FLPERF-UITEST switch-to-board-element ms (visit 1 cold, 2-3 warm): \(ms.map { String(format: "%.0f", $0) })")
    }

    /// The About button opens the credits sheet with the P-LAB 2513 glyph
    /// credit and its CC BY 4.0 license, and no photo or expansion-card credits.
    @MainActor
    func testCreditsSheet() throws {
        let (app, _) = bootedApp()
        let about = app.buttons["about"]
        XCTAssertTrue(about.waitForExistence(timeout: 5), "About button")
        about.tap()
        let plab = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'P-LAB' AND label CONTAINS 'CC BY 4.0'")).firstMatch
        XCTAssertTrue(plab.waitForExistence(timeout: 5), "P-LAB CC BY 4.0 credit line")
        XCTAssertTrue(plab.label.contains("2513"), "label: \(plab.label)")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'd4rkwyng'")).firstMatch.exists, "GitHub link")
        shoot("about-\(device)")
        for name in ["15 Puzzle", "Mandelbrot 65", "Microchess"] {
            XCTAssertTrue(app.descendants(matching: .any)["license-\(name)"].firstMatch.exists, "\(name) license")
        }
        let license = app.buttons["Microchess license"].firstMatch
        for _ in 0..<5 where !license.isHittable { app.swipeUp() }
        license.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Peter Jennings benlo.com' AND label CONTAINS 'free of charge'")).firstMatch.waitForExistence(timeout: 5), "the license's full text")
        shoot("about-license-\(device)")
        for word in ["apple1software", "first-light", "applefritter", "willegal"] {
            XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", word)).firstMatch.exists, word)
        }
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'kalinchuk'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'Smithsonian'")).firstMatch.exists)
        app.buttons["credits-done"].tap()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5), "back to the keyboard after Done")
    }

    // MARK: Hold-to-activate RESET and CLR caps

    /// Types A B C with the keyboard's own caps and waits for them on screen.
    @MainActor
    private func typeABC(_ app: XCUIApplication, _ screen: XCUIElement) {
        for label in ["A", "B", "C"] { app.buttons[label].tap() }
        let typed = NSPredicate(format: "value CONTAINS %@", "ABC")
        wait(for: [expectation(for: typed, evaluatedWith: screen)], timeout: 10)
    }

    private func promptCount(_ screen: XCUIElement) -> Int {
        ((screen.value as? String) ?? "").filter { $0 == "\\" }.count
    }

    /// A short tap on the on-keyboard RESET cap does nothing; holding it resets
    /// (the monitor prints a fresh `\` prompt). The control-bar RESET stays a tap.
    @MainActor
    func testResetCapNeedsALongPress() throws {
        let (app, screen) = bootedApp()
        typeABC(app, screen)
        let before = promptCount(screen)
        let cap = app.buttons["key-Reset key"]
        XCTAssertTrue(cap.waitForExistence(timeout: 5), "RESET cap")
        XCTAssertEqual(cap.label, "Reset key")

        cap.tap()
        sleep(2)
        XCTAssertTrue(((screen.value as? String) ?? "").contains("ABC"), "a tap must not reset; screen:\n\((screen.value as? String) ?? "")")
        XCTAssertEqual(promptCount(screen), before, "no new prompt after a tap")

        cap.press(forDuration: 1.0)
        let again = NSPredicate { _, _ in self.promptCount(screen) > before }
        wait(for: [expectation(for: again, evaluatedWith: nil)], timeout: 10)
        XCTAssertGreaterThan(promptCount(screen), before, "a long press resets to a new \\ prompt")
    }

    @MainActor
    func testClearCapNeedsALongPress() throws {
        let (app, screen) = bootedApp()
        typeABC(app, screen)
        let cap = app.buttons["key-Clear screen key"]
        XCTAssertTrue(cap.waitForExistence(timeout: 5), "CLR cap")

        cap.tap()
        sleep(2)
        XCTAssertTrue(((screen.value as? String) ?? "").contains("ABC"), "a tap must not clear the screen")

        cap.press(forDuration: 1.0)
        let cleared = NSPredicate(format: "NOT (value CONTAINS %@)", "ABC")
        wait(for: [expectation(for: cleared, evaluatedWith: screen)], timeout: 10)
        XCTAssertFalse(((screen.value as? String) ?? "").contains("ABC"), "a long press clears the screen")
    }

    /// The control bar's RESET is still a plain tap.
    @MainActor
    func testControlBarResetStaysATap() throws {
        let (app, screen) = bootedApp()
        typeABC(app, screen)
        let before = promptCount(screen)
        app.buttons["reset"].tap()
        let again = NSPredicate { _, _ in self.promptCount(screen) > before }
        wait(for: [expectation(for: again, evaluatedWith: nil)], timeout: 10)
        XCTAssertGreaterThan(promptCount(screen), before)
    }

    // MARK: Foldable (iPhone Duo) layout
    //
    // XCTest cannot fold the device, so the half-open and flat layouts are
    // exercised two ways: with the app's Debug-only `--fake-fold` hook, which
    // feeds the layout a synthetic posture and a hinge band (layout only, not
    // the system's fold API), and, on the Duo, with whatever posture the
    // simulator was left in (Xcode's device window can fold it).

    @MainActor
    private func foldApp(_ args: [String]) -> (XCUIApplication, XCUIElement) {
        let app = makeApp()
        app.launchArguments += args
        app.launch()
        let screen = app.descendants(matching: .any)["apple1-screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 20), "Apple-1 screen element")
        let booted = NSPredicate(format: "value CONTAINS %@", "\\")
        wait(for: [expectation(for: booted, evaluatedWith: screen)], timeout: 20)
        return (app, screen)
    }

    /// Taps FF00.FF0F RETURN on the keyboard's own caps and checks the dump.
    @MainActor
    private func typeDumpOnCaps(_ app: XCUIApplication, _ screen: XCUIElement) {
        for label in ["F", "F", "0", "0", "Period", "F", "F", "0", "F", "Return"] {
            let key = app.buttons[label]
            XCTAssertTrue(key.waitForExistence(timeout: 5), "key \(label)")
            XCTAssertTrue(key.isHittable, "key \(label) is hittable")
            key.tap()
        }
        let dump = NSPredicate(format: "value CONTAINS %@", "FF00: D8 58 A0 7F")
        wait(for: [expectation(for: dump, evaluatedWith: screen)], timeout: 20)
        let shown = (screen.value as? String) ?? ""
        XCTAssertTrue(shown.contains("FF00: D8 58 A0 7F"), "screen text was:\n\(shown)")
    }

    /// No interactive element may touch the hinge band. Level hinge: the screen
    /// sits above it and the keyboard below. Upright hinge: the keyboard is on
    /// its left and the screen on its right.
    @MainActor
    private func assertClearOfHinge(_ app: XCUIApplication, _ screen: XCUIElement) {
        let hinge = app.descendants(matching: .any)["fold-hinge"]
        XCTAssertTrue(hinge.waitForExistence(timeout: 10), "hinge band element")
        let band = hinge.frame
        XCTAssertGreaterThan(min(band.width, band.height), 10, "hinge band has a real size: \(band)")
        var checked = 0
        for query in [app.buttons, app.switches, app.sliders, app.textFields, app.otherElements.matching(identifier: "apple1-keyboard")] {
            for el in query.allElementsBoundByIndex where el.exists && !el.frame.isEmpty {
                checked += 1
                XCTAssertFalse(el.frame.intersects(band.insetBy(dx: 0.5, dy: 0.5)),   // frames round to pixels
                               "\(el.identifier.isEmpty ? el.label : el.identifier) \(el.frame) crosses the hinge \(band)")
            }
        }
        XCTAssertGreaterThan(checked, 10, "checked the keyboard caps and the control bar, got \(checked)")
        let keyboard = app.otherElements["apple1-keyboard"]
        if band.height > band.width {
            XCTAssertLessThanOrEqual(keyboard.frame.maxX, band.minX + 1, "keyboard \(keyboard.frame) left of hinge \(band)")
            XCTAssertGreaterThanOrEqual(screen.frame.minX, band.maxX - 1, "screen \(screen.frame) right of hinge \(band)")
            return
        }
        XCTAssertLessThanOrEqual(screen.frame.maxY, band.minY + 1, "screen \(screen.frame) above hinge \(band)")
        XCTAssertGreaterThanOrEqual(keyboard.frame.minY, band.maxY - 1, "keyboard \(keyboard.frame) below hinge \(band)")
        XCTAssertGreaterThan(app.buttons["power"].frame.minY, band.maxY - 1, "control bar below the hinge")
    }

    @MainActor
    func testFoldTabletopTypingAndHingeClear() throws {
        let (app, screen) = foldApp(["--fake-fold", "tabletop"])
        assertClearOfHinge(app, screen)
        typeDumpOnCaps(app, screen)
    }

    @MainActor
    func testFoldFlatTypingAndHingeClear() throws {
        let (app, screen) = foldApp(["--fake-fold", "flat"])
        assertClearOfHinge(app, screen)
        typeDumpOnCaps(app, screen)
    }

    /// The tabletop split keeps the other controls working too.
    @MainActor
    func testFoldTabletopControlsStillWork() throws {
        let (app, screen) = foldApp(["--fake-fold", "tabletop"])
        app.buttons["power"].tap()
        let dark = NSPredicate(format: "value == %@", "")
        wait(for: [expectation(for: dark, evaluatedWith: screen)], timeout: 10)
        app.buttons["power"].tap()
        let back = NSPredicate(format: "value CONTAINS %@", "\\")
        wait(for: [expectation(for: back, evaluatedWith: screen)], timeout: 20)
        app.buttons["screen-only"].tap()
        XCTAssertTrue(app.buttons["exit-screen-only"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["fold-hinge"].exists, "screen-only mode has no hinge split")
        app.buttons["exit-screen-only"].tap()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5))
        app.buttons["about"].tap()
        XCTAssertTrue(app.buttons["credits-done"].waitForExistence(timeout: 5))
        app.buttons["credits-done"].tap()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5))
    }

    /// Half-open like a laptop, the cassette library stays on the lower half:
    /// the monitor above the hinge is in view while choosing and loading.
    @MainActor
    func testFoldTabletopTapesStayOnOneHalf() throws {
        let (app, screen) = foldApp(["--fake-fold", "tabletop"])
        app.buttons["tapes"].tap()
        let done = app.buttons["tapes-done"], bar = app.navigationBars["Cassettes"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "tape library")
        sleep(1)
        shoot("fold-tapes-\(device)")
        let band = app.descendants(matching: .any)["fold-hinge"].frame
        XCTAssertGreaterThan(band.height, 10, "hinge band \(band)")
        for el in [done, bar, app.staticTexts["deck-tape"], app.buttons["deck-PLAY"]] {
            XCTAssertGreaterThanOrEqual(el.frame.minY, band.maxY - 1, "\(el) below the hinge \(band)")
        }
        XCTAssertLessThanOrEqual(screen.frame.maxY, band.minY + 1, "the monitor keeps the upper half")
        XCTAssertFalse(app.buttons["Return"].exists, "the keyboard is put away while the library is open")
        done.tap()
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5), "Done brings the keyboard back")
        app.buttons["tapes"].tap()
        XCTAssertTrue(app.buttons["load-own-tape"].waitForExistence(timeout: 5), "own tapes on the half too")
        let puzzle = app.buttons["tape-15 Puzzle"]
        XCTAssertTrue(puzzle.waitForExistence(timeout: 5))
        puzzle.tap()
        let toast = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'LOADING 15 PUZZLE'")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "loading shows on the monitor")
        XCTAssertLessThanOrEqual(toast.frame.maxY, band.minY + 1, "loading stays above the hinge")
        shoot("fold-tapes-loading-\(device)")
        XCTAssertTrue(app.buttons["Return"].waitForExistence(timeout: 5), "the keyboard is back")
        XCTAssertTrue(waitForScreen(screen, timeout: 30) { $0.contains("300R") }, "the tape runs")
    }

    /// On the Duo with whatever posture the system really reports (the
    /// simulator boots it in one fixed posture): types on the caps; if the
    /// system reports a hinge band, nothing interactive touches it.
    @MainActor
    func testRealPostureTypingAndHinge() throws {
        let (app, screen) = foldApp(["--fold-debug"])
        let info = app.descendants(matching: .any)["fold-debug"]
        XCTAssertTrue(info.waitForExistence(timeout: 10))
        let report = info.label
        print("FOLD-REAL-POSTURE \(report)")
        add(XCTAttachment(string: report))
        if app.descendants(matching: .any)["fold-hinge"].exists {
            assertClearOfHinge(app, screen)
        }
        typeDumpOnCaps(app, screen)
    }

    /// Parses the app's debug line `occlusion={{x, y}, {w, h}};{{...}}` into rects.
    private func occlusionRects(_ report: String) -> [CGRect] {
        guard let r = report.range(of: "occlusion="), let e = report.range(of: " probe=") else { return [] }
        let nums = report[r.upperBound..<e.lowerBound].split(whereSeparator: { !"0123456789.-".contains($0) })
            .compactMap { Double($0) }
        return stride(from: 0, to: nums.count - 3, by: 4).map { CGRect(x: nums[$0], y: nums[$0 + 1], width: nums[$0 + 2], height: nums[$0 + 3]) }
    }

    /// No interactive element may touch a sensor cut-out (an occlusion region
    /// the system reports), folded or in the tabletop split. On the Duo the
    /// system reports two; on other devices none, and the check is vacuous.
    @MainActor
    private func assertClearOfOcclusions(_ args: [String]) throws {
        let (app, _) = foldApp(["--fold-debug"] + args)
        let info = app.descendants(matching: .any)["fold-debug"]
        XCTAssertTrue(info.waitForExistence(timeout: 10))
        let rects = occlusionRects(info.label)
        print("FOLD-OCCLUSIONS \(args) \(rects) from: \(info.label)")
        if ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4",
           min(app.frame.width, app.frame.height) < 600 {   // the outer screen
            XCTAssertEqual(rects.count, 2, "the Duo's outer screen reports two occlusion regions: \(info.label)")
        }
        var checked = 0
        for query in [app.buttons, app.switches, app.sliders, app.textFields] {
            for el in query.allElementsBoundByIndex where el.exists && !el.frame.isEmpty {
                checked += 1
                for r in rects {
                    XCTAssertFalse(el.frame.intersects(r), "\(el.identifier.isEmpty ? el.label : el.identifier) \(el.frame) is under the cut-out \(r)")
                }
            }
        }
        XCTAssertGreaterThan(checked, 10, "checked \(checked) interactive elements")
    }

    @MainActor
    func testFoldedControlsAvoidOcclusionRegions() throws { try assertClearOfOcclusions([]) }

    @MainActor
    func testTabletopControlsAvoidOcclusionRegions() throws { try assertClearOfOcclusions(["--fake-fold", "tabletop"]) }

    /// Release builds must ignore `--fake-fold`: no hinge band, the normal
    /// layout. Only meaningful against a Release build, so it runs when
    /// TEST_RUNNER_FL_EXPECT_RELEASE=1 is set (see the phase 4b notes).
    @MainActor
    func testFakeFoldFlagIgnoredInRelease() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FL_EXPECT_RELEASE"] == "1", "Release-only check")
        let (plain, _) = foldApp([])
        let keyboard0 = plain.otherElements["apple1-keyboard"].frame
        let power0 = plain.buttons["power"].frame
        plain.terminate()
        let (app, screen) = foldApp(["--fake-fold", "tabletop"])
        XCTAssertFalse(app.descendants(matching: .any)["fold-hinge"].exists, "no hinge band in Release")
        let keyboard1 = app.otherElements["apple1-keyboard"].frame
        XCTAssertEqual(keyboard1.minY, keyboard0.minY, accuracy: 1, "same layout with and without the flag: \(keyboard1) vs \(keyboard0)")
        XCTAssertEqual(keyboard1.height, keyboard0.height, accuracy: 1)
        XCTAssertEqual(app.buttons["power"].frame.minY, power0.minY, accuracy: 1)
        typeDumpOnCaps(app, screen)
    }

    // MARK: Cassettes

    /// Every bundled tape, in the Mac's chooser order.
    private static let tapeNames = [
        "15 Puzzle", "Mandelbrot 65", "Microchess"]

    @MainActor
    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The repository's own Integer BASIC file stands in for a tape a person
    /// has: the simulator's app can read it, and it is not in the app.
    private static let ownBASIC = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/Apple1Software/Resources/ROMs/apple1basic.bin").path

    private func tapeFile(_ name: String, _ text: String) throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }

    /// Polls the screen text until `check` holds or the timeout passes.
    @MainActor
    @discardableResult
    private func waitForScreen(_ screen: XCUIElement, timeout: TimeInterval,
                               _ check: @escaping (String) -> Bool) -> Bool {
        let ok = NSPredicate { _, _ in check((screen.value as? String) ?? "") }
        return XCTWaiter().wait(for: [expectation(for: ok, evaluatedWith: nil)], timeout: timeout) == .completed
    }

    /// The screen's lines after the last line containing `marker`, trimmed.
    private func lines(after marker: String, in text: String) -> [String] {
        let all = text.components(separatedBy: "\n")
        guard let i = all.lastIndex(where: { $0.contains(marker) }) else { return [] }
        return all[(i + 1)...].map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// A person's own BASIC tape loads, fills the slot and stays there for the
    /// next launch, and a program that fits both BASICs asks for one.
    @MainActor
    func testOwnBASICTapeStaysAndAProgramAsks() throws {
        let program = try tapeFile("HELLO.txt", "10 PRINT \"FROM MY FILE\"\n20 END\n")
        let (first, _) = foldApp(["--open-tape", Self.ownBASIC, "--open-tape", program])
        let alert = first.alerts["Which BASIC?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 60))
        shoot("own-tape-which-basic-\(device)")
        alert.buttons["Integer BASIC"].tap()
        let firstScreen = screenElement(first)
        XCTAssertTrue(waitForScreen(firstScreen, timeout: 60) { self.lines(after: "RUN", in: $0).contains("FROM MY FILE") },
                      "screen:\n\((firstScreen.value as? String) ?? "")")
        first.terminate()

        let app = makeApp(resetDefaults: false)
        app.launch()
        XCTAssertTrue(app.buttons["tapes"].waitForExistence(timeout: 20))
        app.buttons["tapes"].tap()
        let own = app.buttons["basic-integer"]
        XCTAssertTrue(own.waitForExistence(timeout: 5), "the slot keeps the tape")
        shoot("basic-slot-filled-\(device)")
        own.tap()
        XCTAssertTrue(waitForScreen(screenElement(app), timeout: 40) { $0.contains("E000R") && $0.contains(">") })
        app.buttons["tapes"].tap()
        XCTAssertTrue(app.buttons["basic-integer-remove"].waitForExistence(timeout: 5))
        app.buttons["basic-integer-remove"].tap()
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(app.buttons["basic-integer-add"].waitForExistence(timeout: 5), "the slot is empty again")
    }

    /// Microsoft BASIC comes with the app: from the library to an answer,
    /// typed on the on-screen keys.
    @MainActor
    func testMicrosoftBASICRuns() throws {
        let (app, screen) = foldApp([])
        app.buttons["tapes"].tap()
        XCTAssertTrue(app.buttons["basic-integer-add"].waitForExistence(timeout: 5))
        shoot("basic-section-\(device)")
        app.buttons["basic-microsoft"].tap()
        XCTAssertTrue(waitForScreen(screen, timeout: 40) { $0.contains("BYTES FREE") && $0.contains("OK") },
                      "screen:\n\((screen.value as? String) ?? "")")
        for label in ["P", "R", "I", "N", "T", "7", "Slash", "2", "Return"] {
            let key = app.buttons[label]
            XCTAssertTrue(key.waitForExistence(timeout: 5), "key \(label)")
            key.tap()
        }
        XCTAssertTrue(waitForScreen(screen, timeout: 20) { self.lines(after: "PRINT7/2", in: $0).contains("3.5") },
                      "screen:\n\((screen.value as? String) ?? "")")
        shoot("microsoft-basic-\(device)")
    }

    /// A plain program needs nothing added; one for Integer BASIC says so.
    @MainActor
    func testTypedProgramWithoutOwnBASIC() throws {
        let plain = try tapeFile("HELLO.txt", "10 PRINT \"FROM MY FILE\"\n20 END\n")
        let integer = try tapeFile("DICE.txt", "10 PRINT RND(6)+1\n20 END\n")
        let (app, screen) = foldApp(["--open-tape", plain, "--open-tape", integer])
        let alert = app.alerts["Which BASIC?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 60))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS 'DICE.txt' AND label CONTAINS 'Integer BASIC'")).firstMatch.exists)
        shoot("own-tape-needs-basic-\(device)")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(waitForScreen(screen, timeout: 30) { self.lines(after: "RUN", in: $0).contains("FROM MY FILE") },
                      "screen:\n\((screen.value as? String) ?? "")")
    }

    /// A tape file opened from outside the app (Files, the share sheet) plays,
    /// also with the library open.
    @MainActor
    func testTapeFileOpenedFromOutsidePlays() throws {
        let program = try tapeFile("BANG.txt", "0300: A9 A1 20 EF FF 4C 00 03\n300R\n")
        let (app, screen) = foldApp([])
        app.buttons["tapes"].tap()
        XCTAssertTrue(app.buttons["load-own-tape"].waitForExistence(timeout: 5))
        app.open(URL(fileURLWithPath: program))
        XCTAssertTrue(waitForScreen(screen, timeout: 40) { $0.contains("!!!!!!!!") },
                      "screen:\n\((screen.value as? String) ?? "")")
        XCTAssertFalse(app.buttons["load-own-tape"].exists, "the library closed")
    }

    /// The library's button opens the system's file picker, and leaving that
    /// comes back to the library.
    @MainActor
    func testOwnTapeButtonOpensFiles() throws {
        let (app, _) = foldApp([])
        app.buttons["tapes"].tap()
        let load = app.buttons["load-own-tape"]
        XCTAssertTrue(load.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["own-tape-note"].label.contains("the right to use"))
        load.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 15), "the file picker")
        sleep(2)
        shoot("own-tape-picker-\(device)")
        cancel.tap()
        XCTAssertTrue(load.waitForExistence(timeout: 5))
    }


    /// Where the deck stands on the bench its door opens the library;
    /// elsewhere TAPES does. The deck keeps the tape.
    @MainActor
    func testTapeFromTheDeckRuns() throws {
        let (app, screen) = sidewaysOnIPad()
        defer { XCUIDevice.shared.orientation = .portrait }
        let door = app.buttons["bench-deck"]
        XCTAssertTrue(app.buttons["tapes"].waitForExistence(timeout: 5), "TAPES key")
        shoot("deck-empty-\(device)")
        if door.exists {
            let window = app.windows.firstMatch.frame
            for part in [door, app.buttons["bench-deck-EJECT"]] {
                XCTAssertTrue(window.contains(part.frame), "\(part.identifier) \(part.frame) inside \(window)")
            }
        }
        (door.exists ? door : app.buttons["tapes"]).tap()
        let chess = app.buttons["tape-Microchess"]
        XCTAssertTrue(chess.waitForExistence(timeout: 5), "tape library")
        chess.tap()
        sleep(1)
        shoot("deck-loading-\(device)")
        XCTAssertTrue(waitForScreen(screen, timeout: 30) { $0.contains("300R") && !self.lines(after: "300R", in: $0).joined().isEmpty },
                      "screen:\n\((screen.value as? String) ?? "")")
        if door.exists { XCTAssertTrue(door.label.contains("Microchess"), "the deck keeps the tape: \(door.label)") }
        sleep(4) // the tube draws at the Apple-1's own pace
        shoot("deck-microchess-\(device)")
    }


    /// The TAPES sheet lists the included tapes, and tapping one loads it
    /// through the deck and runs it.
    @MainActor
    func testTapeSheetListsAndLoadsATape() throws {
        let (app, screen) = foldApp([])
        let tapes = app.buttons["tapes"]
        XCTAssertTrue(tapes.waitForExistence(timeout: 5), "TAPES button")
        tapes.tap()
        XCTAssertTrue(app.buttons["tape-Microchess"].waitForExistence(timeout: 5), "tape sheet")
        XCTAssertEqual(app.staticTexts["deck-tape"].label, "NO CASSETTE")
        // to the large detent: drag the sheet by its title bar (a swipe over
        // the rows could land as a tap and load a tape)
        app.navigationBars["Cassettes"].swipeUp()
        sleep(1)
        shoot("parity2-tape-sheet")
        // every bundled tape has a row, in order, and nothing else
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tape-'"))
        XCTAssertEqual(rows.count, Self.tapeNames.count, "tape rows")
        var lastY = -CGFloat.infinity
        for name in Self.tapeNames {
            let row = app.buttons["tape-\(name)"]
            XCTAssertTrue(row.exists, "row for \(name)")
            XCTAssertGreaterThan(row.frame.minY, lastY, "\(name) after the previous tape")
            lastY = row.frame.minY
        }
        XCTAssertEqual(app.staticTexts["deck-tape"].label, "NO CASSETTE", "listing loaded nothing")
        app.buttons["tapes-done"].tap()
        let closed = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: closed, evaluatedWith: app.staticTexts["deck-tape"])], timeout: 5)

        // reopen (a tap during the dismissal animation is dropped, so retry)
        let puzzle = app.buttons["tape-15 Puzzle"]
        for _ in 0..<3 where !puzzle.exists {
            sleep(1)
            tapes.tap()
            _ = puzzle.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(puzzle.exists, "15 Puzzle row after reopening the sheet")
        puzzle.tap() // XCUITest scrolls it into view first
        let toast = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'LOADING 15 PUZZLE'")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "the load toast on the monitor")
        shoot("parity2-tape-loading")
        let ran = waitForScreen(screen, timeout: 60) { $0.contains("300R") && !self.lines(after: "300R", in: $0).joined().isEmpty }
        XCTAssertTrue(ran, "15 Puzzle did not run; screen:\n\((screen.value as? String) ?? "")")
        shoot("parity2-tape-running")
        // the deck remembers the tape, as on the Mac
        tapes.tap()
        let deck = app.staticTexts["deck-tape"]
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertEqual(deck.label, "IN DECK: 15 PUZZLE")
        XCTAssertTrue(app.buttons["deck-EJECT"].isEnabled)
        app.buttons["deck-EJECT"].tap()
        let ejected = NSPredicate(format: "label == %@", "NO CASSETTE")
        wait(for: [expectation(for: ejected, evaluatedWith: deck)], timeout: 5)
        app.buttons["tapes-done"].tap()
    }


    // MARK: Round 3: welcome, guided tour, settings, paste

    @MainActor private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone" }

    @MainActor
    private func screenElement(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["apple1-screen"]
    }

    /// Flip a Form switch by tapping the switch itself (a tap on the middle
    /// of the row lands on the label, which does not toggle it).
    @MainActor
    private func flip(_ app: XCUIApplication, _ id: String) {
        let sw = app.switches[id]
        XCTAssertTrue(sw.waitForExistence(timeout: 5), "switch \(id)")
        let before = sw.value as? String
        sw.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let changed = NSPredicate(format: "value != %@", before ?? "")
        wait(for: [expectation(for: changed, evaluatedWith: sw)], timeout: 5)
    }

    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        let gear = app.buttons["settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 10), "settings button")
        gear.tap()
        XCTAssertTrue(app.buttons["settings-done"].waitForExistence(timeout: 5), "settings sheet")
    }

    /// Swipe the list, not the middle of the screen: on a half-open Duo the
    /// sheet sits on one side of the hinge.
    @MainActor
    private func swipeUpSettings(_ app: XCUIApplication) {
        app.collectionViews.firstMatch.swipeUp()
    }

    /// A fresh install shows the welcome card over a dark, unpowered tube;
    /// "Switch it on" powers the machine and closes it; the next launch goes
    /// straight to the powered bench (the card is shown once).
    @MainActor
    func testWelcomeOnFirstLaunchAndDismissPersists() throws {
        let app = makeApp(resetDefaults: true, skipWelcome: false)
        app.launch()
        let card = app.descendants(matching: .any)["welcome-card"]
        XCTAssertTrue(card.waitForExistence(timeout: 20), "welcome card on a fresh install")
        XCTAssertTrue(app.staticTexts["It's 1976."].exists)
        let power = app.buttons["welcome-power"]
        sleep(1) // the card's fade-in
        // Hittable means the accessibility hit test at the button's centre
        // finds the button. Before the card was made modal it found the
        // keyboard pager underneath (VoiceOver touch would have read a key).
        XCTAssertTrue(power.isHittable, "Switch it on is hittable")
        XCTAssertTrue(app.buttons["welcome-tour"].isHittable, "Take the tour is hittable")
        XCTAssertFalse(app.buttons["Real photos"].exists, "no gallery on iOS")
        let screen = screenElement(app)
        XCTAssertTrue(screen.label.contains("no power"), "tube label: \(screen.label)")
        shoot("parity3-welcome-\(device)")
        power.tap()
        let gone = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: gone, evaluatedWith: card)], timeout: 5)
        let booted = NSPredicate(format: "value CONTAINS %@", "\\")
        wait(for: [expectation(for: booted, evaluatedWith: screen)], timeout: 20)

        app.terminate()
        let again = makeApp(resetDefaults: false, skipWelcome: false)
        again.launch()
        let screen2 = screenElement(again)
        XCTAssertTrue(screen2.waitForExistence(timeout: 20))
        wait(for: [expectation(for: booted, evaluatedWith: screen2)], timeout: 20)
        XCTAssertFalse(again.descendants(matching: .any)["welcome-card"].exists, "welcome shown only once")
        // and it comes back from Settings
        openSettings(again)
        let reopen = again.buttons["setting-welcome"]
        for _ in 0..<5 where !(reopen.exists && reopen.isHittable) { again.swipeUp() }
        reopen.tap()
        XCTAssertTrue(again.descendants(matching: .any)["welcome-card"].waitForExistence(timeout: 5),
                      "welcome reopened from Settings")
        again.buttons["welcome-power"].tap()
        wait(for: [expectation(for: gone, evaluatedWith: again.descendants(matching: .any)["welcome-card"])],
             timeout: 5)
    }

    /// "Take the tour" runs the iOS Operate It track: walk every step with
    /// "Show me" and "Next". No step needs BASIC, which isn't in the app.
    @MainActor
    func testTourRunsWithoutBASIC() throws {
        let app = makeApp(resetDefaults: true, skipWelcome: false)
        app.launch()
        XCTAssertTrue(app.buttons["welcome-tour"].waitForExistence(timeout: 20), "welcome card")
        app.buttons["welcome-tour"].tap()
        let panel = app.descendants(matching: .any)["tutorial-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "tour panel")
        let title = app.staticTexts["tutorial-title"]
        XCTAssertEqual(title.label, "It's 1976.")
        XCTAssertTrue(screenElement(app).label.contains("no power"), "the tour starts with the power out")
        sleep(1)
        shoot("parity3-tour-step1-\(device)")

        var titles: [String] = []
        let next = app.buttons["tutorial-next"]
        let enabled = NSPredicate(format: "isEnabled == true")
        for _ in 0..<20 {
            guard panel.exists, title.exists else { break }
            let t = title.label
            titles.append(t)
            let body = app.staticTexts["tutorial-body"].label
            XCTAssertFalse((t + " " + body).uppercased().contains("BASIC"), "step \(t) mentions BASIC")
            let showMe = app.buttons["tutorial-show-me"]
            if showMe.exists { showMe.tap() }
            wait(for: [expectation(for: enabled, evaluatedWith: next)], timeout: 30)
            if t == "Read the machine's mind" {
                _ = waitForScreen(screenElement(app), timeout: 10) { $0.contains("FF00: D8") }
                sleep(1)
                shoot("parity3-tour-dump-\(device)")
            }
            next.tap()
            // wait for the next step (or the end of the tour)
            let moved = NSPredicate { _, _ in !title.exists || title.label != t }
            wait(for: [expectation(for: moved, evaluatedWith: nil)], timeout: 5)
        }
        XCTAssertEqual(titles.count, 10, "steps: \(titles)")
        XCTAssertEqual(titles.first, "It's 1976.")
        XCTAssertEqual(titles.last, "That's the machine that started Apple")
        XCTAssertFalse(panel.exists, "Done ends the tour")
    }

    /// A phone on its side: the welcome card scrolls if it must, and the tour
    /// card sits under the monitor, clear of the tube and the keyboard.
    @MainActor
    func testWelcomeAndTourInLandscape() throws {
        let app = makeApp(resetDefaults: true, skipWelcome: false)
        app.launchArguments += ["--landscape"]
        app.launch()
        let tour = app.buttons["welcome-tour"]
        XCTAssertTrue(tour.waitForExistence(timeout: 20), "welcome card")
        sleep(2) // the rotation
        shoot("parity3-welcome-landscape-\(device)")
        for _ in 0..<3 where !tour.isHittable { app.swipeUp() }
        XCTAssertTrue(tour.isHittable, "Take the tour reachable in landscape")
        tour.tap()
        let panel = app.descendants(matching: .any)["tutorial-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "tour panel")
        sleep(1)
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.contains(panel.frame), "panel \(panel.frame) inside \(window)")
        XCTAssertFalse(panel.frame.intersects(screenElement(app).frame), "panel clear of the tube")
        XCTAssertFalse(panel.frame.intersects(app.buttons["Return"].frame), "panel clear of the keyboard")
        XCTAssertTrue(app.buttons["tutorial-next"].isHittable, "Next is hittable")
        shoot("parity3-tour-landscape-\(device)")
        app.buttons["tutorial-end"].tap()
        let gone = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: gone, evaluatedWith: panel)], timeout: 5)
    }

    /// A real rotation (XCUIDevice, no launch hook): the welcome card appears
    /// in a landscape window, and Take the tour is reachable.
    @MainActor
    func testWelcomeAfterRealRotationToLandscape() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = makeApp(resetDefaults: true, skipWelcome: false)
        app.launch()
        let tour = app.buttons["welcome-tour"]
        XCTAssertTrue(tour.waitForExistence(timeout: 20), "welcome card")
        sleep(2) // the rotation
        try skipIfOuterScreenStaysUpright(app)
        let w = app.windows.firstMatch.frame
        XCTAssertGreaterThan(w.width, w.height, "window is landscape: \(w)")
        shoot("parity5-welcome-landscape-real-\(device)")
        for _ in 0..<3 where !tour.isHittable { app.swipeUp() }
        XCTAssertTrue(tour.isHittable, "Take the tour reachable in landscape")
    }

    /// The settings sheet's switches survive a relaunch, and take effect:
    /// Power On at Launch off leaves the tube dark, Turbo shows the badge.
    @MainActor
    func testSettingsPersistAcrossRelaunch() throws {
        let app = makeApp()
        app.launch()
        openSettings(app)
        sleep(1)
        shoot("parity3-settings-\(device)")
        for id in ["setting-sound", "setting-crt", "setting-lighting", "setting-power-on-launch"] {
            XCTAssertEqual(app.switches[id].value as? String, "1", "\(id) defaults on")
            flip(app, id)
            XCTAssertEqual(app.switches[id].value as? String, "0", "\(id) now off")
        }
        XCTAssertFalse(app.switches["setting-key-clicks"].isEnabled, "Key Clicks greys out with Sound off")
        let speed = app.buttons["setting-speed"]
        XCTAssertTrue(speed.exists, "CPU Speed picker")
        speed.tap()
        let turbo = app.buttons["Turbo ×10"]
        XCTAssertTrue(turbo.waitForExistence(timeout: 5), "speed menu")
        turbo.tap()
        // the Mac-only tours are listed at the bottom, not runnable
        let mac = app.staticTexts["The Software Story"]
        for _ in 0..<4 where !(mac.exists && mac.isHittable) { swipeUpSettings(app) }
        XCTAssertTrue(app.staticTexts["Under the Hood"].exists)
        XCTAssertTrue(mac.exists)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'On the Mac'")).count, 2)
        XCTAssertTrue(app.buttons["setting-tour-operate"].exists, "Operate It runs here")
        app.buttons["settings-done"].tap()
        sleep(1)
        shoot("parity3-settings-applied-\(device)")   // TURBO ×10 badge, CRT effects off

        app.terminate()
        let again = makeApp(resetDefaults: false)
        again.launch()
        let screen = screenElement(again)
        XCTAssertTrue(screen.waitForExistence(timeout: 20))
        sleep(2)
        XCTAssertTrue(screen.label.contains("no power"), "Power On at Launch off: \(screen.label)")
        openSettings(again)
        for id in ["setting-sound", "setting-crt", "setting-lighting", "setting-power-on-launch"] {
            XCTAssertEqual(again.switches[id].value as? String, "0", "\(id) kept off after relaunch")
        }
        let kept = again.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Turbo ×10' OR value CONTAINS 'Turbo ×10'")).firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 5), "speed kept")
        XCTAssertFalse(again.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Authentic' OR value CONTAINS 'Authentic'")).firstMatch.exists,
                       "speed no longer Authentic")
        again.buttons["settings-done"].tap()
        again.terminate()
        // leave a fresh install behind for the other tests
        let clean = makeApp()
        clean.launch()
        XCTAssertTrue(screenElement(clean).waitForExistence(timeout: 20))
        clean.terminate()
    }

    /// Settings > Paste into Apple-1 (the system Paste button) types the
    /// clipboard into the tube, as the Mac's Cmd-V does.
    @MainActor
    func testPasteButtonTypesIntoTheTube() throws {
        let (app, screen) = bootedApp()
        UIPasteboard.general.string = "ff00.ff0f\n"
        openSettings(app)
        var paste = app.buttons["setting-paste"]
        // the Duo's outer screen is short, and a Form builds a row only near view
        for _ in 0..<3 where !(paste.exists && paste.isHittable) && !app.buttons["Paste"].exists { swipeUpSettings(app) }
        if !paste.exists { paste = app.buttons["Paste"] }
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "paste button")
        paste.tap()
        let typed = waitForScreen(screen, timeout: 20) { $0.contains("FF00: D8 58 A0 7F") }
        XCTAssertTrue(typed, "paste result; screen:\n\((screen.value as? String) ?? "")")
        sleep(1)
        shoot("parity3-paste-\(device)")
    }

    /// Command-V on a hardware keyboard pastes too.
    @MainActor
    func testHardwareCommandVPastes() throws {
        let (app, screen) = bootedApp()
        UIPasteboard.general.string = "FF10.FF13\n"
        // UIKit can miss a command key pressed just after launch (its menu is
        // built on the first one), so a second press is allowed.
        app.typeKey("v", modifierFlags: .command)
        var typed = waitForScreen(screen, timeout: 5) { $0.contains("FF10:") }
        if !typed {
            app.typeKey("v", modifierFlags: .command)
            typed = waitForScreen(screen, timeout: 20) { $0.contains("FF10:") }
        }
        XCTAssertTrue(typed, "Cmd-V; screen:\n\((screen.value as? String) ?? "")")
    }
}
