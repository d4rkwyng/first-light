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
@main
struct FirstLightiOSApp: App {
    @ViewState private var controller = MachineController()

    init() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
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
