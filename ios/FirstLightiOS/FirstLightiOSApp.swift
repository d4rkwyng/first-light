import SwiftUI
import AVFoundation

/// First Light for iPad / iPhone (prototype). The emulator, ROMs, display,
/// CRT shader and sound are the same sources the Mac app builds; only this
/// GUI differs. Launch arguments (test hooks, compiled in Debug builds only):
///   --type "TEXT"   type TEXT into the machine a moment after launch
///   --no-keyboard   start with the on-screen keyboard hidden
///   --board-page    start on the board page instead of the keyboard
///   --portrait / --landscape   request that orientation
///   --power-off     unplug the power supply after launch (for screenshots)
///   --screen-only   start in screen-only mode (for screenshots)
///   --fake-fold tabletop|flat   pretend a hinge posture and band (layout tests)
///   --fold-debug    overlay the reported hinge posture and reserved regions
///   --reset-defaults  clear the app's saved settings first (a first launch)
/// Any build also reads UserDefaults launch arguments (Foundation's argument
/// domain), e.g. `-tourOffered YES`, which the UI tests use to skip the
/// welcome card.
@main
struct FirstLightiOSApp: App {
    @ViewState private var controller = MachineController()

    /// The person's own Integer BASIC tape, kept for the next launch.
    static let ownBASICFile = URL.applicationSupportDirectory.appending(path: "integer-basic.bin")

    init() {
        #if DEBUG
        // Test hook: start from a fresh install's settings (first launch,
        // welcome card, every switch at its default).
        if CommandLine.arguments.contains("--reset-defaults"), let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: Self.ownBASICFile)
        }
        #endif
        // Ambient, on purpose: First Light's sounds (key clicks, power hum,
        // flyback whine, cassette tones) are part of the toy, not content the
        // user came to hear. Ambient honors the ring/silent switch and the
        // screen lock, and mixes with whatever else is playing instead of
        // interrupting it, which is Apple's guidance for app sounds that are
        // not essential. (The prototype used .playback, which ignores the
        // silent switch: a phone set to silent would still clack.) The
        // settings sheet's Sound switch silences the app on top of that.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default)
        try? session.setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            IOSRootView(controller: controller)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
    }
}
