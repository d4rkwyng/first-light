import SwiftUI
import Apple1Core

/// The whole iOS GUI: the Mac's bench scene (wood workbench, the Sanyo monitor
/// with working BRIGHT / CONTR / V-HOLD knobs and its switch-off collapse, the
/// CRT tube), the on-screen keyboard, the board with its parts shelf, and
/// a hardware-key capture layer over the tube. The scene views are the Mac's own
/// sources (Workbench.swift, MonitorView.swift).
///
/// Layout is decided by the window's size, not by device, inside the safe area:
///   - big and on its side (an iPad, an open iPhone Duo): the Mac's bench, with
///     shelf, board and keyboard on the left and the monitor on the right;
///   - big and upright: monitor on top, keyboard or board under it;
///   - a phone: the same upright, or side by side on its side.
/// Where keyboard and board share a place, a switch flips them. The button at
/// the end of the parts shelf gives the board the whole window.
///
/// Foldables (iOS 27.1+, see FoldLayout.swift): closed is a phone and open is a
/// big window, as above. Half-open, nothing interactive goes in the band the
/// system reserves at the hinge. With the hinge level (a tiny laptop) the
/// monitor stands on the upper half and the keyboard or board lies on the
/// lower one; with it upright (a book) the bench's halves part around it.
/// The cassette library then opens on the keyboard's half, not as a sheet.
///
/// Power mirrors the Mac app and uses the same `MachineController` API:
///   POWER   `controller.toggle(.power)`: the power-supply plug. Off: the
///           machine is dead and the tube shows its dark "NO POWER" glass; on:
///           `connect(.power)` re-seeds RAM and resets, so the Woz Monitor's
///           backslash prompt comes back after the tube warms up.
///   MONITOR `controller.monitorOn.toggle()`: the Sanyo's own switch. Off: the
///           glass goes dark (the machine keeps running behind it); on: the
///           tube re-warms and shows what the machine did meanwhile.
/// SCREEN sets `controller.fullScreenDisplay` (the Mac's full-screen
/// display flag). It hides the on-screen keyboard and controls; input then
/// comes from a hardware keyboard (HardwareKeyCapture). To leave it:
///   - tap the screen to reveal the small "KEYBOARD" button (it fades again
///     after a few seconds, and stays up while VoiceOver is running), then
///     tap that button;
///   - or tap the screen with two fingers at once;
///   - or press Escape twice quickly on a hardware keyboard (the same
///     shared `MachineController.handle` rule the Mac uses).
struct IOSRootView: View {
    let controller: MachineController
    #if DEBUG
    @ViewState private var showKeyboard = !CommandLine.arguments.contains("--no-keyboard")
    @ViewState private var page = CommandLine.arguments.contains("--board-page") ? 1 : 0
    #else
    @ViewState private var showKeyboard = true
    @ViewState private var page = 0   // the keyboard is the default page
    #endif
    /// The board has the whole window (the button at the end of the shelf).
    @ViewState private var boardFull = false
    /// The board is on the bench beside the monitor and keyboard (big windows
    /// on their side); off, those two get its room. Elsewhere the
    /// Keyboard/Board switch already puts it away.
    @ViewState private var showBoard = true
    /// Screen-only mode: the exit button is showing (it fades after a moment).
    @ViewState private var exitButtonShown = true
    @ViewState private var exitRevealToken = 0
    @ViewState private var showCredits = false
    /// The cassette sheet (SoftwareSheet).
    @ViewState private var showTapes = false
    /// A tape file opened from Files or the share sheet before the bench was
    /// set up (a cold launch); it loads as soon as it is.
    @ViewState private var waitingTape: URL?
    @ViewState private var benchReady = false
    @ViewState private var fold = FoldState()
    /// A part being carried from the shelf to the board (PartsShelf).
    @ViewState private var partDrag = PartDrag()
    @ViewState private var showSettings = false
    /// The welcome card (Welcome.swift's WelcomeContent): shown once, on the
    /// first launch (the Mac's `tourOffered` key), and again from Settings.
    @ViewState private var showWelcome = false

