import SwiftUI

/// The bench is a single-window app: closing the last window quits, the way a
/// Mac user expects the red button to behave here (no lingering dockless process).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set once at launch, before any window can close.
    static weak var controller: MachineController?

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    /// Closing the last window and Quit both land here: a BASIC program in
    /// memory is the user's document, so ask before it is lost.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        (AppDelegate.controller?.shouldTerminate() ?? true) ? .terminateNow : .terminateCancel
    }
}

/// The standard About panel with the author, a clickable repo link, and the
/// tribute line.
enum AboutPanel {
    static let repo = URL(string: "https://github.com/d4rkwyng/first-light")!
    static let newIssue = URL(string: "https://github.com/d4rkwyng/first-light/issues/new")!

    @MainActor static func show() {
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let credits = NSMutableAttributedString(string: "Made by d4rkwyng\n", attributes: body)
        credits.append(NSAttributedString(
            string: "github.com/d4rkwyng/first-light",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .link: repo]))
        credits.append(NSAttributedString(
            string: "\n\nAn Apple-1 tribute for Apple's 50th. Woz Monitor and "
                + "Integer BASIC © Apple. Not affiliated with Apple Inc.",
            attributes: body))
        credits.addAttribute(.paragraphStyle, value: centered,
                             range: NSRange(location: 0, length: credits.length))
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            // Marketing version only: an empty build version suppresses the
            // "(build)" suffix next to "Version x.y.z". AppKit still shows it
            // when CFBundleVersion merely equals the short version.
            .version: "",
            // The tribute line is in the credits; don't repeat
            // NSHumanReadableCopyright underneath it.
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): "",
        ])
    }
}

