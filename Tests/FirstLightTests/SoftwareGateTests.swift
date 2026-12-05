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

    // MARK: The committed iOS project: OFF in every configuration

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

    @Test func flagIsOffInEveryAppConfiguration() throws {
        let configs = try appConfigurations()
        #expect(Set(configs.keys) == ["Debug", "Release"], "app configurations: \(configs.keys.sorted())")
        for (name, line) in configs {
            #expect(line.contains("FL_SOFTWARE_LIBRARY = NO;"), "\(name): \(line)")
            #expect(!line.contains("FL_SOFTWARE_LIBRARY = YES"), "\(name)")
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

    @Test func releaseStripsTheGatedFilesAndTheGeneratorMatches() throws {
        let pbx = try read("ios/FirstLightiOS.xcodeproj/project.pbxproj")
        #expect(pbx.contains("Rights gate: strip Integer BASIC ROM and tapes (iOS)"))
        #expect(pbx.contains("rm -f \\\"$CORE/apple1basic.bin\\\""))
        for kept in ["wozmon", "wozaci", "charrom2513"] {
            #expect(!pbx.contains("rm -f \\\"$CORE/\(kept).bin\\\""), "\(kept).bin is never stripped")
        }
        let gen = try read("ios/gen_xcodeproj.py")
        #expect(gen.contains("common += ' FL_SOFTWARE_LIBRARY = NO;'"))
    }

    /// The gate is iOS only: the Mac app still bundles the BASIC ROM and the
    /// tapes (owner's rights decision pending for both platforms).
    @Test func macPackageResourcesUnchanged() throws {
        let pkg = try read("Package.swift")
        #expect(pkg.contains(#"resources: [.copy("Resources/ROMs")]"#))
        #expect(pkg.contains(#"resources: [.copy("Resources")]"#))
        #expect(TapeLibrary.binary("microchess") != nil, "tapes in the Mac/SwiftPM bundle")
        #expect((try? Apple1CoreROMProbe.basic()) == 4096)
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
