import Foundation

/// The rights gate for the iOS software library: the one-tap Integer BASIC
/// control and the cassette sheet. Apple's Integer BASIC and the bundled
/// tape images (apple1software.com) are an open rights question for a public
/// iOS release, so all of it sits behind this single flag, OFF by default in
/// every build configuration.
///
/// Where the flag lives (iOS target, ios/gen_xcodeproj.py):
///   - build setting `FL_SOFTWARE_LIBRARY`, `NO` in Debug and Release;
///   - Info.plist key `FLSoftwareLibrary` = `$(FL_SOFTWARE_LIBRARY)`, read
///     at launch through `isEnabled(infoValue:arguments:debugBuild:)`;
///   - Debug builds only: the launch argument `--software-library` turns it
///     on for UI tests and screenshots. Release builds never look at it.
///
/// The Mac app does not use this gate: its Cassettes menu and deck are
/// unchanged.
enum SoftwareGate {
    /// The Info.plist key that carries the build setting.
    static let infoKey = "FLSoftwareLibrary"
    /// Debug-only launch argument that turns the library on.
    static let debugLaunchArgument = "--software-library"

    /// On only if the build setting says YES, or (Debug builds only) the
    /// launch argument is present. A missing or unreadable key is OFF.
    static func isEnabled(infoValue: Any?, arguments: [String], debugBuild: Bool) -> Bool {
        if isYes(infoValue) { return true }
        return debugBuild && arguments.contains(debugLaunchArgument)
    }

    /// Build settings expand into Info.plist strings ("YES"/"NO"); a real
    /// plist boolean is accepted too. Anything else is NO.
    static func isYes(_ value: Any?) -> Bool {
        switch value {
        case let b as Bool: return b
        case let s as String:
            return ["YES", "TRUE", "1"].contains(s.trimmingCharacters(in: .whitespaces).uppercased())
        default: return false
        }
    }
}
