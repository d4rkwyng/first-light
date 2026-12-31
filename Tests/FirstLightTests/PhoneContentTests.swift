import Testing
import Foundation
import SwiftUI
import AppKit
import Apple1Core
@testable import FirstLight

/// What the iPhone and iPad app may hold (ios/gen_xcodeproj.py), and the
/// shared tape-library pieces its sheet uses.
@MainActor
@Suite(.serialized)
struct PhoneContentTests {

    private static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.repo.appendingPathComponent(path), encoding: .utf8)
    }

    /// A build phase of the committed iOS project, by the start of its name.
    private func phase(_ name: String) throws -> Substring {
        let pbx = try read("ios/FirstLightiOS.xcodeproj/project.pbxproj")
        return try #require(pbx.split(separator: "\n").first { $0.contains("name = \"\(name)") })
    }

    /// The iOS app links only Apple1Core, whose bundle has just the Woz Monitor
    /// and the character ROM; its last build phase fails on anything not on the
    /// list, and deletes nothing after Xcode signed a bundle.
    @Test func phoneAppHoldsOnlyLicensedContent() throws {
        let pbx = try read("ios/FirstLightiOS.xcodeproj/project.pbxproj")
        #expect(pbx.contains("productName = Apple1Core;"))
        #expect(!pbx.contains("Apple1Software;"))
        for file in ["apple1basic", "wozaci", "Resources/board-", "SoftwareGate"] {
            #expect(!pbx.contains(file), "\(file)")
        }
        let roms = try FileManager.default.contentsOfDirectory(
            atPath: Self.repo.appendingPathComponent("Sources/Apple1Core/Resources/ROMs").path)
        #expect(roms.filter { $0.hasSuffix(".bin") }.sorted() == ["charrom2513.bin", "wozmon.bin"])

        let check = try phase("Content check")
        #expect(check.contains("exit 1"))
        for deletion in ["rm -f", "rm -rf", "unlink", "-delete"] {
            #expect(!check.contains(deletion), "the check must not delete (\(deletion))")
        }
        let copy = try phase("Licensed tapes")
        #expect(TapeLibrary.phoneTapes.map { $0.name } == ["15 Puzzle", "Mandelbrot 65", "Microchess"])
        for tape in TapeLibrary.phoneTapes {
            guard case .binary(let file, _, _) = tape.kind else { Issue.record("\(tape.name)"); continue }
            #expect(check.contains("Tapes/\(file).bin") && copy.contains(file), "\(file)")
            let license = try read("ios/Licenses/\(#require(tape.license)).txt")
            #expect(license.contains("Permission is hereby granted, free of charge"), "\(file)")
        }
        // Microsoft BASIC is in this app only, with Microsoft's own license text
        #expect(check.contains("Tapes/microsoft-basic.bin") && copy.contains("Tapes/microsoft-basic.bin"))
        #expect(try read("ios/Licenses/microsoft-basic.txt").contains("Copyright (c) Microsoft Corporation."))
        #expect(MachineController().microsoftBASIC == nil, "not in the Mac app")
        #expect(try read("ios/Licenses/microchess.txt").contains("Copyright 1976 Peter Jennings benlo.com"))
    }

    /// The app says BASIC isn't included, and never where to find it.
    @Test func phoneAppNamesNoSourceOfTapes() throws {
        for file in ["CreditsView", "SoftwareSheet", "IOSRootView", "SettingsSheet"] {
            let source = try read("ios/FirstLightiOS/\(file).swift")
            for place in ["apple1software", "willegal", "applefritter", "d4rkwyng/first-light", "archive.org"] {
                #expect(!source.lowercased().contains(place), "\(file): \(place)")
            }
        }
        #expect(try read("ios/FirstLightiOS/SoftwareSheet.swift").contains("Integer BASIC isn't included"))
    }

    /// No step of the phone's tour needs a tape the phone doesn't have, and
    /// "Show me" finishes the cassette step.
    @Test func phoneTourUsesAnIncludedTape() throws {
        let steps = Tutorial.phoneSteps
        #expect(steps.count == 10)
        #expect(!steps.contains { ($0.title + $0.body).contains("BASIC") })
        let step = try #require(steps.first { $0.title.contains("cassette") })
        let c = MachineController()
        c.sound.enabled = false
        c.connectEverything()
        #expect(step.isComplete(c, "") == false)
        step.action?(c)
        #expect(c.nowLoading == "15 Puzzle")
        var spins = 0
        while c.nowLoading != nil && spins < 100_000 { c.advanceLoad(); spins += 1 }
        #expect(step.isComplete(c, "") == true)
    }

    /// The script-made resource bundles are flat, resources-only folders (the
    /// shape of Apple's Settings.bundle): files at the bundle root, no
    /// Info.plist, no signature of their own (the app's seal covers them).
    /// The script writes no plist, copies flat, and removes an older build's
    /// plist and Resources/ folder.
    @Test func scriptMadeBundlesAreFlatWithoutInfoPlist() throws {
        let pbx = try read("ios/FirstLightiOS.xcodeproj/project.pbxproj")
        let copy = try #require(pbx.split(separator: "\n").first {
            $0.contains("name = \"Licensed tapes") })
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

    /// The Mac app still bundles all four ROMs (Integer BASIC and the cassette
    /// interface from the Apple1Software target, which the FirstLight
    /// executable depends on) and every tape.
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