    var body: some View {
        ZStack {
            if controller.fullScreenDisplay {
                Color.black.ignoresSafeArea()
            } else {
                WorkbenchBackground()   // the Mac's wood bench, fills the window
            }
            if controller.fullScreenDisplay {
                screenOnly
            } else {
                GeometryReader { geo in
                    let band = fold.hingeBand(in: geo.frame(in: .global))
                    if boardFull {
                        boardOnly(geo.size, band: band)
                    } else if !showBoard, band == nil, Self.isDesk(geo.size) {
                        deskWithoutBoard(geo.size)
                    } else if Self.isDesk(geo.size), band.map({ $0.height > $0.width }) ?? true {
                        desk(geo.size, band: band)
                    } else if let band {
                        foldSplit(geo.size, band: band)
                    } else if showKeyboard && Self.isOpenUpright(geo.size) {
                        // as when half-closed, so folding it barely moves anything
                        foldSplit(geo.size, band: CGRect(x: 0, y: geo.size.height / 2 - 7,
                                                         width: geo.size.width, height: 14), isHinge: false)
                    } else if showKeyboard && Self.isBench(geo.size) {
                        bench(geo.size)
                    } else if geo.size.height > geo.size.width {
                        clamshell(geo.size)
                    } else {
                        sideBySide(geo.size)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                // While the welcome card is up, the bench is hidden from
                // accessibility (with IOSWelcome's .isModal). Without it the
                // accessibility hit test at the card's buttons found the
                // keyboard pager underneath (its pages are UIKit-hosted):
                // isModal alone did not stop that. Scoped to the bench, so
                // screen-only mode's subtree is untouched.
                .accessibilityHidden(showWelcome)
            }
        }
        .overlay { PartDragGhost(drag: partDrag) }
        .overlay(alignment: .bottom) { TypingHint(controller: controller) }
        .background { FoldProbe(state: fold).ignoresSafeArea() }
        #if DEBUG
        .overlay(alignment: .center) {
            if CommandLine.arguments.contains("--fold-debug") {
                Text("posture=\(fold.posture.rawValue) angle=\(String(format: "%.2f", fold.angle)) division=\(fold.divisions.map { NSCoder.string(for: $0) }.joined(separator: ";")) occlusion=\(fold.occlusions.map { NSCoder.string(for: $0) }.joined(separator: ";")) probe=\(NSCoder.string(for: fold.probeFrame)) insets=\(fold.windowInsets)")
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(.yellow)
                    .padding(4).background(.black.opacity(0.7)).allowsHitTesting(false)
                    .accessibilityIdentifier("fold-debug")
            }
        }
        #endif
        .onChange(of: controller.fullScreenDisplay) { _, on in
            if on { revealExitButton() }
        }
        .sheet(isPresented: $showCredits) { CreditsView() }
        .sheet(isPresented: Binding(get: { showTapes && !hinged },
                                    // folding the device swaps the sheet for the half, still open
                                    set: { if $0 || !hinged { showTapes = $0 } })) {
            SoftwareSheet(controller: controller, dismiss: { showTapes = false })
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
        .onOpenURL { url in
            guard url.isFileURL else { return }
            if benchReady { openTape(url) } else { waitingTape = url }
        }
        // the open library shows its own (a covered view can't present one)
        .tapeAlert(controller, when: !showTapes)
        .sheet(isPresented: $showSettings) {
            SettingsSheet(controller: controller,
                          dismiss: { showSettings = false },
                          showWelcome: { showSettings = false; showWelcome = true },
                          startTour: { showSettings = false; startTour() })
                .presentationDetents([.large])
        }
        .overlay {
            if showWelcome {
                IOSWelcome(
                    powerUp: {
                        showWelcome = false
                        controller.connectEverything()
                    },
                    takeTour: {
                        showWelcome = false
                        startTour()
                    })
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: showWelcome)
        .animation(.easeInOut(duration: 0.25), value: tapesOnHalf)
        .task {
            #if DEBUG
            for (flag, mask) in [("--landscape", UIInterfaceOrientationMask.landscape),
                                 ("--portrait", UIInterfaceOrientationMask.portrait)]
            where CommandLine.arguments.contains(flag) {
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
                }
            }
            #endif
            // The settings sheet's saved switches (sound, speed, effects).
            BenchSettings.apply(BenchSettings.load(), to: controller)
            controller.keepOwnBASIC(in: FirstLightiOSApp.ownBASICFile)
            // The bench is assembled on iOS (no shelf). The power supply goes
            // in at launch unless this is the first launch, where the welcome
            // card's "Switch it on" is the power switch (the Mac's cold open),
            // or the owner turned off Power On at Launch (the Mac's key).
            let firstLaunch = !BenchSettings.tourOffered()
            controller.placeAll()
            for p in Peripheral.allCases where p != .power { controller.connect(p) }
            if firstLaunch {
                UserDefaults.standard.set(true, forKey: BenchSettings.Key.tourOffered)
                showWelcome = true
            } else if BenchSettings.powerOnAtLaunch() {
                controller.connect(.power)
            }
            controller.start()
            benchReady = true
            if let tape = waitingTape { waitingTape = nil; openTape(tape) }
            #if DEBUG
            // --open-tape FILE, any number of times: as opened from Files
            for (flag, path) in zip(CommandLine.arguments, CommandLine.arguments.dropFirst()) where flag == "--open-tape" {
                openTape(URL(fileURLWithPath: path))
                repeat { try? await Task.sleep(for: .seconds(2)) } while controller.tapeBusy
            }
            if CommandLine.arguments.contains("--credits") { showCredits = true }
            if CommandLine.arguments.contains("--power-off") { controller.disconnect(.power) }
            if CommandLine.arguments.contains("--screen-only") { controller.fullScreenDisplay = true }
            if let i = CommandLine.arguments.firstIndex(of: "--type"),
               i + 1 < CommandLine.arguments.count {
                try? await Task.sleep(for: .seconds(2))
                controller.autoType(CommandLine.arguments[i + 1])
            }
            #endif
        }
    }

    /// Taller than wide: screen on top, keyboard docked below. The tube takes
    /// only the height its aspect needs at this width (no dead band above it);
    /// everything left over goes to the keyboard pager, so the keys grow
    /// taller (see `KeyboardMetrics.fit`) rather than the screen growing
    /// black margins. The tube never takes more than the window minus 300 pt.
    private func clamshell(_ size: CGSize) -> some View {
        VStack(spacing: 8) {
            if showKeyboard {
                // a running tour takes its card's height from the monitor, so
                // the keyboard keeps the room it needs for the typing steps
                let box = CGSize(width: size.width,
                                 height: max(0, size.height - 300 - (touring ? Self.tourPanelHeight + 8 : 0)))
                monitor(alignment: .bottom)
                    .frame(maxWidth: .infinity)
                    .frame(height: MonitorFit.best(in: box).size.height)
                tourPanel(height: Self.tourPanelHeight)
                VStack(spacing: 6) {
                    pager().frame(maxHeight: .infinity)
                    controlBar
                }
            } else {
                monitor(alignment: .bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                tourPanel(height: Self.tourPanelHeight)
                controlBar
            }
        }
    }

    /// True while a guided tour runs (TutorialPanel is on screen).
    private var touring: Bool { controller.tutorialStep != nil }

    /// Height of the tour card on every iOS layout: fixed, so the keyboard
    /// does not move between steps; longer step text scrolls in the card.
    private static let tourPanelHeight: CGFloat = 170

    /// The guided-tour card (the Mac's TutorialPanel, compact) at a fixed
    /// height, or nothing when no tour runs.
    @ViewBuilder private func tourPanel(height: CGFloat) -> some View {
        if touring {
            TutorialPanel(controller: controller, compact: true)
                .frame(height: height)
                .transition(.opacity)
        }
    }

    /// A tape file from Files or the share sheet: put everything else away so
    /// the monitor is in view, and play it. The power comes on by itself.
    private func openTape(_ url: URL) {
        showWelcome = false
        showTapes = false
        showCredits = false
        showSettings = false
        controller.insertCustom(url: url)
    }

    /// Start the iOS "Operate It" track (Tutorial.phoneSteps): keyboard page
    /// up, out of screen-only mode, so every step's control is on screen.
    private func startTour() {
        controller.fullScreenDisplay = false
        boardFull = false
        showBoard = true
        showKeyboard = true
        page = 0
        controller.startTutorial(custom: Tutorial.phoneTracks[0].track)
    }

    /// A hinge band cuts the window (half-open tabletop, or an active reserved
    /// region while flat): nothing interactive may touch the band. A horizontal
    /// band (the laptop posture) puts the screen above it and the keyboard
    /// pager with the control bar below; a vertical band (book posture) puts
    /// the screen on the left and the keyboard on the right. `band` is in this
    /// container's coordinates and is exactly the area left empty.
    /// `isHinge` is false when the band is only a gap, with no hinge reported.
    private func foldSplit(_ size: CGSize, band: CGRect, isHinge: Bool = true) -> some View {
        let bandView = Color.clear
            #if DEBUG
            .accessibilityElement()
            .accessibilityIdentifier(isHinge ? "fold-hinge" : "desk-gap")
            #endif
        return Group {
            if band.width >= band.height {
                let top = min(max(band.minY, 0), size.height)
                let bottom = min(max(size.height - band.maxY, 0), size.height)
                VStack(spacing: 0) {
                    monitor(alignment: .bottom)
                        .frame(maxWidth: .infinity)
                        .frame(height: top)
                    bandView.frame(height: band.height)
                    orTapes(lowerHalf, isHinge).frame(height: bottom)
                }
            } else {
                let left = min(max(band.minX, 0), size.width)
                let right = min(max(size.width - band.maxX, 0), size.width)
                HStack(spacing: 0) {
                    monitor().frame(width: left)
                    bandView.frame(width: band.width)
                    orTapes(lowerHalf, isHinge).frame(width: right)
                }
            }
        }
    }

    /// The system reports a hinge band to keep clear.
    private var hinged: Bool { fold.hingeBand(in: fold.probeFrame) != nil }
    private var tapesOnHalf: Bool { showTapes && hinged }

    /// The half with the keyboard, or the cassette library in its place while
    /// that is open. A system sheet would lie across the hinge; here the
    /// monitor keeps its own half, where the tape is seen loading.
    /// The keyboard is taken out, not covered: its UIKit-hosted pages stay
    /// reachable by VoiceOver even under `accessibilityHidden`.
    private func orTapes(_ half: some View, _ isHinge: Bool) -> some View {
        ZStack {
            if isHinge && tapesOnHalf {
                SoftwareSheet(controller: controller, dismiss: { showTapes = false })
                    .environment(\.colorScheme, .dark)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.18)))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                half.transition(.opacity)
            }
        }
        .frame(maxHeight: .infinity)
    }

    /// The board and its shelf alone. With the hinge level (a tiny laptop) the
    /// board is as wide as the window and fits the lower half, so nothing is
    /// gained by crossing the hinge: the monitor stays above it. With the hinge
    /// upright (a book) the board does cross it, at twice the size.
    @ViewBuilder private func boardOnly(_ size: CGSize, band: CGRect?) -> some View {
        let board = BoardPageHost(controller: controller, drag: partDrag, full: true, toggleFull: { boardFull = false })
        if let band, band.width >= band.height {
            VStack(spacing: 0) {
                monitor(alignment: .bottom).frame(height: max(0, band.minY))
                Color.clear.frame(height: band.height)
                board.frame(maxHeight: .infinity)
            }
        } else {
            board
        }
    }

    /// Keyboard pager over the control bar (or the control bar alone when the
    /// keyboard is hidden): the half of a fold split that holds the controls.
    private var lowerHalf: some View {
        VStack(spacing: 6) {
            tourPanel(height: Self.tourPanelHeight)
            if showKeyboard { pager().frame(maxHeight: .infinity) } else { Spacer(minLength: 0) }
            controlBar
        }
    }

    /// A big window on its side (an iPad, or an open iPhone Duo): room for the
    /// Mac's bench, with everything out at once.
    private static func isDesk(_ size: CGSize) -> Bool { size.width > size.height && isBench(size) }

    /// Big and upright but narrower than any iPad: an open iPhone Duo held
    /// upright. The iPad's stack would shrink the monitor to fit the keys.
    private static func isOpenUpright(_ size: CGSize) -> Bool {
        isBench(size) && size.height > size.width && size.width < 700
    }

    /// The Mac's bench: shelf, board and keyboard on the left, the monitor and
    /// the control bar on the right. The halves are equal, and meet at the
    /// hinge band when there is one, so half-closing an open iPhone Duo only
    /// widens the gap in the middle; nothing changes sides.
    private func desk(_ size: CGSize, band: CGRect?) -> some View {
        let gap = band?.width ?? 14
        let left = band?.minX ?? (size.width - gap) / 2
        return HStack(spacing: 0) {
            orTapes(VStack(spacing: 10) {
                if showBoard {
                    BoardPageHost(controller: controller, drag: partDrag, toggleFull: { boardFull = true })
                        .frame(maxHeight: .infinity)
                } else if deckOnBench {
                    // half-open like a book, with the board put away
                    deck
                }
                if showKeyboard {
                    KeyboardPage(controller: controller)
                        .frame(height: min(Self.keyboardHeight(forWidth: left), size.height * (showBoard ? 0.42 : 0.6)))
                }
            }, band != nil)
            .frame(width: left)
            Color.clear.frame(width: gap)
                #if DEBUG
                .accessibilityElement()
                .accessibilityIdentifier(band == nil ? "desk-gap" : "fold-hinge")
                #endif
            VStack(spacing: 10) {
                monitor().frame(maxHeight: .infinity)
                if deckOnBench && showBoard { deck }
                tourPanel(height: Self.tourPanelHeight)
                controlBar(boardKey: true)
            }
            .frame(width: max(0, size.width - left - gap))
        }
    }

    /// The desk with the board put away and no hinge in the middle: the monitor
    /// with the controls beside it, and the keyboard in front, as wide as the
    /// window.
    private func deskWithoutBoard(_ size: CGSize) -> some View {
        let keys = showKeyboard ? min(Self.keyboardHeight(forWidth: size.width), size.height * 0.38) : 0
        let box = CGSize(width: max(0, size.width - Self.sidePanel - 14),
                         height: max(0, size.height - (showKeyboard ? keys + 10 : 0)))
        let fit = MonitorFit.best(in: box).size
        return VStack(spacing: 10) {
            HStack(spacing: 14) {
                monitor().frame(width: fit.width, height: fit.height)
                controlBar(boardKey: true).frame(width: Self.sidePanel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if showKeyboard { KeyboardPage(controller: controller).frame(height: keys) }
        }
    }

    /// The cassette deck stands on the bench where a big window has room for
    /// it (a tour's card takes that room). Elsewhere TAPES opens the library,
    /// which has the same deck on top.
    private var deckOnBench: Bool { !touring }

    private var deck: some View {
        BenchDeck(controller: controller, openLibrary: { showTapes = true })
            .frame(maxWidth: 560)
            .frame(height: BenchDeck.height)
    }

    /// Width of the control panel when it stands beside the monitor.
    private static let sidePanel: CGFloat = 112

    /// A big upright window (an iPad in portrait): the bench as one group, as
    /// on the Mac where the keyboard sits in front of the monitor. The monitor
    /// on top, the keyboard under it at the same width and its natural height
    /// (no stretched pager, no dead band), the control bar attached under the
    /// keyboard, and the whole group centered in the window. Phones (the
    /// shorter side under 600 pt) keep the clamshell and side-by-side layouts.
    private static func isBench(_ size: CGSize) -> Bool { min(size.width, size.height) >= 600 }

    /// Height of the Keyboard/Board switch's row under the page.
    private static let pageSwitch: CGFloat = 40
    /// Room for the one-row control bar and the two 10 pt gaps of the bench.
    private static let benchChrome: CGFloat = ControlPanel.rowHeight + 20

    /// The keyboard's own height at a width when height is free: the same fit
    /// KeyboardPage applies (`KeyboardMetrics.fit`).
    private static func keyboardHeight(forWidth width: CGFloat) -> CGFloat {
        KeyboardMetrics.fit(in: CGSize(width: width, height: 10_000)).y * KeyboardMetrics.designSize.height
    }

    private static func monitorHeight(forWidth width: CGFloat) -> CGFloat {
        MonitorFit.best(in: CGSize(width: width, height: 10_000)).size.height
    }

    /// `extra`: fixed-height rows stacked in the group besides the monitor,
    /// keyboard and bar (the tour card and its gap while a tour runs).
    private static func benchHeight(forWidth width: CGFloat, extra: CGFloat = 0) -> CGFloat {
        monitorHeight(forWidth: width) + keyboardHeight(forWidth: width) + pageSwitch + benchChrome + extra
    }

    /// The widest bench (monitor and keyboard share this width) whose stacked
    /// height fits the window.
    private static func benchWidth(in size: CGSize, extra: CGFloat = 0) -> CGFloat {
        var lo: CGFloat = 200, hi = size.width
        if benchHeight(forWidth: hi, extra: extra) <= size.height { return hi }
        for _ in 0..<30 {
            let mid = (lo + hi) / 2
            if benchHeight(forWidth: mid, extra: extra) <= size.height { lo = mid } else { hi = mid }
        }
        return lo
    }

    private func bench(_ size: CGSize) -> some View {
        let extra = (touring ? Self.tourPanelHeight + 10 : 0) + (deckOnBench ? BenchDeck.height + 10 : 0)
        let w = Self.benchWidth(in: size, extra: extra)
        return VStack(spacing: 10) {
            monitor()
                .frame(width: w, height: Self.monitorHeight(forWidth: w))
            if deckOnBench { deck.frame(width: w) }
            tourPanel(height: Self.tourPanelHeight)
                .frame(width: w)
            VStack(spacing: 0) {
                pager()
                    .frame(width: w, height: Self.keyboardHeight(forWidth: w) + Self.pageSwitch)
                controlBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Wider than tall: screen and keyboard side by side.
    private func sideBySide(_ size: CGSize) -> some View {
        HStack(spacing: 10) {
            // the tour card goes under the monitor, not over the keyboard,
            // so the keys stay full size for the typing steps
            VStack(spacing: 8) {
                monitor()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                // a phone on its side is short: a smaller card (its text
                // scrolls), so the monitor keeps a usable size
                tourPanel(height: min(Self.tourPanelHeight, size.height * 0.34))
            }
            if showKeyboard {
                VStack(spacing: 6) {
                    controlBar
                    pager()
                }
                .frame(width: min(max(size.width * 0.5, 380), 560))
            } else {
                controlBar.frame(width: Self.sidePanel)
            }
        }
    }

    /// Why the glass is dark, same precedence as the Mac's TubeView; nil = lit.
    private var darkGlassMessage: String? {
        if !controller.monitorOn { return "" }
        if !controller.connected.contains(.display) { return "NO MONITOR CONNECTED" }
        if !controller.powered { return "NO POWER" }
        if !controller.placed.contains(.video) { return "NO VIDEO SIGNAL" }
        return nil
    }

    /// The key-capture layer for the tube: VoiceOver and UI tests read the
    /// screen's text as its value. A dark tube reads as an empty value, like
    /// the Mac's off-glass.
    private var tubeCapture: TubeKeyCapture {
        let _ = controller.displayRevision
        let message = darkGlassMessage
        let text = message != nil ? "" : (0..<Terminal.rows)
            .map { controller.machine.terminal.line($0) }.joined(separator: "\n")
        let label = (message == nil ? "Apple-1 screen"
            : "Apple-1 screen, dark" + (message!.isEmpty ? ", monitor off" : ", " + message!.lowercased()))
            + ", accepts keyboard input"
        return TubeKeyCapture(controller: controller, label: label, text: text)
    }

    /// The bare tube (screen-only mode): the Mac's TubeView, so the dark-glass
    /// messages, the TURBO badge and the switch-off collapse are the Mac's.
    private var screen: some View {
        TubeView(controller: controller).modifier(tubeCapture)
    }

    /// The Sanyo monitor on the bench: the Mac's own MonitorView (steel
    /// cabinet, molded face, BRIGHT / CONTR / V-HOLD knobs, its power switch
    /// and LED, and the tube with its switch-off collapse), at the largest
    /// size that fits. `MonitorFit` picks the layout: the Mac's knob column
    /// beside the tube where there is room (iPad), a strip of knobs under the
    /// tube on a phone. Drag a knob up or down to turn it; double-tap it to
    /// center it; double-tap the tube for screen-only mode (as on the Mac).
    private func monitor(alignment: Alignment = .center) -> some View {
        GeometryReader { geo in
            let fit = MonitorFit.best(in: geo.size)
            MonitorView(controller: controller, panel: fit.panel, tubeDecoration: tubeCapture)
                .frame(width: fit.size.width, height: fit.size.height)
                .overlay(alignment: .bottom) {
                    // the Mac's load toast (shown there when the deck is off
                    // screen); iOS has no deck on the bench, so always here
                    TapeLoadingToast(controller: controller)
                        .padding(.bottom, fit.panel == .bottom ? 64 : 24)
                        .allowsHitTesting(false)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: alignment)
        }
    }

    /// Screen-only: the phosphor fills the safe area, nothing else on screen
    /// except the auto-hiding exit button. The touch layer sits above the
    /// screen: one tap reveals the exit button, a two-finger tap leaves.
    private var screenOnly: some View {
        screen
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .overlay { ScreenOnlyTouches(onTap: revealExitButton,
                                         onTwoFingerTap: { controller.fullScreenDisplay = false }) }
            .overlay(alignment: .topTrailing) {
                let visible = exitButtonShown || UIAccessibility.isVoiceOverRunning
                Button { controller.fullScreenDisplay = false } label: {
                    Label("KEYBOARD", systemImage: "keyboard")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .padding(.vertical, 7).padding(.horizontal, 10)
                        .foregroundStyle(.white)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .padding(10)
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(visible)
                .accessibilityLabel("Leave screen-only mode, show the keyboard")
                .accessibilityIdentifier("exit-screen-only")
                .animation(.easeInOut(duration: 0.25), value: visible)
            }
            .task(id: exitRevealToken) {
                exitButtonShown = true
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { exitButtonShown = false }
            }
    }

    private func revealExitButton() { exitRevealToken += 1 }

    /// Keyboard (default) or board, with the switch that flips them. A switch
    /// and not a swipe: on the board a drag belongs to the chips and plugs.
    private func pager() -> some View {
        VStack(spacing: 0) {
            Group {
                if page == 0 {
                    KeyboardPage(controller: controller)
                } else {
                    BoardPageHost(controller: controller, drag: partDrag, toggleFull: { boardFull = true })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Picker("Show", selection: $page) {
                Text("Keyboard").tag(0)
                Text("Board").tag(1)
            }
            .pickerStyle(.segmented)
            .environment(\.colorScheme, .dark)
            .frame(maxWidth: 260)
            .frame(height: Self.pageSwitch)
            .accessibilityIdentifier("page-switch")
        }
        #if DEBUG
        .onChange(of: page) { _, new in BoardPerf.pageSelected(new) }
        #endif
    }

    private var controlBar: some View { controlBar(boardKey: false) }

    /// `boardKey`: the layout has the board out beside the monitor, so the
    /// panel gets a key that puts it away and brings it back.
    private func controlBar(boardKey: Bool) -> some View {
        typealias Item = ControlPanel.Item
        var items = [
            Item(id: "power", title: "POWER", look: .toggle(on: controller.powered),
                 label: controller.powered ? "Power, on. Turn the Apple-1 off" : "Power, off. Turn the Apple-1 on") {
                controller.toggle(.power)
            },
            Item(id: "monitor", title: "MONITOR", look: .toggle(on: controller.monitorOn),
                 label: controller.monitorOn ? "Monitor, on. Turn the monitor off" : "Monitor, off. Turn the monitor on") {
                controller.monitorOn.toggle()
                controller.sound.connectorSnap()
            },
            Item(id: "reset", title: "RESET", look: .push(red: true), label: "Reset") { controller.reset() },
            Item(id: "clear-screen", title: "CLEAR", look: .push(red: false), label: "Clear screen") { controller.clearScreen() },
            Item(id: "tapes", title: "TAPES", look: .key(symbol: "recordingtape"),
                 label: "Cassettes, choose a tape to load") { showTapes = true },
            Item(id: "toggle-keyboard", title: "KEYS",
                 look: .key(symbol: showKeyboard ? "keyboard.chevron.compact.down" : "keyboard"),
                 label: showKeyboard ? "Hide the keyboard" : "Show the keyboard") { showKeyboard.toggle() },
        ]
        if boardKey {
            items.append(Item(id: "toggle-board", title: "BOARD", look: .key(symbol: showBoard ? "cpu.fill" : "cpu"),
                              label: showBoard ? "Hide the board" : "Show the board") { showBoard.toggle() })
        }
        items += [
            Item(id: "screen-only", title: "SCREEN", look: .key(symbol: "arrow.up.left.and.arrow.down.right"),
                 label: "Screen only, hide the keyboard and controls") { controller.fullScreenDisplay = true },
            Item(id: "about", title: "ABOUT", look: .key(symbol: "info"), label: "About and credits") { showCredits = true },
            Item(id: "settings", title: "SETUP", look: .key(symbol: "gearshape.fill"), label: "Settings") { showSettings = true },
        ]
        return ControlPanel(items: items)
    }
}

/// The tube's input and accessibility layer, applied to the tube alone inside
/// the monitor. The tube's pixels are hidden from VoiceOver as a group: the view
/// covering them (HardwareKeyCapture) is the one accessibility element
/// (`apple1-screen`) and the keyboard target. It passes touches through, so
/// the tube's own double-tap still works.
struct TubeKeyCapture: ViewModifier {
    let controller: MachineController
    let label: String
    let text: String

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(true)
            .overlay {
                HardwareKeyCapture(controller: controller, label: label, text: text)
                    .allowsHitTesting(false)
            }
    }
}

/// The Mac's welcome card on a phone or iPad: the same words and power
/// button (WelcomeContent), over the darkened bench, scrolling when the window
/// is too short for it (a phone on its side). No gallery on iOS, and no "Just
/// explore": the bench is already assembled, so the choices are to switch it
/// on or take the tour (which starts with the power off).
private struct IOSWelcome: View {
    let powerUp: () -> Void
    let takeTour: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.88).ignoresSafeArea()
            GeometryReader { geo in
                let narrow = geo.size.width < 500
                ScrollView {
                    // The card gets its own near-opaque backing: the scrim
                    // alone let the bench's key caps show through behind the
                    // body text (parity 3 screenshots). iOS only; the Mac's
                    // WelcomeCard keeps its own background.
                    WelcomeContent(takeTour: takeTour, powerUp: powerUp,
                                   padding: narrow ? 20 : 40,
                                   secondaryFontSize: 16)
                        .background(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(Color(white: 0.05).opacity(0.97))
                                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .stroke(.white.opacity(0.10)))
                        )
                        .padding(.horizontal, narrow ? 10 : 24)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .accessibilityElement(children: .contain)
        // Modal, with the bench hidden from accessibility while this is up
        // (IOSRootView.body): otherwise the accessibility hit test at the
        // card's buttons found the keyboard pager underneath, so VoiceOver's
        // touch exploration would have read a key instead of "Take the
        // tour". The UI test checks the buttons are hittable; VoiceOver
        // itself was not run.
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("welcome-card")
    }
}

/// Transparent touch layer for screen-only mode (SwiftUI has no two-finger
/// tap). One tap reveals the exit button; two fingers together leave.
private struct ScreenOnlyTouches: UIViewRepresentable {
    var onTap: () -> Void
    var onTwoFingerTap: () -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        let one = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.one))
        let two = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.two))
        two.numberOfTouchesRequired = 2
        v.addGestureRecognizer(one)
        v.addGestureRecognizer(two)
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onTwoFingerTap = onTwoFingerTap
    }
    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap, onTwoFingerTap: onTwoFingerTap) }

    final class Coordinator: NSObject {
        var onTap: () -> Void
        var onTwoFingerTap: () -> Void
        init(onTap: @escaping () -> Void, onTwoFingerTap: @escaping () -> Void) {
            self.onTap = onTap; self.onTwoFingerTap = onTwoFingerTap
        }
        @objc func one() { onTap() }
        @objc func two() { onTwoFingerTap() }
    }
}

/// Typing at a machine that can't hear it: say why (the Mac's hint). A
/// pulled keyboard plug or power plug is easy to forget.
/// A view of its own because `typingHintActive` reads the frame counter: read in
/// IOSRootView's body, it rebuilt the page and its sheets on every frame, and a
/// menu in the Settings sheet never finished opening.
private struct TypingHint: View {
    let controller: MachineController

    var body: some View {
        ZStack {
            if controller.typingHintActive {
                Label(controller.connected.contains(.keyboard)
                      ? "No power. Switch POWER on, or plug the supply back in."
                      : "The keyboard is unplugged. Drag it from the shelf back to its socket.",
                      systemImage: "keyboard.badge.exclamationmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.orange))
                    .padding(.horizontal, 16).padding(.bottom, 60)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("typing-hint")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: controller.typingHintActive)
    }
}
