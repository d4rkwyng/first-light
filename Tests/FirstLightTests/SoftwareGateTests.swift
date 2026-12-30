import Testing
import Foundation
import SwiftUI
import AppKit
import Apple1Core
@testable import FirstLight

/// The iOS software-library rights gate (SoftwareGate.swift) and the shared
/// tape-library pieces the iOS sheet uses.
@MainActor
@Suite(.serialized)
struct SoftwareGateTests {

    // MARK: The gate decision

    @Test func offWithoutTheBuildSettingOrTheArgument() {
        for value: Any? in [nil, "NO", "", "no", false, "$(FL_SOFTWARE_LIBRARY)", 0] {
            #expect(!SoftwareGate.isEnabled(infoValue: value, arguments: ["app"], debugBuild: true))
            #expect(!SoftwareGate.isEnabled(infoValue: value, arguments: ["app"], debugBuild: false))
        }
    }

    @Test func launchArgumentTurnsItOnInDebugOnly() {
        let args = ["app", SoftwareGate.debugLaunchArgument]
        #expect(SoftwareGate.isEnabled(infoValue: "NO", arguments: args, debugBuild: true))
        #expect(!SoftwareGate.isEnabled(infoValue: "NO", arguments: args, debugBuild: false),
                "a Release build must ignore the launch argument")
        #expect(!SoftwareGate.isEnabled(infoValue: nil, arguments: args, debugBuild: false))
    }

    @Test func buildSettingYesTurnsItOn() {
        for value: Any in ["YES", "yes", "TRUE", "1", true] {
            #expect(SoftwareGate.isEnabled(infoValue: value, arguments: [], debugBuild: false))
        }
    }

    @Test func offArgumentWinsInDebugOnly() {
        let args = ["app", SoftwareGate.debugLaunchArgument, SoftwareGate.debugOffArgument]
        #expect(!SoftwareGate.isEnabled(infoValue: "YES", arguments: args, debugBuild: true))
        #expect(SoftwareGate.isEnabled(infoValue: "YES", arguments: args, debugBuild: false),
                "a Release build must ignore the launch argument")
    }

    // MARK: The committed iOS project: one setting, the same in every configuration

    private static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.repo.appendingPathComponent(path), encoding: .utf8)
    }

    /// The app target's build configurations, by name.
    private func appConfigurations() throws -> [String: String] {
        let pbx = try read("ios/FirstLightiOS.xcodeproj/project.pbxproj")
        var out: [String: String] = [:]
        for line in pbx.split(separator: "\n") where line.contains("isa = XCBuildConfiguration")
            && line.contains("PRODUCT_BUNDLE_IDENTIFIER = app.firstlight.ios;") {
            let name = try #require(line.range(of: "name = ").map { line[$0.upperBound...] })
            out[String(name.prefix { $0 != ";" })] = String(line)
        }
        return out
    }

    @Test func flagIsOnInEveryAppConfiguration() throws {
        let configs = try appConfigurations()
        #expect(Set(configs.keys) == ["Debug", "Release"], "app configurations: \(configs.keys.sorted())")
        for (name, line) in configs {
            #expect(line.contains("FL_SOFTWARE_LIBRARY = YES;"), "\(name): \(line)")
            #expect(!line.contains("FL_SOFTWARE_LIBRARY = NO"), "\(name)")
        }
        // Release ships the BASIC ROM and the tapes only if the flag is on.
        #expect(configs["Release"]?.contains(#"FL_SHIP_SOFTWARE_FILES = "$(FL_SOFTWARE_LIBRARY)";"#) == true)
        // Debug keeps them for the Debug-only launch argument.
        #expect(configs["Debug"]?.contains("FL_SHIP_SOFTWARE_FILES = YES;") == true)
    }

    /// The iOS reader passes the launch arguments only in a DEBUG build.
    @Test func iOSReaderIgnoresArgumentsOutsideDebug() throws {
        let src = try read("ios/FirstLightiOS/SoftwareSheet.swift")
        let release = try #require(src.range(of: "#else")).upperBound
        let end = try #require(src.range(of: "#endif", range: release..<src.endIndex)).lowerBound
        let branch = src[release..<end]
        #expect(branch.contains("arguments: [], debugBuild: false"), "Release branch: \(branch)")
    }

    @Test func infoPlistCarriesTheFlag() throws {
        let plist = try read("ios/FirstLightiOS/Info.plist")
        #expect(plist.contains("<key>\(SoftwareGate.infoKey)</key><string>$(FL_SOFTWARE_LIBRARY)</string>"))
    }

    /// The rights gate is structural: the iOS app links only Apple1Core (whose
    /// bundle has no Integer BASIC ROM), copies the ROM and the tapes only
    /// when FL_SHIP_SOFTWARE_FILES is YES, and its last phase only ASSERTS
    /// that a flag-off app has none of them. Nothing is deleted after Xcode
    /// signs a bundle (that broke the package bundle's seal in round 3).
    @Test func iOSGateIsStructuralAndTheLastPhaseOnlyAsserts() throws {
        let pbx = try read("ios/FirstLightiOS.xcodeproj/project.pbxproj")
        #expect(pbx.contains("Rights gate: assert no Integer BASIC ROM or tapes (iOS)"))
        #expect(!pbx.contains("Rights gate: strip"))
        let phase = try #require(pbx.split(separator: "\n").first {
            $0.contains("name = \"Rights gate: assert") })
        for deletion in ["rm -f", "rm -rf", "rm \\\"", "unlink", "-delete"] {
            #expect(!phase.contains(deletion), "the gate phase must not delete (\(deletion))")
        }
        #expect(phase.contains("-name apple1basic.bin -o -name Tapes"))
        #expect(phase.contains("exit 1"))
        // The software copy is conditional and never deletes either.
        let copy = try #require(pbx.split(separator: "\n").first {
            $0.contains("name = \"Tapes + Integer BASIC ROM (Debug)") })
        #expect(copy.contains("if [ \\\"$FL_SHIP_SOFTWARE_FILES\\\" = \\\"YES\\\" ]; then"))
        #expect(!copy.contains("rm -rf \\\"$RES/Tapes\\\""))
        // Only the Apple1Core product is linked; Apple1Software never is.
        #expect(pbx.contains("productName = Apple1Core;"))
        #expect(!pbx.contains("productName = Apple1Software;"))
        let gen = try read("ios/gen_xcodeproj.py")
        #expect(gen.contains("common += ' FL_SOFTWARE_LIBRARY = YES;'"))
    }

    /// The script-made resource bundles are flat, resources-only folders (the
    /// shape of Apple's Settings.bundle): files at the bundle root, no
    /// Info.plist, no signature of their own (the app's seal covers them).
    /// The script writes no plist, copies flat, and removes an older build's
    /// plist and Resources/ folder.
    @Test func scriptMadeBundlesAreFlatWithoutInfoPlist() throws {
        let pbx = try read("ios/FirstLightiOS.xcodeproj/project.pbxproj")
        let copy = try #require(pbx.split(separator: "\n").first {
            $0.contains("name = \"Tapes + Integer BASIC ROM (Debug)") })
        #expect(!copy.contains("Info.plist\\\" <<PL"), "no heredoc writing an Info.plist")
        #expect(!copy.contains("CFBundle"), "no bundle keys written")
        #expect(!copy.contains("codesign"), "the script does not sign")
        #expect(copy.contains("RES=\\\"$B\\\""), "files go in the bundle root")
        #expect(!copy.contains("RES=\\\"$B/Resources\\\""))
        #expect(copy.contains("rm -rf \\\"$B/Info.plist\\\" \\\"$B/Resources\\\""))
        for f in ["board-copper", "board-silk", "board-power"] {
            #expect(copy.contains(f), "\(f)")
        }
        #expect(copy.contains("\\\"$RES/CRT.metallib\\\""))
        #expect(pbx.contains("first-light_FirstLight.bundle/CRT.metallib"))
        #expect(!pbx.contains("first-light_FirstLight.bundle/Resources/"))
    }

    /// The lookup helper finds a file in the SwiftPM layout (under Resources,
    /// tried first) and in a flat bundle (the iOS script-made layout).
    @Test func lookupFindsFilesUnderResourcesAndInAFlatBundle() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fl-flat-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func make(_ name: String, files: [String]) throws -> Bundle {
            let dir = root.appendingPathComponent(name)
            for f in files {
                let url = dir.appendingPathComponent(f)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try Data([1, 2, 3]).write(to: url)
            }
            return try #require(Bundle(url: dir))
        }
        let spm = try make("spm.bundle", files: ["Resources/board-silk.png", "Resources/Tapes/t.bin"])
        let flat = try make("flat.bundle", files: ["board-silk.png", "CRT.metallib", "Tapes/t.bin"])
        #expect(spm.firstLightURL(forResource: "board-silk", withExtension: "png", subdirectory: "Resources") != nil)
        #expect(spm.firstLightURL(forResource: "t", withExtension: "bin", subdirectory: "Resources/Tapes") != nil)
        #expect(flat.firstLightURL(forResource: "board-silk", withExtension: "png", subdirectory: "Resources") != nil)
        #expect(flat.firstLightURL(forResource: "CRT", withExtension: "metallib", subdirectory: "Resources") != nil)
        #expect(flat.firstLightURL(forResource: "t", withExtension: "bin", subdirectory: "Resources/Tapes") != nil)
        #expect(flat.firstLightURL(forResource: "missing", withExtension: "png", subdirectory: "Resources") == nil)
        // Only a Resources prefix falls back; other subdirectories do not.
        #expect(flat.firstLightURL(forResource: "t", withExtension: "bin", subdirectory: "Other") == nil)
    }

    /// The gate is iOS only: the Mac app still bundles all four ROMs (the
    /// Integer BASIC ROM now from its own Apple1Software target, which the
    /// FirstLight executable depends on) and the tapes (owner's rights
    /// decision pending for both platforms).
    @Test func macPackageResourcesUnchanged() throws {
        let pkg = try read("Package.swift")
        #expect(pkg.contains(#"resources: [.copy("Resources/ROMs")]"#))
        #expect(pkg.contains(#"resources: [.copy("Resources")]"#))
        #expect(pkg.contains(#"name: "Apple1Software","#))
        #expect(pkg.contains(#"dependencies: ["Apple1Core", "Apple1Software"],"#))
        #expect(TapeLibrary.binary("microchess") != nil, "tapes in the Mac/SwiftPM bundle")
        // Resources/Tapes/, looked up the way TapeLibrary does.
        let tapeBins = FirstLightResources.bundle.urls(forResourcesWithExtension: "bin",
                                                       subdirectory: "Resources/Tapes") ?? []
        let tapeTexts = FirstLightResources.bundle.urls(forResourcesWithExtension: "txt",
                                                        subdirectory: "Resources/Tapes") ?? []
        #expect(tapeBins.count >= 10 && tapeTexts.count >= 10,
                "Resources/Tapes/: \(tapeBins.count) .bin, \(tapeTexts.count) .txt")
        #expect((try? Apple1CoreROMProbe.basic()) == 4096)
        #expect((try? ROM.wozmon().count) == 256)
        #expect((try? ROM.wozaci().count) == 256)
        #expect(((try? ROM.characterROM().count) ?? 0) > 0)
        // The build script copies every bundle into the Mac app.
        let build = try read("Scripts/build-app.sh")
        for b in ["first-light_Apple1Core", "first-light_Apple1Software", "first-light_FirstLight"] {
            #expect(build.contains(#"cp -R "$BUILD_DIR/\#(b).bundle" "$APP/Contents/Resources/""#), "\(b)")
        }
    }

    // MARK: Shared tape library

    @Test func libraryAndHomebrewSplitTheTapesInOrder() {
        #expect(TapeLibrary.library.map(\.name) + TapeLibrary.homebrewTapes.map(\.name)
                == TapeLibrary.tapes.map(\.name))
        #expect(TapeLibrary.library.allSatisfy { !$0.homebrew })
        #expect(TapeLibrary.homebrewTapes.allSatisfy { $0.homebrew })
        #expect(TapeLibrary.library.first?.name == "Integer BASIC")
    }

    @Test func integerBASICIsTapeOne() {
        let tape = TapeLibrary.integerBASIC
        #expect(tape.name == "Integer BASIC")
        if case .integerBASIC = tape.kind {} else { Issue.record("kind: \(tape.kind)") }
    }

    /// The BASIC control's action, end to end: inserting tape #1 on a
    /// connected machine ends at Integer BASIC's ">" prompt.
    @Test func insertingIntegerBASICReachesThePrompt() {
        let c = MachineController()
        c.sound.enabled = false
        c.connectEverything()
        c.insert(TapeLibrary.integerBASIC)
        #expect(c.nowLoading == "Integer BASIC")
        var spins = 0
        while c.nowLoading != nil && spins < 100_000 { c.advanceLoad(); spins += 1 }
        for _ in 0..<600 {
            c.pumpAutoTypeForTesting()
            c.machine.run(cycles: Apple1.cyclesPerFrame)
        }
        let t = c.machine.terminal.transcript
        #expect(t.contains("E000R"), "transcript: \(t)")
        #expect(t.hasSuffix(">") || t.contains("\n>"), "transcript: \(t)")
    }

    // MARK: Mac views moved into the shared file render as before

    /// Offscreen render of the Mac's tape load toast (moved verbatim into
    /// TapeLoadingToast.swift) mid-load. With FL_RENDER_DIR set, writes the
    /// PNG there for a before/after pixel comparison.
    @Test func tapeLoadingToastRenders() throws {
        let c = MachineController()
        c.sound.enabled = false
        c.connectEverything()
        c.insert(TapeLibrary.tapes.first { $0.name == "Microchess" }!)
        for _ in 0..<60 { c.advanceLoad() }
        let view = TapeLoadingToast(controller: c).padding(20).background(Color.gray)
        let renderer = ImageRenderer(content: view.frame(width: 360, height: 80))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == 720)
        if let dir = ProcessInfo.processInfo.environment["FL_RENDER_DIR"] {
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("tape-toast.png"))
        }
        c.stopTape()
        // the Mac's chooser, which stays in CassetteDeckView.swift
        let chooser = ImageRenderer(content: TapeChooser(controller: c, dismiss: {})
            .background(Color.white).frame(width: 290, height: 520))
        chooser.scale = 2
        let chooserImage = try #require(chooser.cgImage)
        if let dir = ProcessInfo.processInfo.environment["FL_RENDER_DIR"] {
            let png = try #require(NSBitmapImageRep(cgImage: chooserImage).representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("tape-chooser.png"))
        }
    }
}

private enum Apple1CoreROMProbe {
    static func basic() throws -> Int { try ROM.integerBASIC().count }
}
