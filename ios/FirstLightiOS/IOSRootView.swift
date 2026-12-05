import SwiftUI
import Apple1Core

/// The whole iOS GUI: the Mac's bench scene (wood workbench, the Sanyo monitor
/// with working BRIGHT / CONTR / V-HOLD knobs and its switch-off collapse, the
/// CRT tube), the on-screen keyboard (swipe left for the board page), and a
/// hardware-key capture layer over the tube. The scene views are the Mac's own
/// sources (Workbench.swift, MonitorView.swift).
///
/// Layout is decided by the window's aspect ratio, not by device: when the
/// window is taller than it is wide the screen takes the top half and the
/// keyboard pager the bottom half (a clamshell); otherwise the screen sits
/// beside the keyboard. Everything lays out inside the safe area.
///
/// Foldables (iOS 27.1+, see FoldLayout.swift): folded is a normal phone, the
/// layout above. Half-open (tabletop) splits the window at the hinge band the
/// system reserves: the tube above it, the keyboard pager and control bar
/// below, nothing interactive in the band. Fully open uses the same
/// aspect-based layout on the big inner screen (tube over a large keyboard
/// when portrait, side by side when landscape), and splits around the hinge
/// band only if the system reports one active. Below iOS 27.1 or with no
/// hinge, none of this applies.
///
/// Power mirrors the Mac app and uses the same `MachineController` API:
///   POWER   `controller.toggle(.power)`: the power-supply plug. Off: the
///           machine is dead and the tube shows its dark "NO POWER" glass; on:
///           `connect(.power)` re-seeds RAM and resets, so the Woz Monitor's
///           backslash prompt comes back after the tube warms up.
///   MONITOR `controller.monitorOn.toggle()`: the Sanyo's own switch. Off: the
///           glass goes dark (the machine keeps running behind it); on: the
///           tube re-warms and shows what the machine did meanwhile.
/// SCREEN ONLY sets `controller.fullScreenDisplay` (the Mac's full-screen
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
    /// Screen-only mode: the exit button is showing (it fades after a moment).
    @ViewState private var exitButtonShown = true
    @ViewState private var exitRevealToken = 0
    @ViewState private var showCredits = false
    /// The cassette sheet (SoftwareSheet). Reachable only with the software
    /// gate on (`SoftwareGate.current`, OFF by default in every build).
    @ViewState private var showTapes = false
    @ViewState private var fold = FoldState()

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
                    if let band = fold.hingeBand(in: geo.frame(in: .global)) {
                        foldSplit(geo.size, band: band)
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
            }
        }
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
        .sheet(isPresented: Binding(get: { showTapes && SoftwareGate.current },
                                    set: { showTapes = $0 })) {
            SoftwareSheet(controller: controller, dismiss: { showTapes = false })
                .presentationDetents([.medium, .large])
        }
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
            controller.connectEverything()
            controller.start()
            #if DEBUG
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
                let box = CGSize(width: size.width, height: max(0, size.height - 300))
                monitor(alignment: .bottom)
                    .frame(maxWidth: .infinity)
                    .frame(height: MonitorFit.best(in: box).size.height)
                VStack(spacing: 6) {
                    pager().frame(maxHeight: .infinity)
                    controlBar
                }
            } else {
                monitor(alignment: .bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                controlBar
            }
        }
    }

    /// A hinge band cuts the window (half-open tabletop, or an active reserved
    /// region while flat): nothing interactive may touch the band. A horizontal
    /// band (the laptop posture) puts the screen above it and the keyboard
    /// pager with the control bar below; a vertical band (book posture) puts
    /// the screen on the left and the keyboard on the right. `band` is in this
    /// container's coordinates and is exactly the area left empty.
    private func foldSplit(_ size: CGSize, band: CGRect) -> some View {
        let bandView = Color.clear
            #if DEBUG
            .accessibilityElement()
            .accessibilityIdentifier("fold-hinge")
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
                    lowerHalf.frame(height: bottom)
                }
            } else {
                let left = min(max(band.minX, 0), size.width)
                let right = min(max(size.width - band.maxX, 0), size.width)
                HStack(spacing: 0) {
                    monitor().frame(width: left)
                    bandView.frame(width: band.width)
                    lowerHalf.frame(width: right)
                }
            }
        }
    }

    /// Keyboard pager over the control bar (or the control bar alone when the
    /// keyboard is hidden): the half of a fold split that holds the controls.
    private var lowerHalf: some View {
        VStack(spacing: 6) {
            if showKeyboard { pager().frame(maxHeight: .infinity) } else { Spacer(minLength: 0) }
            controlBar
        }
    }

    /// A big window (an iPad, either orientation): the bench as one group, as
    /// on the Mac where the keyboard sits in front of the monitor. The monitor
    /// on top, the keyboard under it at the same width and its natural height
    /// (no stretched pager, no dead band), the control bar attached under the
    /// keyboard, and the whole group centered in the window. Phones (the
    /// shorter side under 600 pt) keep the clamshell and side-by-side layouts.
    private static func isBench(_ size: CGSize) -> Bool { min(size.width, size.height) >= 600 }

    /// Height of the keyboard page's dot strip under the keyboard (the pager
    /// pads each page by this much at the bottom).
    private static let pagerDots: CGFloat = 40
    /// Room for the one-row control bar and the two 10 pt gaps of the bench.
    private static let benchChrome: CGFloat = 44 + 20

    /// The keyboard's own height at a width when height is free: the same fit
    /// KeyboardPage applies (`KeyboardMetrics.fit`).
    private static func keyboardHeight(forWidth width: CGFloat) -> CGFloat {
        KeyboardMetrics.fit(in: CGSize(width: width, height: 10_000)).y * KeyboardMetrics.designSize.height
    }

    private static func monitorHeight(forWidth width: CGFloat) -> CGFloat {
        MonitorFit.best(in: CGSize(width: width, height: 10_000)).size.height
    }

    private static func benchHeight(forWidth width: CGFloat) -> CGFloat {
        monitorHeight(forWidth: width) + keyboardHeight(forWidth: width) + pagerDots + benchChrome
    }

    /// The widest bench (monitor and keyboard share this width) whose stacked
    /// height fits the window.
    private static func benchWidth(in size: CGSize) -> CGFloat {
        var lo: CGFloat = 200, hi = size.width
        if benchHeight(forWidth: hi) <= size.height { return hi }
        for _ in 0..<30 {
            let mid = (lo + hi) / 2
            if benchHeight(forWidth: mid) <= size.height { lo = mid } else { hi = mid }
        }
        return lo
    }

    private func bench(_ size: CGSize) -> some View {
        let w = Self.benchWidth(in: size)
        return VStack(spacing: 10) {
            monitor()
                .frame(width: w, height: Self.monitorHeight(forWidth: w))
            VStack(spacing: 0) {
                pager()
                    .frame(width: w, height: Self.keyboardHeight(forWidth: w) + Self.pagerDots)
                controlBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Wider than tall: screen and keyboard side by side.
    private func sideBySide(_ size: CGSize) -> some View {
        HStack(spacing: 10) {
            monitor()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if showKeyboard {
                VStack(spacing: 6) {
                    controlBar
                    pager()
                }
                .frame(width: min(max(size.width * 0.5, 380), 560))
            } else {
                controlBar.frame(width: 112)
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
                    if SoftwareGate.current {
                        TapeLoadingToast(controller: controller)
                            .padding(.bottom, fit.panel == .bottom ? 64 : 24)
                            .allowsHitTesting(false)
                    }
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

    /// Keyboard (default) and board, flipped with a horizontal swipe.
    private func pager() -> some View {
        TabView(selection: $page) {
            KeyboardPage(controller: controller)
                .padding(.bottom, 40)
                .tag(0)
            BoardPageHost(controller: controller)
                .padding(.bottom, 40)
                .tag(1)
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .interactive))
        #if DEBUG
        .onChange(of: page) { _, new in BoardPerf.pageSelected(new) }
        #endif
    }

    private var controlBar: some View {
        let power = barButton("POWER", id: "power", tint: controller.powered ? .gray : .red,
                              label: controller.powered ? "Power, on. Turn the Apple-1 off" : "Power, off. Turn the Apple-1 on") {
            controller.toggle(.power)
        }
        let monitor = barButton("MONITOR", id: "monitor", tint: .gray,
                                label: controller.monitorOn ? "Monitor, on. Turn the monitor off" : "Monitor, off. Turn the monitor on") {
            controller.monitorOn.toggle()
            controller.sound.connectorSnap()
        }
        let reset = barButton("RESET", id: "reset", tint: .red) { controller.reset() }
        let clear = barButton("CLR SCR", id: "clear-screen", tint: .red) { controller.clearScreen() }
        let kb = barButton(showKeyboard ? "HIDE KB" : "KEYBOARD", id: "toggle-keyboard", tint: .gray) { showKeyboard.toggle() }
        let only = barButton("SCREEN ONLY", id: "screen-only", tint: .gray,
                             label: "Screen only, hide the keyboard and controls") { controller.fullScreenDisplay = true }
        let about = barButton("ABOUT", id: "about", tint: .gray,
                              label: "About and credits") { showCredits = true }
        // Software (rights-gated, see SoftwareGate): BASIC is the Mac's
        // Cassettes > Integer BASIC (Cmd-B), the tape #1 load; TAPES opens the
        // cassette library. With the gate off neither button exists.
        let software = SoftwareGate.current
        let basic = barButton("BASIC", id: "basic", tint: .gray,
                              label: "Load Integer BASIC from tape") {
            controller.insert(TapeLibrary.integerBASIC)
        }
        let tapes = barButton("TAPES", id: "tapes", tint: .gray,
                              label: "Cassettes, choose a tape to load") { showTapes = true }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                power; monitor; reset; clear; kb; only
                if software { basic; tapes }
                about
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) { power; monitor; only; if software { basic } }
                HStack(spacing: 6) { reset; clear; kb; if software { tapes }; about }
            }
            VStack(spacing: 6) {
                power; monitor; reset; clear; kb; only
                if software { basic; tapes }
                about
            }
        }
    }

    private func barButton(_ title: String, id: String, tint: Color, label: String? = nil,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .padding(.vertical, 7).padding(.horizontal, 10)
                .foregroundStyle(tint == .red ? Color(red: 1, green: 0.45, blue: 0.4) : .white)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title.capitalized)
        .accessibilityIdentifier(id)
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
