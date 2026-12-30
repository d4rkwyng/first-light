/// The Apple1Software target carries Apple's Integer BASIC ROM
/// (Resources/ROMs/apple1basic.bin) in its own SwiftPM resource bundle,
/// `first-light_Apple1Software.bundle`, separate from Apple1Core's bundle.
///
/// Why a separate target: an app that must not ship the ROM (the iOS app,
/// whose software library is rights-gated, see SoftwareGate.swift) simply does
/// not link this target, so the file never enters its bundle. Deleting it
/// from a copied bundle instead would break that bundle's code signature.
///
/// App code never imports this module (only a test does, to check the name). Apple1Core finds the bundle by name at
/// run time (`Apple1SoftwareResources` in Apple1Core/ResourceBundle.swift),
/// so Apple1Core does not depend on it and the ROM is optional: without the
/// bundle, `ROM.integerBASIC()` throws `ROM.Error.missing`.
///
/// The Mac app (the FirstLight executable target) depends on this target,
/// and Scripts/build-app.sh copies the bundle into Contents/Resources.
public enum Apple1SoftwareBundle {
    /// SwiftPM names a target's resource bundle `<package>_<target>`.
    public static let bundleName = "first-light_Apple1Software"
}
