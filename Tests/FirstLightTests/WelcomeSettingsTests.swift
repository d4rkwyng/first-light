import Testing
import Foundation
import SwiftUI
import AppKit
@testable import FirstLight
import Apple1Core

/// iOS parity round 3: the iOS "Operate It" tour (Tutorial.phoneSteps), the
/// settings persistence (BenchSettings), "Sound off" silencing the keyboard,
/// paste, and offscreen renders of the shared welcome card and tour panel
/// (written to FL_RENDER_DIR when set, for a before/after pixel comparison of
/// the Mac views).
@MainActor
@Suite(.serialized)
struct WelcomeSettingsTests {

    private func makeController() -> MachineController {
        let c = MachineController()
        c.sound.enabled = false
        return c
    }

    /// A private defaults domain per test, removed afterwards.
    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "FirstLightTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        try body(d)
    }

    private static let gatedWords = ["BASIC", "TAPE", "CASSETTE"]

    private func mentionsSoftware(_ step: TutorialStep) -> Bool {
        let text = (step.title + " " + step.body).uppercased()
        return Self.gatedWords.contains { text.contains($0) }
    }

    // MARK: The iOS tour

    @Test func flagOffTourHasNoBASICOrTapeSteps() {
        let steps = Tutorial.phoneSteps(softwareLibrary: false)
        #expect(steps.count == 9)
        for step in steps {
            #expect(!mentionsSoftware(step), "\(step.title)")
        }
        // and no step's action loads anything: run them all, in order
        let c = makeController()
        for step in steps { step.action?(c) }
        #expect(c.nowLoading == nil)
        #expect(c.insertedTapeName == nil)
    }

    @Test func flagOnTourAddsTheTwoBASICSteps() {
        let off = Tutorial.phoneSteps(softwareLibrary: false).map(\.title)
        let on = Tutorial.phoneSteps(softwareLibrary: true).map(\.title)
        #expect(on.count == off.count + 2)
        #expect(on.contains("Loading BASIC (the $75 upgrade)"))
        #expect(on.contains("Every kid's first program"))
        #expect(Set(off).isSubset(of: Set(on)))
    }

    @Test func onlyOperateItRunsOnThePhone() {
        let tracks = Tutorial.phoneTracks(softwareLibrary: false)
        #expect(tracks.map(\.track.name) == Tutorial.tracks.map(\.name))
        #expect(tracks.map(\.runsOnPhone) == [true, false, false])
    }

    @Test func phoneTourStartsAssembledWithThePowerOut() {
        let c = makeController()
        c.connectEverything()
        c.startTutorial(custom: Tutorial.phoneTracks(softwareLibrary: false)[0].track)
        #expect(c.tutorialStep == 0)
        #expect(c.tutorialSteps.count == Tutorial.phoneSteps(softwareLibrary: false).count)
        #expect(!c.powered)
        #expect(c.connected == Set(Peripheral.allCases).subtracting([.power]))
        #expect(c.essentialsPlaced)
        // step 2, Power: "Show me" plugs it in
        c.advanceTutorial()
        c.runStepAction()
        #expect(c.powered)
        // a Mac track afterwards is the Mac's own steps again
        c.startTutorial(track: 0)
        #expect(c.tutorialSteps.count == Tutorial.steps.count)
        #expect(c.tutorialSteps.first?.title == Tutorial.steps.first?.title)
    }

    @Test func pullTheCPUStepPullsAndTheNextSeatsIt() {
        let c = makeController()
        let steps = Tutorial.phoneSteps(softwareLibrary: false)
        let pull = steps.first { $0.title == "Pull the CPU" }!
        let seat = steps.first { $0.title == "Seat it again" }!
        pull.action?(c)
        #expect(c.powered && !c.placed.contains(.cpu))
        seat.action?(c)
        #expect(c.placed.contains(.cpu))
    }

    // MARK: Settings persistence

    @Test func freshDefaultsMatchAnUnconfiguredController() {
        withDefaults { d in
            let c = makeController()
            c.sound.enabled = true // makeController turned it off; the real default is on
            #expect(BenchSettings.load(from: d) == BenchSettings.values(of: c))
            #expect(BenchSettings.load(from: d) == BenchSettings.Values())
            #expect(BenchSettings.powerOnAtLaunch(in: d) == true)
            #expect(BenchSettings.tourOffered(in: d) == false)
        }
    }

    @Test func saveThenLoadRoundTrips() {
        withDefaults { d in
            let v = BenchSettings.Values(sound: false, keyClicks: false, persistentHum: true,
                                         flybackWhine: true, crtEffects: false,
                                         lightingEffects: false, turboFactor: 100)
            BenchSettings.save(v, to: d)
            #expect(BenchSettings.load(from: d) == v)
            let c = makeController()
            BenchSettings.apply(v, to: c)
            #expect(BenchSettings.values(of: c) == v)
            #expect(c.turboFactor == 100 && !c.crtEffects && c.flybackWhine && c.sound.persistentHum)
        }
    }

    @Test func sharedKeysAreTheMacKeys() {
        #expect(BenchSettings.Key.powerOnAtLaunch == "powerOnAtLaunch")
        #expect(BenchSettings.Key.tourOffered == "tourOffered")
    }

    /// Fault injection: what is stored is wrong-typed, out of range or
    /// garbage. Reading must fall back to the default, never invent a value.
    @Test func badStoredValuesReadAsDefaults() {
        withDefaults { d in
            d.set("maybe", forKey: BenchSettings.Key.sound)
            d.set(Data([1, 2, 3]), forKey: BenchSettings.Key.crtEffects)
            d.set(7, forKey: BenchSettings.Key.keyClicks)       // a number but not 0/1
            d.set(7, forKey: BenchSettings.Key.turboFactor)     // not a menu speed
            d.set(["x"], forKey: BenchSettings.Key.lightingEffects)
            d.set("", forKey: BenchSettings.Key.powerOnAtLaunch)
            #expect(BenchSettings.load(from: d) == BenchSettings.Values())
            #expect(BenchSettings.powerOnAtLaunch(in: d) == true)
            d.set(10.5, forKey: BenchSettings.Key.turboFactor)
            #expect(BenchSettings.turbo(in: d) == 1)
            d.set("abc", forKey: BenchSettings.Key.turboFactor)
            #expect(BenchSettings.turbo(in: d) == 1)
        }
    }

    @Test func launchArgumentStringsAreRead() {
        withDefaults { d in
            // `-tourOffered YES` / `-turboFactor 10` arrive as strings
            d.set("YES", forKey: BenchSettings.Key.tourOffered)
            d.set("10", forKey: BenchSettings.Key.turboFactor)
            d.set("NO", forKey: BenchSettings.Key.powerOnAtLaunch)
            #expect(BenchSettings.tourOffered(in: d))
            #expect(BenchSettings.turbo(in: d) == 10)
            #expect(!BenchSettings.powerOnAtLaunch(in: d))
        }
    }

    @Test func anOutOfRangeTurboIsNotWritten() {
        withDefaults { d in
            BenchSettings.save(BenchSettings.Values(turboFactor: 10), to: d)
            BenchSettings.save(BenchSettings.Values(turboFactor: 7), to: d)
            #expect(BenchSettings.turbo(in: d) == 10)
        }
    }

    // MARK: Sound

    @Test func soundOffSilencesKeyClicks() {
        let c = MachineController()
        c.connectEverything()
        BenchSettings.apply(BenchSettings.Values(sound: false), to: c)
        #expect(c.sound.enabled == false)
        let before = c.sound.clicksVoiced
        c.typeKey(0x41)
        _ = c.handle(keyCode: 0, characters: "B", command: false)
        #expect(c.sound.clicksVoiced == before, "Sound off: no click reaches the player")
        BenchSettings.apply(BenchSettings.Values(sound: true, keyClicks: false), to: c)
        c.typeKey(0x41)
        #expect(c.sound.clicksVoiced == before, "Key Clicks off: none either")
        BenchSettings.apply(BenchSettings.Values(sound: true, keyClicks: true), to: c)
        c.typeKey(0x41)
        _ = c.handle(keyCode: 0, characters: "B", command: false)
        #expect(c.sound.clicksVoiced == before + 2, "both on: each key clicks")
        c.sound.enabled = false
        c.sound.stopLoops()
        #expect(!c.sound.flybackRunning)
    }

    // MARK: Paste

    private func typeOut(_ c: MachineController, frames: Int = 400) {
        for _ in 0..<frames {
            c.pumpAutoTypeForTesting()
            c.machine.run(cycles: Apple1.cyclesPerFrame)
        }
    }

    @Test func pasteTypesIntoAPoweredMachine() {
        let c = makeController()
        c.connectEverything()
        c.machine.run(cycles: 200_000)
        c.paste(text: "ff00.ff0f\n")   // lowercase is typed as uppercase
        typeOut(c)
        #expect(c.machine.terminal.transcript.contains("FF00: D8 58 A0 7F"))
    }

    @Test func pasteIntoAnUnpoweredMachineTypesNothing() {
        let c = makeController()
        c.connectEverything()
        c.disconnect(.power)
        c.paste(text: "FF00.FF0F\n")
        c.connect(.power)
        c.machine.run(cycles: 200_000)
        typeOut(c, frames: 60)
        #expect(!c.machine.terminal.transcript.contains("FF00"))
    }

    // MARK: Renders

    private func render<V: View>(_ name: String, _ view: V, _ size: CGSize) throws {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2
        let image = try #require(renderer.cgImage, "\(name) did not render")
        #expect(image.width == Int(size.width * 2))
        if let dir = ProcessInfo.processInfo.environment["FL_RENDER_DIR"] {
            let rep = NSBitmapImageRep(cgImage: image)
            let png = try #require(rep.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    /// The Mac's welcome card and tour panel, built exactly as ContentView
    /// builds them. Uses only API that existed before round 3, so the same
    /// function renders the base tree for the pixel comparison.
    @Test func macWelcomeAndTourPanelRender() throws {
        try render("mac-welcome", WelcomeCard(takeTour: {}, explore: {}, showGallery: {}, powerUp: {}),
                   CGSize(width: 1000, height: 640))
        let c = makeController()
        c.startTutorial(track: 0)
        try render("mac-tour-step1", TutorialPanel(controller: c).background(Color.gray),
                   CGSize(width: 900, height: 120))
        c.advanceTutorial()
        try render("mac-tour-step2", TutorialPanel(controller: c).background(Color.gray),
                   CGSize(width: 900, height: 120))
        c.startTutorial(track: 1)
        try render("mac-hood-step1", TutorialPanel(controller: c).background(Color.gray),
                   CGSize(width: 900, height: 120))
    }

    @Test func compactWelcomeAndTourPanelRender() throws {
        try render("ios-welcome-content", WelcomeContent(takeTour: {}, powerUp: {}, padding: 24,
                                                         secondaryFontSize: 16).background(Color.black),
                   CGSize(width: 390, height: 620))
        let c = makeController()
        c.startTutorial(custom: Tutorial.phoneTracks(softwareLibrary: false)[0].track)
        try render("ios-tour-step1", TutorialPanel(controller: c, compact: true),
                   CGSize(width: 380, height: 150))
    }
}
