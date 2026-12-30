import Foundation

/// Finds a SwiftPM resource bundle without relying on `Bundle.module` in the
/// shipped app.
///
/// Why not `Bundle.module`: SwiftPM has two generators for that accessor, and
/// neither is safe to rely on in a packaged .app.
///  - The native build system (what Xcode 16's `swift build` and the CI
///    runner use) only looks for `<name>.bundle` at `Bundle.main.bundleURL`,
///    which for an .app is the bundle ROOT (`First Light.app/`), and then at
///    the absolute build-time path (`…/.build/<triple>/release/<name>.bundle`).
///    If neither exists it traps with "could not load resource bundle".
///    Scripts/build-app.sh puts the bundles in `Contents/Resources/` (the only
///    place codesign and notarization accept them), so a packaged app only
///    ever worked on the machine that built it, through the build-path
///    fallback. 1.0.0 and 1.0.1 crashed at launch everywhere else.
///  - The newer swiftbuild generator (Swift 6.4+) checks
///    `Bundle.main.resourceURL` and a few other candidates, and traps with
///    "unable to find bundle named …" when they all miss.
/// The locator below covers the places both generators look (and more), so
/// it is correct whichever toolchain built the app.
///
/// `locate` checks the places an app, a command-line tool, or a test runner
/// keep their resource bundles, in that order, and returns nil rather than
/// trapping. Each target's accessor (`Apple1CoreResources.bundle`, and
/// `FirstLightResources.bundle` in the app) falls back to `Bundle.module`
/// only after every candidate here missed — that path is for `swift test` /
/// `swift run`, where the bundles live in .build next to the binaries.
public enum ResourceBundleLocator {

    /// Directories searched for `<name>.bundle`, most specific first:
    ///  1. `main.resourceURL` — `X.app/Contents/Resources` (where the app ships
    ///     its bundles; for a bare executable this is its own directory);
    ///  2. `main.bundleURL` — the .app root, or a CLI tool's directory (where
    ///     SwiftPM's own accessor looks);
    ///  3. the directory holding `main`'s executable (`swift run`, and a
    ///     binary copied out of .build together with its bundles);
    ///  4. `extra` — e.g. the directory of the code bundle that contains the
    ///     caller (`Bundle(for:)`, the .xctest under `swift test`).
    /// Nils and duplicates are dropped; order is kept.
    public static func candidateDirectories(main: Bundle = .main,
                                            extra: [URL?] = []) -> [URL] {
        let raw: [URL?] = [
            main.resourceURL,
            main.bundleURL,
            main.executableURL?.deletingLastPathComponent(),
        ] + extra
        var seen = Set<String>()
        var out: [URL] = []
        for case let url? in raw {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted { out.append(url) }
        }
        return out
    }

    /// The first `<directory>/<name>.bundle` that exists as a directory and
    /// opens as a `Bundle`, or nil. Never traps.
    public static func locate(_ name: String, in directories: [URL]) -> Bundle? {
        for dir in directories {
            let url = dir.appendingPathComponent(name + ".bundle", isDirectory: true)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                  isDir.boolValue,
                  let bundle = Bundle(url: url) else { continue }
            return bundle
        }
        return nil
    }

    /// `locate(name, in: candidateDirectories(main:extra:))`.
    public static func locate(_ name: String, main: Bundle = .main,
                              extra: [URL?] = []) -> Bundle? {
        locate(name, in: candidateDirectories(main: main, extra: extra))
    }
}

private final class Apple1CoreBundleFinder {}

/// Apple1Core's resources (the ROM images). Use this, never `Bundle.module`.
public enum Apple1CoreResources {
    /// SwiftPM names a target's resource bundle `<package>_<target>`.
    public static let bundleName = "first-light_Apple1Core"

    /// The bundle as found by `ResourceBundleLocator`, or nil. Never traps
    /// and never consults `Bundle.module` (`--resource-check` uses this, so
    /// a locator miss is reported instead of hidden by the fallback).
    public static let located: Bundle? = {
        let finder = Bundle(for: Apple1CoreBundleFinder.self)
        return ResourceBundleLocator.locate(
            bundleName,
            extra: [finder.resourceURL, finder.bundleURL.deletingLastPathComponent()])
    }()

    public static let bundle: Bundle = located
        // swift test / swift run only: the bundle is in .build, and the
        // generated accessor knows that absolute path. Never reached in a
        // packaged app whose bundle is in Contents/Resources.
        ?? Bundle.module
}

/// The Apple1Software target's resources (Apple's Integer BASIC ROM), in a
/// bundle of their own so an app can leave them out: the Mac app links that
/// target, the iOS app does not (its Debug builds get a copy from a build
/// phase, for the `--software-library` test hook).
///
/// Apple1Core does not depend on Apple1Software, so there is no
/// `Bundle.module` fallback here: the bundle is found by name through
/// `ResourceBundleLocator` alone (Contents/Resources in the Mac app, the app
/// root on iOS, the .build directory next to the binaries or the .xctest
/// under `swift run` / `swift test`), or it is absent and `located` is nil.
public enum Apple1SoftwareResources {
    /// SwiftPM names a target's resource bundle `<package>_<target>`.
    /// Must match `Apple1SoftwareBundle.bundleName` (a test checks).
    public static let bundleName = "first-light_Apple1Software"

    /// The bundle as found by `ResourceBundleLocator`, or nil. Never traps.
    public static let located: Bundle? = {
        let finder = Bundle(for: Apple1CoreBundleFinder.self)
        return ResourceBundleLocator.locate(
            bundleName,
            extra: [finder.resourceURL, finder.bundleURL.deletingLastPathComponent()])
    }()
}
