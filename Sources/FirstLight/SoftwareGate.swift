import Foundation

/// The rights gate for the iOS software library: the cassette deck and the
/// tape sheet. Apple's Integer BASIC and the bundled tape images
/// (apple1software.com) are an open rights question for a public App Store
/// release, so all of it sits behind this single flag. It is ON for the
/// TestFlight builds; set it to NO to leave the software out entirely.
///
/// Where the flag lives (iOS target, ios/gen_xcodeproj.py):
///   - build setting `FL_SOFTWARE_LIBRARY`, `YES` in Debug and Release;
///   - Info.plist key `FLSoftwareLibrary` = `$(FL_SOFTWARE_LIBRARY)`, read
///     at launch through `isEnabled(infoValue:arguments:debugBuild:)`;
///   - Debug builds only: the launch arguments `--software-library` and
///     `--no-software-library` turn it on or off for UI tests and
///     screenshots. Release builds never look at them.
///
/// The Mac app does not use this gate: its Cassettes menu and deck are
/// unchanged.
enum SoftwareGate {
    /// The Info.plist key that carries the build setting.
    static let infoKey = "FLSoftwareLibrary"
    /// Debug-only launch argument that turns the library on.
    static let debugLaunchArgument = "--software-library"
    /// Debug-only launch argument that turns the library off.
    static let debugOffArgument = "--no-software-library"

    /// On only if the build setting says YES; in Debug builds a launch
    /// argument overrides it either way. A missing or unreadable key is OFF.
    static func isEnabled(infoValue: Any?, arguments: [String], debugBuild: Bool) -> Bool {
        if debugBuild {
            if arguments.contains(debugOffArgument) { return false }
            if arguments.contains(debugLaunchArgument) { return true }
        }
        return isYes(infoValue)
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