@main
struct FirstLightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // First, before anything loads a resource: MachineController() reads
        // the Woz Monitor ROM, and in a broken package that traps. So the
        // controller is created below, after this check, not as a property
        // initializer (those run before init's body).
        if CommandLine.arguments.contains("--resource-check") {
            ResourceCheck.run()
        }
        if CommandLine.arguments.contains("--verify-tapes") {
            TapeVerifier.run()
        }
        // Dock icon, set directly at runtime — immune to LaunchServices
        // cache moods.
        if let url = Bundle.main.url(forResource: "AppIcon",
                                     withExtension: "icns")
            ?? FirstLightResources.bundle.firstLightURL(forResource: "AppIcon",
                                              withExtension: "icns",
                                              subdirectory: "Resources"),
           let image = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = image
        }
        if CommandLine.arguments.contains("--verify-failures") {
            FailureVerifier.run()
        }
        if CommandLine.arguments.contains("--zp-experiment") {
            ZPExperiment.run()
        }
        let bench = MachineController()
        AppDelegate.controller = bench
        _controller = ViewState(initialValue: bench)
    }

    @ViewState private var controller: MachineController
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("First Light — Apple-1", id: "main") {
            ContentView(controller: controller)
                .frame(minWidth: 1280, minHeight: 640)
        }
        .commands {
            CommandMenu("Machine") {
                Button("Reset") { controller.reset() }
                    .keyboardShortcut("r")
                Button("Paste into Apple-1") { controller.paste() }
                    .keyboardShortcut("v")
                Divider()
                Button("Connect Everything") { controller.connectAll() }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                Button("Strip to Bare Board") { controller.stripBoard() }
                Divider()
                Picker("CPU Speed", selection: Binding(
                    get: { controller.turboFactor },
                    set: { controller.turboFactor = $0 })) {
                    Text("Authentic — 1.023 MHz").tag(1)
                    Text("Turbo ×10").tag(10)
                    Text("Turbo ×100").tag(100)
                }
                Picker("Processor", selection: Binding(
                    get: { controller.cpuVariant },
                    set: { controller.cpuVariant = $0 })) {
                    Text("MOS 6502 — as shipped").tag(MachineController.CPUVariant.mos6502)
                    Text("Motorola 6800 — the option that never ran")
                        .tag(MachineController.CPUVariant.m6800)
                }
                .disabled(controller.nowLoading != nil) // don't swap mid-load
                Divider()
                Menu("Sound") {
                    Toggle("Sound", isOn: Binding(
                        get: { controller.sound.enabled },
                        set: { controller.sound.enabled = $0 }))
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                    Divider()
                    Toggle("Key Clicks", isOn: Binding(
                        get: { controller.sound.keyClicksEnabled },
                        set: { controller.sound.keyClicksEnabled = $0 }))
                    Toggle("Persistent Power Hum", isOn: Binding(
                        get: { controller.sound.persistentHum },
                        set: { controller.sound.persistentHum = $0 }))
                    Toggle("CRT Flyback Whine (15.7 kHz)", isOn: Binding(
                        get: { controller.flybackWhine },
                        set: { controller.flybackWhine = $0 }))
                }
                Toggle("Power On at Launch", isOn: Binding(
                    get: { UserDefaults.standard.object(forKey: "powerOnAtLaunch") as? Bool ?? true },
                    set: { UserDefaults.standard.set($0, forKey: "powerOnAtLaunch") }))
                Divider()
                Button("Save Machine State…") { controller.saveSnapshot() }
                    .keyboardShortcut("s")
                Button("Restore Machine State…") { controller.restoreSnapshot() }
                    .keyboardShortcut("o", modifiers: [.command, .option])
            }
            CommandGroup(after: .toolbar) {
                Divider()
                Button("Full-Screen Display") {
                    controller.fullScreenDisplay.toggle()
                }
                .keyboardShortcut("f")
                Button("Detach Screen into Monitor Window") {
                    controller.screenDetached = true
                    openWindow(id: "screen")
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Photograph the Bench…") {
                    BenchPhotographer.save(controller)
                }
                Button("Inspect the Cassette Interface Card…") {
                    controller.aciInspectRequested = true
                }
                Button("Open the Scope (CPU Inspector)") {
                    openWindow(id: "scope")
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                Divider()
                Toggle("Lighting Effects", isOn: Binding(
                    get: { controller.lightingEffects },
                    set: { controller.lightingEffects = $0 }))
                Toggle("CRT Effects", isOn: Binding(
                    get: { controller.crtEffects },
                    set: { controller.crtEffects = $0 }))

                Toggle("Footprint Audit Overlay", isOn: Binding(
                    get: { controller.showAudit },
                    set: { controller.showAudit = $0 }))
                    .keyboardShortcut("a", modifiers: [.command, .option])
            }
            CommandGroup(replacing: .appInfo) {
                Button("About First Light") { AboutPanel.show() }
            }
            CommandGroup(replacing: .help) {
                Menu("Tutorials") {
                    Button("Operate It") { controller.startTutorial(track: 0) }
                        .keyboardShortcut("t")
                    Button("Under the Hood") { controller.startTutorial(track: 1) }
                    Button("The Software Story") { controller.startTutorial(track: 2) }
                }
                Divider()
                Button("Command Palette…") { controller.paletteRequested = true }
                    .keyboardShortcut("k")
                Button("Quick Reference") { controller.referenceRequested = true }
                    .keyboardShortcut("/")
                Divider()
                Button("Welcome…") { controller.welcomeRequested = true }
                Button("Real Apple-1 Photos…") { controller.galleryRequested = true }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Divider()
                Link("Original Operation Manual (archive.org)",
                     destination: URL(string:
                        "https://archive.org/details/Apple-1_Operation_Manual_1976_Apple")!)
                Divider()
                Link("First Light on GitHub", destination: AboutPanel.repo)
                Link("Report an Issue…", destination: AboutPanel.newIssue)
            }
            CommandMenu("Cassettes") {
                ForEach(TapeLibrary.tapes.filter { !$0.homebrew }) { tape in
                    if tape.name == "Integer BASIC" {
                        Button(tape.name) { controller.insert(tape) }
                            .keyboardShortcut("b")
                    } else {
                        Button(tape.name) { controller.insert(tape) }
                    }
                }
                Divider()
                Text("Homebrew")
                ForEach(TapeLibrary.tapes.filter(\.homebrew)) { tape in
                    Button(tape.name) { controller.insert(tape) }
                }
                Divider()
                Button("Load Custom Cassette…") {
                    controller.customTapeRequested = true
                }
                .keyboardShortcut("o")
                Button("Record to Cassette…") {
                    controller.recordRequested = true
                }
                Divider()
                Toggle("Authentic Cassette Load (real-time)", isOn: Binding(
                    get: { controller.authenticLoads },
                    set: { controller.authenticLoads = $0 }))
                Toggle("Warn about missing parts", isOn: Binding(
                    get: { controller.missingPartHints },
                    set: { controller.missingPartHints = $0 }))
                Divider()
                Menu("Type-In Programs") {
                    ForEach(Programs.all) { program in
                        Button(program.name) { controller.run(program) }
                    }
                }
            }
        }
        Window("Scope — Apple-1", id: "scope") {
            ScopeView(controller: controller)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .windowLevel(.floating)

        Window("Keyboard — Apple-1", id: "keyboard") {
            KeyboardView(controller: controller)
                .padding(10)
                .background(Color(red: 0.13, green: 0.11, blue: 0.09))
                .onAppear { controller.keyboardDetached = true }
                .onDisappear { controller.keyboardDetached = false }
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .windowLevel(.floating)

        Window("Monitor — Apple-1", id: "screen") {
            MonitorView(controller: controller)
                .padding(8)
                .background(Color.black)
                .frame(minWidth: 540, minHeight: 430)
                .overlay(alignment: .bottom) {
                    TapeLoadingToast(controller: controller)
                        .padding(.bottom, 18)
                }
                .onAppear { controller.screenDetached = true }
                .onDisappear { controller.screenDetached = false }
        }
        .defaultSize(width: 600, height: 470)
        .defaultLaunchBehavior(.suppressed)   // never opens at launch
        .restorationBehavior(.disabled)       // no state-restoration ghost
        .windowLevel(.floating)               // stays above the bench
    }
}
