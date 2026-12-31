import Foundation
import Observation
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import Apple1Core

/// A set of chips that can be seated on the bare board. The Byte Shop's
/// $666.66 Apple-1s came fully assembled, but Apple sold bare boards to
/// hobbyists too — the tour starts you from one.
enum ChipGroup: String, CaseIterable, Identifiable {
    case cpu, pia, ramW, ramX, proms, video

    var id: String { rawValue }
    var payload: String { "chip.\(rawValue)" }

    /// Bank X is the period RAM upgrade — everything else is required.
    var essential: Bool { self != .ramX }

    var name: String {
        switch self {
        case .cpu: "MOS 6502 CPU"
        case .pia: "6820 PIA"
        case .ramW: "4 KB RAM — bank W"
        case .ramX: "4 KB RAM — bank X"
        case .proms: "Woz Monitor PROMs"
        case .video: "Terminal chip set"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .pia: "arrow.left.arrow.right"
        case .ramW: "memorychip.fill"
        case .ramX: "memorychip"
        case .proms: "text.book.closed"
        case .video: "tv.and.mediabox"
        }
    }

    var blurb: String {
        switch self {
        case .cpu:
            "The $25 processor, in white ceramic with a gold lid. Pull it "
            + "(double-click) and the machine is a very flat doorstop."
        case .pia:
            "The machine's only I/O chip — keyboard in, display out. It "
            + "sits beside the 6502."
        case .ramW:
            "Eight MK4096 DRAMs — the base 4 KB at $0000 the machine "
            + "needs to think at all."
        case .ramX:
            "The upgrade: 4 KB more at $E000. This is where Integer "
            + "BASIC loads — no bank X, no BASIC."
        case .proms:
            "Two little PROMs holding all 256 bytes of the Woz Monitor. "
            + "No PROMs, no prompt."
        case .video:
            "Woz's TV terminal: shift registers, the 2513 character "
            + "generator, sync logic and the crystal. The top of the board."
        }
    }
}

/// A peripheral that can be dragged from the shelf onto the board.
enum Peripheral: String, CaseIterable, Identifiable {
    case power, keyboard, display, aciCard

    var id: String { rawValue }

    var name: String {
        switch self {
        case .power: "Power Supply"
        case .keyboard: "ASCII Keyboard"
        case .display: "Video Monitor"
        case .aciCard: "Cassette Interface"
        }
    }

    var symbol: String {
        switch self {
        case .power: "bolt.fill"
        case .keyboard: "keyboard"
        case .display: "tv"
        case .aciCard: "memorychip"
        }
    }

    var blurb: String {
        switch self {
        case .power:
            "Two transformers — the Apple-1 shipped without them. You bought "
            + "your own, like everything else but the board."
        case .keyboard:
            "A parallel ASCII keyboard (most used the Datanetics). Uppercase "
            + "only — there is no lowercase anywhere in this machine."
        case .display:
            "Any cheap TV or composite monitor. Woz putting the terminal ON "
            + "the board is what made the Apple-1 revolutionary."
        case .aciCard:
            "The Apple Cassette Interface ($75) plugs into the expansion "
            + "slot. It is only needed WHILE loading - once a tape is in "
            + "RAM you can pull the card and the program keeps running. "
            + "Only power loss erases RAM."
        }
    }
}

/// Owns the emulated Apple-1, what's plugged into it, and the per-chip
/// activity glow. Clocks the machine at 60 fps × 17,045 cycles — real time
/// for a 1.023 MHz 6502 — but only once power is connected.
@MainActor
@Observable
final class MachineController {
    /// Board regions that light up with bus activity.
    enum Region: Hashable {
        case cpu, ramW, ramX, rom, pia, video
    }

    let machine: Apple1
    let sound = SoundEngine()
    /// How a "this would discard your BASIC program" question is put to the
    /// user; tests replace it. See LiveMemory.swift.
    @ObservationIgnored var discardPrompt: (DiscardReason) -> DiscardChoice = {
        MachineController.askAboutDiscard($0)
    }
    /// What "Save Machine State…" does in that question; tests replace it.
    @ObservationIgnored var stateSaver: (MachineController) -> Bool = { $0.saveSnapshot() }
    private(set) var frame = 0
    private(set) var connected: Set<Peripheral> = []
    private(set) var placed: Set<ChipGroup> = Set(ChipGroup.allCases)
    private(set) var glow: [Region: Double] = [:]
    var hoverInfo: String?
    /// iOS: the part a tap picked out. Its text is in `hoverInfo`.
    private(set) var touched: TouchedPart?
    func touch(_ part: TouchedPart) { touched = part; hoverInfo = part.info }
    /// Does nothing unless a tap picked a part out, so never on the Mac.
    func clearTouch() {
        guard touched != nil else { return }
        touched = nil
        hoverInfo = nil
    }
    /// Set while a shelf row is hovered — the board highlights the match.
    var highlightedGroup: ChipGroup?
    var highlightedPeripheral: Peripheral?
    var welcomeRequested = false
    /// Debug: overlays extracted footprints (red) vs drawn parts (green).
    var showAudit = false
    var galleryRequested = false
    var customTapeRequested = false
    var referenceRequested = false
    var paletteRequested = false

    /// True while any sheet/dialog is up — the machine must stop
    /// swallowing keystrokes so the UI can have them.
    var uiHasKeyboard: Bool {
        paletteRequested || referenceRequested || galleryRequested
            || customTapeRequested || welcomeRequested || recordRequested
            || aciInspectRequested
    }

    /// Authentic load speed: the real ACI bus load — type C100R + the range,
    /// the bit-true FSK plays in real time (~30 s for BASIC) while the bytes
    /// arrive off the bus, then run. OFF by default — a first tape shouldn't
    /// cost a stranger 30 seconds; the purists turn it on (Cassettes menu)
    /// to feel 1976 for real.
    var authenticLoads = false

    /// Cassette loading theater: name of the tape in the deck, or nil.
    private(set) var nowLoading: String?
    private var loadStartFrame = 0
    /// Whatever cassette currently sits in the deck (after loading too).
    private(set) var insertedTapeName: String?

    func ejectTape() {
        cancelCustomDecode()
        insertedTapeName = nil
        lastTape = nil
        lastCustomLoad = nil
        afterTapeCommand = nil
        sound.chipEject()
    }

    // Manual transport (the deck's keys are real)
    private var lastTape: Tape?
    private var lastCustomLoad: (name: String, data: Data, isBin: Bool, basic: BASICDialect?)?

    /// PLAY: run the inserted cassette again, tape sound and all.
    func playInsertedTape() {
        ensure6502()
        if let tape = lastTape {
            insert(tape)
        } else if let custom = lastCustomLoad {
            stageCustom(name: custom.name, file: custom.name, data: custom.data,
                        isBin: custom.isBin, basic: custom.basic)
        }
    }

    /// STOP: kill a load mid-transfer — the bytes never arrive,
    /// exactly like stopping a real tape too early.
    func stopTape() {
        guard nowLoading != nil || customDecode != nil else { return }
        cancelInFlightLoad() // also flushes the queued run command (L3)
        sound.chipEject()
    }

    /// REW: counter back to 000 with a transport whirr.
    func rewindTape() {
        tapeCounter = 0
        sound.transportWhirr()
    }

    /// F.F: spin the counter forward a bit.
    func fastForwardTape() {
        tapeCounter += 47
        sound.transportWhirr()
    }
    private var loadTotalFrames = 1   // deck duration in frames at 1× speed
    private var loadFramesLeft = 0    // counts down by `loadSpeed` each tick
    private var pendingLoad: (() -> Void)?
    var loadProgress: Double {
        guard nowLoading != nil else { return 0 }
        return max(0, min(1, 1 - Double(loadFramesLeft) / Double(max(1, loadTotalFrames))))
    }

    /// True while the running load was STAGED as an authentic real-time one.
    private var stagedAuthentic = false

    /// Frames an in-flight load advances per tick — and how fast the CPU runs
    /// WHILE it loads, so the authentic ACI bus read (which decodes the FSK in
    /// CPU cycles) stays in lock-step with the deck timer. Recomputed every
    /// frame: cranking CPU Speed, or dropping the real-time toggle mid-load,
    /// speeds the load that's already running up, not just the next one.
    /// The 12× fast-forward applies ONLY to an authentic-staged load whose
    /// real-time toggle was dropped mid-flight — a quick-staged load already
    /// has its short ~3 s theater (170 frames) and must play it out, or the
    /// deck whirr gets chopped after a fraction of a second.
    var loadSpeed: Int {
        stagedAuthentic && !authenticLoads ? max(12, turboFactor)
                                           : max(1, turboFactor)
    }

    /// Stage a cassette: machine assembles, the deck spins for ~3 s with
    /// the FSK warble, then `action` performs the actual load.
    /// Authentic ACI load: arm the tape on the bus, drive the real
    /// ROM with typed commands, and run the program when the tape ends.
    private func stageAuthenticACILoad(name: String, bytes: [UInt8],
                                       load: Int, run: String) {
        cancelCustomDecode() // this load supersedes a recording still decoding
        // Load the machine AS-IS: a cassette can't re-seat chips you pulled
        // (if essentials are missing it fails like the real hardware). The
        // connects below are just plugging cables — power, display, the ACI.
        connect(.power); connect(.display); connect(.keyboard)
        connect(.aciCard)
        reset() // a clean wozmon prompt before C100R (place() no longer resets)
        nowLoading = name
        loadStartFrame = frame
        tapeCounter = 0
        insertedTapeName = name
        ranLoadedProgram = load < 0xE000 // a binary runs low-mem; BASIC at $E000 doesn't
        // 6 s leader: the real wozaci ROM writes a ~3.4 s sync header before it
        // listens, so a shorter leader never locks on (the load silently fails
        // after ~30 s). MUST match the audio's 6 s — it's the same signal.
        machine.armTape(bytes: bytes, leaderSeconds: 6.0)
        let duration = sound.tapePlay(bytes: bytes, authentic: true)
        stagedAuthentic = true
        loadTotalFrames = max(1, Int(duration * 60))
        loadFramesLeft = loadTotalFrames
        pendingLoad = nil
        afterTapeCommand = run
        autoType(String(format: "C100R\n%X.%XR\n",
                        load, load + bytes.count - 1))
    }

    @ObservationIgnored private var afterTapeCommand: String?

    private func stageLoad(name: String, bytes: [UInt8],
                           _ action: @escaping () -> Void) {
        cancelCustomDecode() // a newer load supersedes a recording still decoding
        // Load the machine AS-IS — don't re-seat chips the user pulled.
        connect(.power); connect(.display); connect(.keyboard)
        connect(.aciCard)
        nowLoading = name
        loadStartFrame = frame
        tapeCounter = 0
        insertedTapeName = name
        // T1: the deck plays the tape's REAL waveform — the duration is
        // however long those bytes take at the ACI's actual bit rate
        let duration = sound.tapePlay(bytes: bytes, authentic: authenticLoads)
        stagedAuthentic = authenticLoads
        loadTotalFrames = authenticLoads ? max(1, Int(duration * 60)) : 170
        loadFramesLeft = loadTotalFrames
        pendingLoad = action
    }

    /// Advance an in-flight cassette load at the current `loadSpeed`, firing
    /// the deposit (or the authentic RUN command) the frame it completes.
    /// Pulled out of tick() so a mid-load speed change lands next frame.
    func advanceLoad() {
        guard nowLoading != nil else { return }
        loadFramesLeft -= loadSpeed
        if frame % 6 == 0 { tapeCounter += 1 } // the deck's mechanical counter
        guard loadFramesLeft <= 0 else { return }
        nowLoading = nil
        sound.tapeStop()
        let action = pendingLoad
        pendingLoad = nil
        action?()
        if let run = afterTapeCommand {
            afterTapeCommand = nil
            autoType(run + "\n")
        }
    }
    /// True while the screen lives in its own (monitor-styled) window.
    var screenDetached = false

    /// True while the keyboard floats in its own window.
    var keyboardDetached = false

    /// Full-screen display mode: just the Apple-1's picture.
    /// In: ⌘F or double-click the tube. Out: same, or ESC twice.
    var fullScreenDisplay = false
    private var lastEscFrame = -100

    /// 20 Hz heartbeat for ambient animation (reel spin, glow pulse,
    /// key flash). Views observe THIS, not `frame`, so the 60 Hz tick
    /// doesn't re-render the world three times more than needed.
    private(set) var pulseFrame = 0

    /// Frame at which mains power last came on (drives CRT warm-up).
    private(set) var poweredFrame: Int?

    /// 0...1 — how warmed-up the tube's phosphor is. Both the machine
    /// powering up and the monitor's own switch restart the warm-up.
    private(set) var crtWarmth: Double = 0

    private func updateWarmth() {
        var warmth: Double = 0
        if powered, let on = poweredFrame {
            warmth = min(1, Double(frame - on) / 110)
            if let monitorOn = monitorOnFrame {
                warmth = min(warmth, min(1, Double(frame - monitorOn) / 110))
            }
            warmth = max(0, warmth)
        }
        if abs(warmth - crtWarmth) > 0.02 || (warmth == 0) != (crtWarmth == 0)
            || (warmth == 1) != (crtWarmth == 1) {
            crtWarmth = warmth
        }
    }

    /// Advance the phosphor one frame. Whenever a cell's character CHANGES —
    /// cleared, overwritten, or scrolled — its outgoing glyph is shed as a
    /// fresh ghost that then decays, so moving/scrolling text leaves a brief
    /// trail (not just a clear-screen fade). Sets `phosphorActive` while any
    /// cell is mid-fade. Off (and cleared) outside CRT-effects mode / dark tube.
    private func updatePhosphor() {
        guard crtEffects, powered, placed.contains(.video) else {
            if phosphorActive {
                for i in phosphorGlow.indices { phosphorGlow[i] = 0 }
                phosphorActive = false
            }
            phosphorWasOn = false
            return
        }
        let screen = machine.terminal.screen
        if !phosphorWasOn { // just enabled: adopt the screen, don't ghost the diff
            for i in screen.indices { phosphorPrev[i] = screen[i] }
            phosphorWasOn = true
        }
        var fading = false
        for i in screen.indices {
            if screen[i] != phosphorPrev[i] {       // content changed here
                if phosphorPrev[i] != 0x20 {        // shed the departing glyph
                    phosphorGlyph[i] = phosphorPrev[i]
                    phosphorGlow[i] = 1
                }
                phosphorPrev[i] = screen[i]
            }
            if phosphorGlow[i] > 0 {
                phosphorGlow[i] *= 0.82 // ~¼-second fade — authentic P1 persistence
                if phosphorGlow[i] < 0.05 { phosphorGlow[i] = 0 } else { fading = true }
            }
        }
        phosphorActive = fading
    }

    /// All board lighting theater — power-net surge/pulse and the
    /// chip activity glow — behind one switch.
    var lightingEffects = true

    /// CRT effects (curvature, scanlines, bloom, warm-up). Off = a
    /// clean, crisp display: the showcase becomes a plain emulator.
    var crtEffects = true

    enum CPUVariant: String { case mos6502, m6800 }

    /// The processor in the socket. Swapping to the 6800 populates the
    /// dotted-box parts and the (6800 ONLY) 7404 — and the machine
    /// goes silent, authentically: no 6800 firmware was ever written.
    var cpuVariant: CPUVariant = .mos6502 {
        didSet {
            guard cpuVariant != oldValue else { return }
            cancelInFlightLoad() // a swap aborts any load in progress
            clearCrashState()
            machine.clearTerminal()
            machine.reset()
            displayRevision += 1
        }
    }

    var populate6800: Bool { cpuVariant == .m6800 }

    /// Put the 6502 back in the socket. A no-op when it's already there;
    /// from the 6800 what-if, the didSet flushes load/crash state and resets.
    /// Called by every user action that means "run 6502 software" so the
    /// what-if can never strand a load or swallow keystrokes.
    func ensure6502() { cpuVariant = .mos6502 }

    /// Abort any cassette load in progress and flush the autotype queue —
    /// the shared cleanup behind reset/power-off/STOP/processor-swap.
    private func cancelInFlightLoad() {
        cancelCustomDecode()
        autoTypeQueue.removeAll()
        if nowLoading != nil { sound.tapeStop() }
        nowLoading = nil
        pendingLoad = nil
        afterTapeCommand = nil
        machine.disarmTape() // the ACI must not keep hearing a cancelled tape
        // A cancelled load strands the CPU polling the ACI ROM: that is no
        // longer a loaded program, so let the crash heuristic report it
        // (mirrors the save rule at encodeBenchState).
        if machine.aciActive { ranLoadedProgram = false }
    }

    /// Clear the "ran into garbage" crash heuristic.
    private func clearCrashState() {
        silentLowFrames = 0
        if looksCrashed { looksCrashed = false }
    }

    /// T5: CPU speed multiplier. 1 = the authentic 1.023 MHz (default);
    /// 10/100 = the modern impatience valve. The display governor is
    /// measured in CPU cycles, so under turbo the on-screen crawl speeds
    /// up too — which is the whole point for print-heavy programs. (Real
    /// hardware held 60 cps via the 60 Hz video field regardless of clock;
    /// turbo is an intentional anachronism, like the 100× clock itself.)
    var turboFactor = 1

    /// T9: the CRT's 15.7 kHz whine — authentic, optional, default off
    /// (it is genuinely irritating, which is the point).
    var flybackWhine = false

    /// T9: the deck's mechanical 3-digit counter.
    private(set) var tapeCounter = 0

    /// The monitor's own power switch (independent of machine power).
    /// Switching it on re-warms the tube, like any real CRT.
    var monitorOn = true {
        didSet {
            if monitorOn && !oldValue { monitorOnFrame = frame }
            if !monitorOn && oldValue { monitorOffFrame = frame }
        }
    }
    private var monitorOnFrame: Int?
    private(set) var monitorOffFrame: Int?

    /// Monitor front-panel controls (the knobs actually work).
    var crtBrightness: Double = 0   // -1...1
    var crtContrast: Double = 0    // -1...1
    var vHold: Double = 0          // far off center = the picture rolls

    /// Clicking the fact bar skips ahead in the rotation.
    private(set) var factOffset = 0
    func previousFact() {
        factOffset -= 1
    }

    func nextFact() { factOffset += 1 }

    /// Which fact the info bar shows. `factOffset` goes negative when the
    /// user steps back, and Swift's `%` keeps the dividend's sign, so a
    /// plain `% count` could index -1 and trap. Always lands in 0..<count.
    static func factIndex(frame: Int, offset: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let r = (frame / 900 + offset) % count
        return r < 0 ? r + count : r
    }

    /// Bumped only when the CRT content (or cursor blink) changes, so the
    /// terminal canvas doesn't redraw 60 times a second for nothing.
    private(set) var displayRevision = 0
    private(set) var cursorVisible = true
    private var lastTerminalRevision = -1

    /// T7: per-cell phosphor persistence. When a character is cleared or
    /// scrolled away, its cell keeps glowing and fades over ~¼ second, so the
    /// old text lingers as a ghost — the way a P1 green tube actually decayed.
    /// `@ObservationIgnored`: the canvas redraws via `displayRevision`, not by
    /// observing these hot per-frame arrays. Only live in CRT-effects mode.
    @ObservationIgnored private(set) var phosphorGlow =
        [Double](repeating: 0, count: Terminal.columns * Terminal.rows)
    @ObservationIgnored private(set) var phosphorGlyph =
        [UInt8](repeating: 0x20, count: Terminal.columns * Terminal.rows)
    @ObservationIgnored private var phosphorPrev =
        [UInt8](repeating: 0x20, count: Terminal.columns * Terminal.rows)
    @ObservationIgnored private var phosphorActive = false
    @ObservationIgnored private var phosphorWasOn = false

    // Tutorial state
    private(set) var tutorialStep: Int?
    private(set) var tutorialTrack = 0
    /// A track that is not one of `Tutorial.tracks` (the iOS "Operate It",
    /// `Tutorial.phoneSteps`); nil while a Mac track, or none, is running.
    private(set) var customTutorial: TutorialTrack?
    var tutorialSteps: [TutorialStep] { customTutorial?.steps ?? Tutorial.tracks[tutorialTrack].steps }
    private(set) var stepComplete = false
    private var transcriptMark = 0

    private var timer: Timer?
    private var keyMonitor: Any?
    private var videoChars = 0
    private var autoTypeQueue: [UInt8] = []
    @ObservationIgnored private var silentLowFrames = 0
    /// True while a program WE loaded/ran is executing — it legitimately lives
    /// below $E000 and may sit in a keyboard-poll loop (Microchess, Lunar
    /// Lander…) or grind on a long compute (Mandelbrot). Suppresses the crash
    /// heuristic, which is only meant for the user manually jumping into garbage.
    @ObservationIgnored private var ranLoadedProgram = false

    /// True when the CPU has been executing low memory with no output for
    /// a couple of seconds — the classic "ran garbage, hit BRK, looping
    /// through the zero vector" crash. Real Apple-1s did exactly this.
    private(set) var looksCrashed = false

    var essentialsPlaced: Bool {
        ChipGroup.allCases.filter(\.essential).allSatisfy(placed.contains)
    }
    /// Mains makes the board live; what happens next depends on which
    /// chips are seated — each absence fails like the real hardware.
    var powered: Bool { connected.contains(.power) }
    var running: Bool { powered && placed.contains(.cpu) }

    init() {
        machine = try! Apple1()
        machine.displayCyclesPerChar = Apple1.cyclesPerFrame
        machine.onDisplay = { [weak self] _ in
            MainActor.assumeIsolated { self?.videoChars += 1 }
        }
    }

    func start() {
        guard timer == nil else { return }
        // .common, not just .default: otherwise the machine, the cursor and
        // the deck freeze while a menu is open or a window/knob is dragged,
        // and the tape audio (which keeps playing) drifts from the load.
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { _ in
            MainActor.assumeIsolated { self.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        #if canImport(AppKit)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // NSEvent is not Sendable; lift out the plain values first.
            let keyCode = event.keyCode
            let characters = event.characters
            let command = event.modifierFlags.contains(.command)
            let isRepeat = event.isARepeat
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                // A text field (the Scope's hex address, the palette, a save
                // panel's name) or any modal owns its typing — and its key
                // repeats. Only what is left goes to the Apple-1.
                let responder = NSApp.keyWindow?.firstResponder
                guard MachineController.apple1MayTakeKeys(
                    uiHasKeyboard: self.uiHasKeyboard,
                    modalUp: NSApp.modalWindow != nil,
                    textInputFocused: responder is NSText) else { return false }
                return self.handle(keyCode: keyCode, characters: characters,
                                   command: command, isRepeat: isRepeat)
            }
            return consumed ? nil : event
        }
        #endif // iOS: hardware keys arrive through the app's key-capture view
    }

    private func tick() {
        if running && cpuVariant == .mos6502 {
            // The app "typing" for the tutorial, at a human ~20 cps.
            if !autoTypeQueue.isEmpty, frame % 3 == 0 {
                machine.press(autoTypeQueue.removeFirst())
            }
            // While a tape loads, the CPU runs at the same rate the deck timer
            // advances (loadSpeed), so the authentic ACI read finishes exactly
            // as the timer does — cranking speed mid-load stays coherent.
            machine.run(cycles: Apple1.cyclesPerFrame
                        * (nowLoading != nil ? loadSpeed : turboFactor))
            let activity = machine.takeActivity()
            // The CPU is always fetching; everything else fades unless the
            // bus actually touched it this frame.
            update(.cpu, 1.0)
            update(.ramW, Double(activity.ramW) / 2000)
            update(.ramX, Double(activity.ramX) / 2000)
            update(.rom, Double(activity.rom) / 2000)
            update(.pia, Double(activity.pia) / 60)
            update(.video, Double(videoChars))
            // Crash heuristic: ROM/BASIC live at $E000+, so a quiet CPU
            // below that is running garbage, not waiting for input. An
            // in-flight tape load is exempt: the authentic path spends the
            // whole tape silently inside the ACI ROM at $C100.
            if nowLoading == nil && !ranLoadedProgram
                && machine.pc < 0xE000 && videoChars == 0
                // Microsoft BASIC, started again by hand after a RESET
                && !(machine.ramCardInstalled && Apple1.ramCardRange.contains(machine.pc)) {
                silentLowFrames += 1
                if silentLowFrames == 121 { looksCrashed = true }
            } else {
                clearCrashState()
            }
            videoChars = 0
        } else {
            for key in glow.keys { glow[key] = max(0, (glow[key] ?? 0) - 0.1) }
        }
        // The cursor blink comes from the terminal hardware — it keeps
        // blinking even with the CPU pulled, and dies with the video set.
        advanceLoad()
        sound.flybackSet(flybackWhine && powered && monitorOn
                         && connected.contains(.display))

        // A rolling picture or a warming tube needs continuous redraws
        if abs(vHold) > TerminalView.vHoldLock || (powered && crtEffects && crtWarmth < 1) {
            displayRevision += 1
        }
        // Phosphor ghosts: keep redrawing while anything is fading (and on the
        // frame the last ghost clears, so it doesn't freeze mid-fade).
        let wasFading = phosphorActive
        updatePhosphor()
        if phosphorActive || wasFading { displayRevision += 1 }
        if frame % 3 == 0 { pulseFrame = frame }
        updateWarmth()
        let blink = powered && placed.contains(.video) && (frame / 15) % 2 == 0
        if machine.terminal.revision != lastTerminalRevision || blink != cursorVisible {
            lastTerminalRevision = machine.terminal.revision
            if cursorVisible != blink { cursorVisible = blink }
            displayRevision += 1
        }
        if let step = tutorialStep, !stepComplete {
            let new = String(machine.terminal.transcript.dropFirst(transcriptMark))
            if tutorialSteps[step].isComplete(self, new) { stepComplete = true }
        }
        frame += 1 // invalidates observers → redraw
    }

    // MARK: Tutorial

    /// Starting a tour power-cycles the bench, which erases memory: ask first
    /// when BASIC holds a program. False means the user cancelled.
    @discardableResult
    func startTutorial(track: Int) -> Bool {
        guard confirmDiscardingLiveProgram(for: .tutorial) else { return false }
        customTutorial = nil
        tutorialTrack = track
        startTutorial()
        runAutoAction()
        return true
    }

    /// Run a track that is not in `Tutorial.tracks` (iOS). Unlike the Mac
    /// tracks it does not strip the bench: the first step's auto action sets
    /// the machine up (there is no shelf on iOS to re-plug from).
    func startTutorial(custom track: TutorialTrack) {
        guard !track.steps.isEmpty else { return }
        customTutorial = track
        ensure6502()
        tutorialStep = 0
        beginStep()
        runAutoAction()
    }

    private func runAutoAction() {
        guard let step = tutorialStep else { return }
        let s = tutorialSteps[step]
        if s.autoAction { s.action?(self) }
    }

    func startTutorial() {
        // You brought home an assembled board (the Byte Shop insisted) —
        // but power, keyboard, monitor and case were your problem.
        ensure6502() // the tour is a 6502 experience start to finish
        placeAll()
        for p in Peripheral.allCases { disconnect(p) }
        tutorialStep = 0
        beginStep()
    }

    func advanceTutorial() {
        guard let step = tutorialStep else { return }
        if step + 1 < tutorialSteps.count {
            tutorialStep = step + 1
            runAutoAction()
            beginStep()
        } else {
            endTutorial()
        }
    }

    func endTutorial() {
        tutorialStep = nil
        autoTypeQueue.removeAll()
    }

    func runStepAction() {
        guard let step = tutorialStep else { return }
        ensure6502() // a mid-tour processor swap shouldn't strand "Show me"
        tutorialSteps[step].action?(self)
    }

    private func beginStep() {
        transcriptMark = machine.terminal.transcript.count
        stepComplete = false
        autoTypeQueue.removeAll()
    }

    /// Feed keystrokes as if a patient demonstrator were typing them.
    /// Test hook: feed one autotyped key, the way tick() does at frame%3.
    func pumpAutoTypeForTesting() {
        if !autoTypeQueue.isEmpty { machine.press(autoTypeQueue.removeFirst()) }
    }

    /// Test hook: one frame of tick()
    func tickForTesting() { tick() }

    func autoType(_ text: String) {
        for ch in text.uppercased().unicodeScalars where ch.isASCII {
            autoTypeQueue.append(ch == "\n" ? 0x0D : UInt8(ch.value))
        }
    }

    @ObservationIgnored private var rawGlow: [Region: Double] = [:]

    private func update(_ region: Region, _ intensity: Double) {
        // raw value evolves every tick; the OBSERVED value is quantized
        // to 1/12 steps so chip views only re-render on visible change
        let next = max((rawGlow[region] ?? 0) * 0.80, min(1.0, intensity))
        rawGlow[region] = next
        let quantized = (next * 12).rounded() / 12
        if glow[region] != quantized {
            glow[region] = quantized
        }
    }

    // MARK: Peripherals

    func connect(_ peripheral: Peripheral) {
        guard !connected.contains(peripheral) else { return }
        connected.insert(peripheral)
        clearTouch()
        // The ACI seats into the edge connector; plugs snap home
        if peripheral == .aciCard {
            sound.chipSeat()
            if let rom = try? ROM.wozaci() {
                machine.installACI(rom: rom)
            }
        } else {
            sound.connectorSnap()
        }
        if peripheral == .power {
            machine.powerUp() // DRAM wakes as noise; RAM contents are gone
            sound.powerOn()
            poweredFrame = frame
        }
    }

    func disconnect(_ peripheral: Peripheral) {
        if connected.remove(peripheral) != nil {
            clearTouch()
            sound.connectorPull()
        }
        if peripheral == .aciCard {
            machine.aciInstalled = false
        }
        if peripheral == .power {
            machine.powerDown()
            sound.powerOff()
            poweredFrame = nil
            cancelInFlightLoad()
            clearCrashState()
            ranLoadedProgram = false
        }
    }

    func connectEverything() {
        placeAll()
        for p in Peripheral.allCases { connect(p) }
    }

    func toggle(_ peripheral: Peripheral) {
        if connected.contains(peripheral) {
            disconnect(peripheral)
        } else {
            connect(peripheral)
        }
    }

    func connectAll() {
        for g in ChipGroup.allCases { place(g) }
        for p in Peripheral.allCases { connect(p) }
    }

    // MARK: Chips

    func placeAll() {
        for g in ChipGroup.allCases { place(g) }
    }

    /// Set after a hot-reseat reset: RAM (and any loaded BASIC)
    /// survived — the info bar explains how to get back.
    private(set) var reseatHintUntil = 0
    var reseatHintActive: Bool { pulseFrame < reseatHintUntil }

    /// Missing-part warning: trying to load a cassette without a chip set it
    /// needs names the part (info bar), glows it in the shelf, and stops the
    /// doomed ~30 s load early — unless the owner turns the warnings off.
    var missingPartHints = true
    @ObservationIgnored private var missingPartsHintUntil = 0
    private(set) var missingPartsFlagged: [ChipGroup] = []
    /// The flagged parts still on the shelf — clears as they're seated, or times out.
    var missingPartsStillOut: [ChipGroup] {
        guard pulseFrame < missingPartsHintUntil else { return [] }
        return missingPartsFlagged.filter { !placed.contains($0) }
    }
    var missingPartsHintActive: Bool { !missingPartsStillOut.isEmpty }

    /// Chip sets THIS tape needs that are on the shelf — it can't load or run
    /// without them. BASIC (and BASIC programs) also need bank X.
    func missingParts(for tape: Tape) -> [ChipGroup] {
        switch tape.kind {
        case .integerBASIC, .basicSource, .basicImage: missingParts(bankX: true)
        case .binary, .microsoftBASIC: missingParts(bankX: false)
        }
    }

    private func missingParts(bankX: Bool) -> [ChipGroup] {
        var needed = Set(ChipGroup.allCases.filter(\.essential))
        if bankX { needed.insert(.ramX) }
        return ChipGroup.allCases.filter { needed.contains($0) && !placed.contains($0) }
    }

    /// Flag the missing parts and block the load. Returns true if blocked.
    private func blockedByMissingParts(_ tape: Tape) -> Bool {
        blocked(by: missingParts(for: tape))
    }

    private func blocked(by missing: [ChipGroup]) -> Bool {
        guard !missing.isEmpty, missingPartHints else { return false }
        missingPartsFlagged = missing
        missingPartsHintUntil = frame + 720 // ~12 s, or until they're seated
        sound.chipEject() // a small mechanical "nope"
        return true
    }

    func place(_ group: ChipGroup) {
        guard placed.insert(group).inserted else { return } // already seated → no-op
        clearTouch()
        sound.chipSeat()
        syncSockets()
        // Hot-seating the brain or its ROM restarts execution cleanly
        if powered, group == .cpu || group == .proms {
            machine.reset()
            reseatHintUntil = frame + 700
        }
    }

    /// Pull a chip set out of its sockets. Each absence fails the way
    /// the real hardware does (see Apple1's socket flags).
    func unplace(_ group: ChipGroup) {
        placed.remove(group)
        clearTouch()
        sound.chipEject()
        syncSockets()
        if group == .cpu { clearCrashState() } // a pulled CPU isn't "crashed"
        // Pulling an essential chip while a program runs breaks the machine —
        // re-engage the crash heuristic so the resulting failure is flagged.
        if group.essential { ranLoadedProgram = false }
        recentlyRemoved[group] = frame
    }

    /// Per-group removal timestamps — every pulled chip gets its own
    /// transient callout in the shelf rail.
    private(set) var recentlyRemoved: [ChipGroup: Int] = [:]

    private func syncSockets() {
        machine.ramXInstalled = placed.contains(.ramX)
        machine.ramWInstalled = placed.contains(.ramW)
        machine.romInstalled = placed.contains(.proms)
        machine.piaInstalled = placed.contains(.pia)
        machine.videoInstalled = placed.contains(.video)
    }

    /// Pull every socketed chip — the bare board a hobbyist started from.
    func stripBoard() {
        placed.removeAll()
        syncSockets()
        for p in Peripheral.allCases { disconnect(p) }
    }

    /// Set up whatever the program needs, then type it in on-screen.
    /// A BASIC demo cold-starts BASIC, which erases a program in memory: ask
    /// first. False means the user cancelled and nothing changed.
    @discardableResult
    func run(_ program: DemoProgram) -> Bool {
        if program.needsBASIC,
           !confirmDiscardingLiveProgram(for: .demo(program.name)) { return false }
        ensure6502() // running software means the 6502 goes back in
        placeAll()
        connect(.power); connect(.display); connect(.keyboard)
        if program.needsBASIC {
            connect(.aciCard)
            loadBASIC()
        } else {
            reset()
        }
        autoType(program.text)
        ranLoadedProgram = !program.needsBASIC // an ML demo runs low-mem, not a crash
        return true
    }

    /// Insert a cassette: sets the machine up, loads the tape the way
    /// 1976 did (binaries at their address, BASIC games typed in fast),
    /// and runs it.
    func insert(_ tape: Tape) {
        ensure6502()
        cancelCustomDecode() // the user picked another tape: drop a pending decode
        if blockedByMissingParts(tape) {
            // keep it "in the deck" so PLAY retries once you seat the parts
            lastTape = tape
            lastCustomLoad = nil
            insertedTapeName = tape.name
            return
        }
        lastTape = tape
        lastCustomLoad = nil
        if authenticLoads {
            // kinds with raw bytes go through the REAL ACI ROM
            switch tape.kind {
            case .integerBASIC:
                if let basic = integerBASIC {
                    stageAuthenticACILoad(name: tape.name, bytes: basic,
                                          load: 0xE000, run: "E000R")
                    return
                }
            case .binary(let file, let load, let run):
                if let bytes = TapeLibrary.binary(file) {
                    stageAuthenticACILoad(name: tape.name, bytes: bytes,
                                          load: Int(load), run: run)
                    return
                }
            default:
                break // source/image tapes use the deposit path
            }
        }
        let bytes: [UInt8]
        switch tape.kind {
        case .integerBASIC:
            bytes = integerBASIC ?? Array(repeating: 0, count: 4096)
        case .microsoftBASIC:
            bytes = microsoftBASIC ?? []
        case .basicSource(let file):
            bytes = Array((TapeLibrary.basicSource(file) ?? "").utf8)
        case .binary(let file, _, _):
            bytes = TapeLibrary.binary(file) ?? []
        case .basicImage(let file, _):
            bytes = TapeLibrary.binary(file) ?? []
        }
        stageLoad(name: tape.name, bytes: bytes) { [weak self] in
            self?.performInsert(tape)
        }
    }

    private func performInsert(_ tape: Tape) {
        switch tape.kind {
        case .integerBASIC:
            loadBASIC()
        case .microsoftBASIC:
            loadMicrosoftBASIC()
        case .basicSource(let file):
            guard let source = TapeLibrary.basicSource(file) else { return }
            typeInBASIC(source)
        case .basicImage(let file, let load):
            guard let image = TapeLibrary.binary(file) else { return }
            // Cold-start BASIC first: E2B3 warm entry over a raw zero page
            // wedges the interpreter (its state block $4A-$FF is garbage),
            // and a cold start also clears whatever a previous tape left —
            // stale state was the "MEM FULL after another load" bug.
            loadBASIC()
            machine.displayCyclesPerChar = 0
            machine.run(cycles: 6_000_000) // let the cold start finish
            machine.displayCyclesPerChar = Apple1.cyclesPerFrame
            machine.load(image, at: load)
            // Point the program pointers ($CA/$E4/$E6) at the image — it
            // sits [load, $1000), against HIMEM like a real session — and
            // give variables the free RAM below it: cold-start LOMEM=$0800
            // is inside the program, so vars collided on first allocation
            // (*** MEM FULL ERR mid-hand). $0300-$07FF is the period fix.
            let pointer = [UInt8(load & 0xFF), UInt8(load >> 8)]
            machine.load(pointer, at: 0x00CA)
            machine.load(pointer, at: 0x00E4)
            machine.load(pointer, at: 0x00E6)
            machine.load([0x00, 0x03], at: 0x004A) // LOMEM := $0300
            machine.load([0x00, 0x03], at: 0x00CC) // PV := LOMEM
            autoType("RUN\n")
        case .binary(let file, let load, let run):
            guard let bytes = TapeLibrary.binary(file) else { return }
            reset()
            machine.ramCardInstalled = false
            machine.load(bytes, at: load)
            autoType("\(run)\n")
            ranLoadedProgram = true // a loaded ML program, not a crash
        }
    }

    /// Cold-start BASIC, TurboType a listing into it and RUN. False (and
    /// nothing typed) when BASIC can't start: no copy of it, or no bank X.
    @discardableResult
    private func typeInBASIC(_ source: String) -> Bool {
        guard loadBASIC() else { return false } // queues E000R; the cold start sets LOMEM=$0800 HIMEM=$1000
        machine.displayCyclesPerChar = 0
        machine.run(cycles: 6_000_000) // let the cold start run
        // Cold start leaves 2 KB ($0800-$1000) for program + variables —
        // the big listings overflow it with *** MEM FULL ERR. HIMEM must
        // STAY $1000 (there is no RAM above it — bank X holds BASIC at
        // $E000; $1000-$1FFF is open bus and writes vanish). The period
        // fix was the other direction: poke LOMEM ($4A/$4B) down to $0300,
        // reclaiming the free $0300-$07FF for 3.25 KB of real space.
        machine.load([0x00, 0x03], at: 0x4A) // LOMEM := $0300
        machine.load([0x00, 0x03], at: 0xCC) // PV := LOMEM (no vars yet)
        machine.type(Self.typeable(source) + "\n") // TurboType the listing in
        machine.run(cycles: 80_000_000)
        machine.displayCyclesPerChar = Apple1.cyclesPerFrame
        let last = source.split(whereSeparator: \.isNewline)
            .last { !$0.allSatisfy(\.isWhitespace) }
        if last?.trimmingCharacters(in: .whitespaces).uppercased() != "RUN" { autoType("RUN\n") }
        return true
    }

    /// Notes and mail apps curl the quotes, and BASIC knows only straight ones.
    private static func typeable(_ source: String) -> String {
        source.split(whereSeparator: \.isNewline).joined(separator: "\n")
            .replacingOccurrences(of: "[\u{201C}\u{201D}]", with: "\"", options: .regularExpression)
            .replacingOccurrences(of: "[\u{2018}\u{2019}]", with: "'", options: .regularExpression)
    }

    // MARK: Microsoft BASIC (iPhone and iPad)

    /// The app's copy; nil on the Mac, which has Integer BASIC.
    @ObservationIgnored var microsoftBASIC: [UInt8]? = TapeLibrary.binary("microsoft-basic")
    static let microsoftBASICAddress: UInt16 = 0x5E00

    /// Microsoft BASIC into the memory card, and started.
    @discardableResult
    private func loadMicrosoftBASIC() -> Bool {
        guard powered, let basic = microsoftBASIC else { return false }
        reset()
        machine.ramCardInstalled = true
        machine.load(basic, at: Self.microsoftBASICAddress)
        machine.type(String(format: "%XR\n", Self.microsoftBASICAddress))
        ranLoadedProgram = true // it runs below $E000, and that is no crash
        return true
    }

    /// `typeInBASIC` for Microsoft BASIC.
    private func typeInMicrosoftBASIC(_ source: String) {
        guard loadMicrosoftBASIC() else { return }
        machine.displayCyclesPerChar = 0
        machine.run(cycles: 2_000_000) // let the cold start run
        // A RUN at the end is typed after the listing, at the screen's own speed.
        var lines = Self.typeable(source).split(separator: "\n")
        while let last = lines.last?.trimmingCharacters(in: .whitespaces).uppercased(),
              last.isEmpty || last == "RUN" { lines.removeLast() }
        machine.type(lines.joined(separator: "\n") + "\n")
        machine.run(cycles: 80_000_000)
        machine.displayCyclesPerChar = Apple1.cyclesPerFrame
        autoType("RUN\n")
    }

    /// What Ctrl-C sends: Microsoft BASIC stops a program on it. For everything
    /// else it stays the Return it always was here.
    var controlC: UInt8 { machine.ramCardInstalled ? 0x03 : 0x0D }

    // MARK: A person's own tapes

    /// Integer BASIC for the programs that need it: the app's copy (the Mac),
    /// or the one the user loaded from their own tape (iOS ships none).
    /// Theirs is remembered (see `keepOwnBASIC`), so a power cycle or another
    /// tape over bank X doesn't mean finding the file again.
    var integerBASIC: [UInt8]? { bundledBASIC ?? machine.residentBASIC ?? ownBASIC }
    @ObservationIgnored var bundledBASIC: [UInt8]? = try? ROM.integerBASIC()
    private(set) var ownBASIC: [UInt8]?
    /// Where theirs is kept for the next launch. The iOS app sets it.
    @ObservationIgnored private var ownBASICFile: URL?

    /// Use the BASIC kept in `file`, if there is one, and keep the next there.
    func keepOwnBASIC(in file: URL) {
        ownBASICFile = file
        if let data = try? Data(contentsOf: file), Apple1.isIntegerBASIC([UInt8](data)) { ownBASIC = [UInt8](data) }
    }

    private func rememberOwnBASIC(_ bytes: [UInt8]) {
        guard bundledBASIC == nil else { return }
        ownBASIC = bytes
        guard let file = ownBASICFile else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(bytes).write(to: file, options: .atomic)
    }

    /// Take it out of the slot again (the file it came from is not touched).
    func forgetOwnBASIC() {
        ownBASIC = nil
        if let file = ownBASICFile { try? FileManager.default.removeItem(at: file) }
    }

    /// What a user's tape file holds.
    enum CustomTape {
        /// Raw bytes and their address: from a "name@0280.bin" style name, or
        /// $E000 for Integer BASIC itself, or else $0300.
        case binary([UInt8], load: UInt16)
        /// Woz Monitor lines ("0300: A9 0D …"; the addresses are inline).
        /// `run` nil: a saved BASIC program, zero-page pointers and all.
        case dump([(address: UInt16, bytes: [UInt8])], run: UInt16?)
        /// Anything else is typed into BASIC and RUN.
        case listing(String)

        init(name: String, data: Data, isBin: Bool) {
            let bytes = [UInt8](data)
            // a machine-code file under another extension has zeros in it,
            // or isn't text at all
            guard !isBin, !bytes.contains(0), let text = String(data: data, encoding: .utf8) else {
                // only a "name@0280" style name carries an address — "2048.bin"
                // or "cafe.bin" is a title that happens to be hex, not $2048
                let parts = name.split(separator: "@")
                let named = parts.count >= 2 ? UInt16(parts.last!, radix: 16) : nil
                self = .binary(bytes, load: named ?? (Apple1.isIntegerBASIC(bytes) ? 0xE000 : 0x0300))
                return
            }
            let lines = TapeText.parse(text)
            guard let first = lines.first else { self = .listing(text); return }
            func covers(_ address: Int) -> Bool {
                lines.contains { Int($0.address) <= address && address < Int($0.address) + $0.bytes.count }
            }
            // HIMEM and the program pointer: only a BASIC tape carries both
            let savedBASIC = covers(0x4C) && covers(0xCA)
            // a dump may set up zero page first; the program is what follows
            let start = (lines.first { $0.address >= 0x0200 } ?? first).address
            self = .dump(lines, run: savedBASIC ? nil : TapeText.runAddress(text) ?? start)
        }

        /// It runs in BASIC but does not bring BASIC along.
        var needsBASIC: Bool {
            switch self {
            case .binary: false
            case .dump(let lines, let run): run == nil && !lines.contains { $0.address == 0xE000 }
            case .listing: true
            }
        }

        /// The Integer BASIC on this tape, if it holds one.
        var integerBASIC: [UInt8]? {
            var bank = [UInt8](repeating: 0, count: 0x1000)
            switch self {
            case .binary(let bytes, _): return Apple1.isIntegerBASIC(bytes) ? bytes : nil
            case .listing: return nil
            case .dump(let lines, _):
                for (address, bytes) in lines {
                    for (i, byte) in bytes.enumerated() {
                        let at = Int(address) + i - 0xE000
                        if bank.indices.contains(at) { bank[at] = byte }
                    }
                }
                return Apple1.isIntegerBASIC(bank) ? bank : nil
            }
        }

        var usesBankX: Bool {
            switch self {
            case .binary(let bytes, let load): load <= 0xEFFF && Int(load) + bytes.count > 0xE000
            case .dump(let lines, let run): run == nil || lines.contains { (0xE000...0xEFFF).contains($0.address) }
            case .listing: true
            }
        }
    }

    /// Load a user-supplied cassette: a tape recording (.wav and the like), a
    /// raw .bin, Woz Monitor text or a BASIC listing (see `CustomTape`).
    /// The Apple-1 addresses 64 KB, so no real tape is bigger. Anything
    /// larger is refused up front: synthesizing its FSK audio used to need
    /// ~265 samples per byte (about 1 GB for a 1 MB file) on the main thread.
    nonisolated static let maxCustomTapeBytes = 0x10000

    /// Shown (and cleared) by the bench when a custom tape can't be loaded.
    var customTapeError: String?

    /// A tape recording still being decoded off the main thread. Anything
    /// that cancels or supersedes a load bumps the generation, so a decode
    /// that finishes late never stages over what the user did since.
    private(set) var customDecode: Task<Void, Never>?
    private var customDecodeGeneration = 0

    /// A load is in flight or a recording is still decoding: STOP applies.
    var tapeBusy: Bool { nowLoading != nil || customDecode != nil }

    private func cancelCustomDecode() {
        customDecodeGeneration += 1
        customDecode?.cancel()
        customDecode = nil
    }
    /// Shown (and cleared) by the bench when recording to disk fails.
    var recordError: String?

    /// A BASIC listing that may be for either BASIC: the person picks.
    struct BASICQuestion {
        let file: String
        let message: String
        /// False when it looks like Integer BASIC and there is none yet.
        let hasInteger: Bool
        fileprivate let name: String
        fileprivate let data: Data
        fileprivate let isBin: Bool
    }
    var basicQuestion: BASICQuestion?

    func answer(_ question: BASICQuestion, with basic: BASICDialect) {
        basicQuestion = nil
        stageCustom(name: question.name, file: question.file, data: question.data,
                    isBin: question.isBin, basic: basic)
    }

    /// `basicSlot`: the file is for the "your BASIC tape" slot, so anything but
    /// Integer BASIC is refused.
    func insertCustom(url: URL, basicSlot: Bool = false) {
        ensure6502()
        cancelCustomDecode()
        customTapeError = nil
        basicQuestion = nil
        let title = url.deletingPathExtension().lastPathComponent
        let file = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        if ["wav", "aif", "aiff", "mp3", "m4a"].contains(ext) {
            // a real tape recording: decode the FSK back into bytes — off the
            // main thread, since a long recording takes a while
            let generation = customDecodeGeneration
            let decode = Task.detached(priority: .userInitiated) {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                return Result {
                    try TapeDecoder.decode(url: url,
                                           maxBytes: MachineController.maxCustomTapeBytes)
                }
            }
            customDecode = Task { [weak self] in
                // cancelling the load stops the decode itself, not just its result
                let result = await withTaskCancellationHandler {
                    await decode.value
                } onCancel: {
                    decode.cancel()
                }
                // cancelled, or superseded by another load, while decoding
                guard let self, !Task.isCancelled,
                      generation == self.customDecodeGeneration else { return }
                self.customDecode = nil
                switch result {
                case .success(let bytes):
                    self.stageCustom(name: title, file: file, data: Data(bytes), isBin: true, basicSlot: basicSlot)
                case .failure(let error):
                    self.customTapeError = Self.describe(error, file: file)
                }
            }
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        if let size, size > Self.maxCustomTapeBytes {
            customTapeError = Self.tooBig(file: file, bytes: size)
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            customTapeError = "\(file) couldn't be read."
            return
        }
        guard data.count <= Self.maxCustomTapeBytes else {
            customTapeError = Self.tooBig(file: file, bytes: data.count)
            return
        }
        stageCustom(name: title, file: file, data: data, isBin: ext == "bin", basicSlot: basicSlot)
    }

    /// Put a user's tape in the deck and play it, or say why it can't run.
    private func stageCustom(name: String, file: String, data: Data, isBin: Bool,
                             basic chosen: BASICDialect? = nil, basicSlot: Bool = false) {
        ensure6502()
        guard !data.isEmpty else {
            customTapeError = "\(file) is empty."
            return
        }
        let tape = CustomTape(name: name, data: data, isBin: isBin)
        if let theirs = tape.integerBASIC {
            rememberOwnBASIC(theirs)
        } else if basicSlot {
            customTapeError = "\(file) isn't Apple-1 Integer BASIC. Any other tape loads with Load a Tape from Files."
            return
        }
        var basic = chosen
        if case .listing(let text) = tape, integerBASIC == nil || microsoftBASIC != nil {
            guard text.split(whereSeparator: \.isNewline).contains(where: {
                $0.drop(while: \.isWhitespace).first?.isNumber == true
            }) else {
                customTapeError = "No Apple-1 program was found in \(file)."
                return
            }
            if microsoftBASIC != nil, basic == nil {
                basic = BASICDialect(of: text)
                let hasInteger = integerBASIC != nil
                if basic == nil, !hasInteger { basic = .microsoft }
                if basic == nil || (basic == .integer && !hasInteger) {
                    basicQuestion = BASICQuestion(
                        file: file,
                        message: hasInteger
                            ? "\(file) could be for either BASIC. Integer BASIC drops the decimals; Microsoft BASIC keeps them."
                            : "\(file) looks like it was written for Apple's Integer BASIC, which you haven't added. "
                                + "It may stop with an error in Microsoft BASIC.",
                        hasInteger: hasInteger, name: name, data: data, isBin: isBin)
                    return
                }
            }
        }
        if tape.needsBASIC, basic != .microsoft, integerBASIC == nil {
            customTapeError = "\(file) is a BASIC program, and BASIC isn't loaded. "
                + "Load your own Integer BASIC tape first, then load this one again."
            return
        }
        lastTape = nil
        lastCustomLoad = (name, data, isBin, basic)
        if blocked(by: missingParts(bankX: tape.usesBankX && basic != .microsoft)) {
            insertedTapeName = name // PLAY retries once the parts are seated
            return
        }
        stageLoad(name: name, bytes: [UInt8](data)) { [weak self] in
            self?.performCustom(tape, basic: basic)
        }
    }

    private static func tooBig(file: String, bytes: Int) -> String {
        "\(file) is \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)). "
            + "An Apple-1 tape holds at most 64 KB — the whole address space."
    }

    private static func describe(_ error: Error, file: String) -> String {
        switch error as? TapeDecoder.DecodeError {
        case .tooLong(let seconds)?:
            return "\(file) runs \(seconds / 60) min \(seconds % 60) s. An Apple-1 tape "
                + "recording can be at most \(Int(TapeDecoder.maxSeconds) / 60) minutes."
        case .tooLarge(let bytes)?:
            return tooBig(file: file, bytes: bytes)
        case .noData?:
            return "No Apple-1 tape data was found in \(file)."
        default:
            return "\(file) couldn't be read as a tape recording."
        }
    }

    private func performCustom(_ tape: CustomTape, basic dialect: BASICDialect?) {
        let run: UInt16
        switch tape {
        case .listing(let text):
            if dialect == .microsoft { typeInMicrosoftBASIC(text) } else { typeInBASIC(text) }
            return
        case .binary(let bytes, let load):
            reset()
            machine.ramCardInstalled = false
            machine.load(bytes, at: load)
            run = load
        case .dump(let lines, let start):
            let basic = start == nil ? integerBASIC : nil
            reset()
            machine.ramCardInstalled = false
            // a BASIC program tape: the interpreter must be present, then
            // warm-enter so it adopts the restored pointers
            if let basic { machine.load(basic, at: 0xE000) }
            for (address, bytes) in lines { machine.load(bytes, at: address) }
            run = start ?? 0xE2B3
        }
        autoType(String(format: "%X", run) + "R\n")
        ranLoadedProgram = run < 0xE000 // a loaded ML program, not a crash
    }

    /// Most recent keypress (from either keyboard) — the on-screen
    /// caps flash to match.
    private(set) var keyFlash: (ascii: UInt8, frame: Int)?

    /// A click on the on-screen keyboard. Clicks mechanically and flashes the
    /// cap, but only registers when the keyboard is actually plugged in.
    func typeKey(_ ascii: UInt8) {
        keyFlash = (ascii, frame)
        sound.keyClick() // the Datanetics key clicks mechanically even when off
        // A keyboard you unplugged stays unplugged — clicking a key is using
        // the keyboard, not re-seating it. Say why and point the user back to
        // the socket, exactly as the physical keyboard does for stray keys.
        guard connected.contains(.keyboard) else {
            typingHintUntil = frame + 480; return
        }
        // Unpowered: the key clicks but nothing registers — say why, instead
        // of giving silent false feedback.
        guard powered else { typingHintUntil = frame + 480; return }
        guard autoTypeQueue.isEmpty else { return } // don't garble an autotyped line
        machine.press(ascii)
    }

    /// The Datanetics CLR SCR key: hardware-clears the terminal.
    func clearScreen() {
        machine.clearTerminal()
        displayRevision += 1
    }

    // MARK: Drag-and-drop

    /// The payload of the shelf part currently being dragged (a chip group's
    /// `payload` or a peripheral's `rawValue`). Set at drag start so a drop
    /// zone can light up ONLY for the matching part instead of for any drag.
    @ObservationIgnored var draggingPayload: String?

    // MARK: Tape recording (P1)

    var recordRequested = false
    var aciInspectRequested = false
    /// FittedBoard sets this while pinch-zoomed; overhanging visuals
    /// (the seated ACI's protruding edge) hide to avoid odd pop-out.
    var boardZoomed = false

    /// Save a memory range as a cassette: a wozmon-format .txt (loads
    /// straight back via Load Custom Cassette) and a bit-true .wav —
    /// the same audio a real ACI would have put on tape.
    func recordTape(name: String, from: Int, to: Int) {
        recordTape(name: name, ranges: [(from, to)])
    }

    /// Real BASIC tapes carried TWO ranges — the zero-page pointer
    /// block and the program bank. This writes any number of ranges
    /// into one wozmon text (the .wav holds the concatenated bytes).
    func recordTape(name: String, ranges: [(from: Int, to: Int)]) {
        var sections: [String] = []
        var allBytes: [UInt8] = []
        for range in ranges {
            let bytes = machine.read(from: range.from, to: range.to)
            sections.append(TapeText.encode(bytes: bytes, from: range.from))
            allBytes += bytes
        }
        let text = sections.joined(separator: "\n")
        let bytes = allBytes
        #if canImport(AppKit)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(name).woz.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        #else
        // iOS prototype: no save panel; record into the app's Documents folder.
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return }
        let url = docs.appendingPathComponent("\(name).woz.txt")
        #endif
        recordError = nil
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            // nothing was recorded: don't pretend otherwise
            recordError = "\(url.lastPathComponent) couldn't be saved: \(error.localizedDescription)"
            return
        }
        // Only a single contiguous range round-trips faithfully as one .wav
        // (a flat stream has no addresses; no real tape concatenated two
        // non-contiguous ranges). Multi-range tapes keep just the .woz.txt,
        // which preserves each range and warm-restarts BASIC correctly.
        if ranges.count == 1 {
            let wavURL = url.deletingPathExtension().deletingPathExtension()
                .appendingPathExtension("wav")
            do {
                try sound.writeTapeWAV(bytes: bytes, to: wavURL)
            } catch {
                recordError = "\(url.lastPathComponent) was saved, but \(wavURL.lastPathComponent) "
                    + "couldn't be written: \(error.localizedDescription)"
            }
        }
        sound.tapeLoad() // a little record-head chirp for the moment
        insertedTapeName = name.uppercased()
        // PLAY replays what you just recorded — the wozmon-format text reloads
        // each range to its address via performCustom (was a dead button before).
        lastTape = nil
        lastCustomLoad = (name.uppercased(), Data(text.utf8), false, nil)
    }

    // MARK: Snapshots (T6)

    private struct BenchState: Codable {
        var machine: Apple1.Snapshot
        var placed: [String]
        var connected: [String]
        var cpuVariant: String? // optional: snapshots predating the 6800 swap
        var ranLoadedProgram: Bool?
    }

    /// Encode the whole bench — machine + sockets + peripherals + CPU
    /// variant — as a snapshot. Split out from `saveSnapshot` so the
    /// round-trip is testable without a save panel.
    func encodeBenchState() -> Data? {
        let state = BenchState(
            machine: machine.takeSnapshot(),
            placed: placed.map(\.rawValue),
            connected: connected.map(\.rawValue),
            cpuVariant: cpuVariant.rawValue,
            // An authentic ACI load resets the machine and sets the flag at its
            // START, but a restore cancels the load, so the program never arrives.
            // "Load in flight" is the loader's own CPU state (Apple1.aciActive:
            // pc in the ACI ROM, or in ECHO called from it), not a deck/UI flag,
            // so it holds across STOP, the deck timer and a lingering tape signal.
            // A quick-staged theater load leaves the running program alone.
            // Residual risk: see Apple1.aciActive (a user program inside $C1xx).
            ranLoadedProgram: ranLoadedProgram && !machine.aciActive)
        return try? JSONEncoder().encode(state)
    }

    /// Apply a previously-encoded bench. Returns false WITHOUT touching the
    /// live machine if the data is corrupt or the wrong shape. Split out
    /// from `restoreSnapshot` so it's testable without an open panel.
    @discardableResult
    func applyBenchState(_ data: Data) -> Bool {
        guard let state = try? JSONDecoder().decode(BenchState.self, from: data),
              state.machine.mem.count == 0x10000,
              state.machine.screen.count == Terminal.columns * Terminal.rows
        else { return false } // reject a corrupt/foreign file before touching live state
        // A load or autotype still in flight belongs to the session being
        // replaced: left alive, it would reset the restored machine a few
        // frames later, deposit its tape over it and type the run command.
        cancelInFlightLoad()
        clearCrashState()
        placed = Set(state.placed.compactMap(ChipGroup.init(rawValue:)))
        connected = Set(state.connected.compactMap(Peripheral.init(rawValue:)))
        // Set the variant BEFORE restoring: the didSet resets/clears, then
        // machine.restore overwrites with the saved mem/regs/screen.
        cpuVariant = CPUVariant(rawValue: state.cpuVariant ?? "") ?? .mos6502
        syncSockets()
        // Re-derive ACI from `connected` the way syncSockets does for the
        // other sockets — otherwise the card's bus behavior desyncs.
        if connected.contains(.aciCard), let rom = try? ROM.wozaci() {
            machine.installACI(rom: rom)
        } else {
            machine.aciInstalled = false
        }
        machine.restore(state.machine)
        ranLoadedProgram = state.ranLoadedProgram ?? false
        // Anchor the warm-up clocks so a restored-powered tube actually
        // warms (instead of pinning cold and forcing a redraw every frame).
        if connected.contains(.power) {
            poweredFrame = frame
            if monitorOn { monitorOnFrame = frame }
        }
        displayRevision += 1
        return true
    }

    /// True only when the file was written.
    @discardableResult
    func saveSnapshot() -> Bool {
        #if canImport(AppKit)
        guard let data = encodeBenchState() else { return false }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Apple-1 Session.json" // match allowedContentTypes
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return (try? data.write(to: url)) != nil
        #else
        return false
        #endif
    }

    func restoreSnapshot() {
        #if canImport(AppKit)
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        restoreBench(from: data)
        #endif
    }

    /// Restore replaces all of memory: ask first when BASIC holds a program.
    /// A file that would be rejected anyway never prompts. Testable without
    /// an open panel.
    @discardableResult
    func restoreBench(from data: Data) -> Bool {
        guard let state = try? JSONDecoder().decode(BenchState.self, from: data),
              state.machine.mem.count == 0x10000,
              state.machine.screen.count == Terminal.columns * Terminal.rows
        else { return false }
        guard confirmDiscardingLiveProgram(for: .restore) else { return false }
        return applyBenchState(data)
    }

    /// ⌘V: type the clipboard into the machine, 1976-style.
    func paste() {
        #if canImport(AppKit)
        let clip = NSPasteboard.general.string(forType: .string)
        #else
        let clip = UIPasteboard.general.string
        #endif
        paste(text: clip)
    }

    /// Type `text` the way ⌘V types the clipboard: at the autotype pace, at
    /// most 2000 characters, and only into a powered machine with its
    /// keyboard plugged in. iOS calls this with what a system PasteButton
    /// hands over (reading UIPasteboard directly would raise the paste
    /// permission alert).
    func paste(text: String?) {
        ensure6502()
        guard powered, connected.contains(.keyboard), let text else { return }
        autoType(String(text.prefix(2000)))
    }

    // MARK: Input

    /// Set while the user types at a machine that can't hear them.
    private(set) var typingHintUntil = 0
    private var strayKeys = 0
    private var lastStrayFrame = -1000

    var typingHintActive: Bool { pulseFrame < typingHintUntil }

    /// Whether a keyDown may reach the emulated keyboard at all. Sheets the
    /// app knows about, any AppKit modal (save/open panels), and a focused
    /// text view (NSTextView is the field editor behind every TextField)
    /// keep their keys, including auto-repeat.
    static func apple1MayTakeKeys(uiHasKeyboard: Bool, modalUp: Bool,
                                  textInputFocused: Bool) -> Bool {
        !uiHasKeyboard && !modalUp && !textInputFocused
    }

    /// Returns true if the Apple-1 consumed the key. Held keys do NOT
    /// repeat on the Apple-1 — the Datanetics keyboard had no auto-repeat —
    /// so a repeat of a key the machine would take is swallowed without
    /// pressing it; repeats the machine wouldn't take pass through.
    func handle(keyCode: UInt16, characters: String?, command: Bool,
                isRepeat: Bool = false) -> Bool {
        if command { return false }
        // ESC in full-screen is purely the exit gesture — works even on a dark
        // tube, and never leaks a 0x1B line-cancel into a monitor input line.
        if keyCode == 53, fullScreenDisplay {
            if isRepeat { return true }
            if frame - lastEscFrame < 35 { fullScreenDisplay = false }
            lastEscFrame = frame
            return true
        }
        guard powered, connected.contains(.keyboard) else {
            if isRepeat { return false }
            // typing at a deaf machine: after a few keys, say why
            if frame - lastStrayFrame > 300 { strayKeys = 0 }
            strayKeys += 1
            lastStrayFrame = frame
            if strayKeys >= 3 { typingHintUntil = frame + 480 }
            return false
        }
        // While the tutorial is "typing", swallow the user's keys —
        // interleaving the two garbles the demo input line.
        if !autoTypeQueue.isEmpty { return true }
        if keyCode == 53 { // esc — Woz Monitor line cancel (full-screen handled above)
            if isRepeat { return true }
            machine.press(0x1B)
            keyFlash = (0x1B, frame)
            sound.keyClick()
            return true
        }
        guard let scalar = characters?.uppercased().unicodeScalars.first,
              scalar.isASCII else { return false }
        switch scalar.value {
        case 0x0D, 0x03, 0x7F, 0x20...0x5F:
            if isRepeat { return true } // no auto-repeat on the Apple-1
        default: return false
        }
        switch scalar.value {
        case 0x0D: machine.press(0x0D)
        case 0x03: machine.press(keyCode == 76 ? 0x0D : controlC) // 76: the keypad's Enter
        case 0x7F: machine.press(0x5F) // delete → "_", the Apple-1 rubout
        case 0x20...0x5F: machine.press(UInt8(scalar.value))
        default: return false
        }
        keyFlash = (scalar.value == 0x7F ? 0x5F
                    : scalar.value == 0x03 ? 0x0D
                    : UInt8(truncatingIfNeeded: scalar.value), frame)
        sound.keyClick()
        return true
    }

    func reset() {
        guard powered else { return }
        // A recording still decoding hasn't reached the deck yet: RESET drops
        // it rather than letting it load over the fresh prompt. (A tape that
        // is already playing keeps playing, as before.) Every internal caller
        // runs after a decode finished or is itself a newer load.
        cancelCustomDecode()
        clearCrashState()
        ranLoadedProgram = false // back at the bare monitor; re-arm crash detection
        machine.reset()
    }

    /// Drop Integer BASIC into RAM at $E000 and type E000R — the same
    /// result as loading the cassette, minus the wait. Needs the ACI.
    /// Resets first so it works from any state, including a crashed CPU
    /// or a runaway program.
    /// False when it can't: no power, no card, no bank X, or no BASIC.
    @discardableResult
    func loadBASIC() -> Bool {
        ensure6502()
        cancelCustomDecode() // ⌘B supersedes a recording still decoding
        guard powered, connected.contains(.aciCard), placed.contains(.ramX),
              let basic = integerBASIC else { return false }
        reset()
        machine.ramCardInstalled = false
        machine.load(basic, at: 0xE000)
        // E000R into the KEY queue (not autoType): the BASIC-source/-image
        // TurboType paths call loadBASIC then run the CPU synchronously, and a
        // synchronous run drains the key queue but not the autotype queue — so
        // autoType here left BASIC unstarted and the listing typed into wozmon.
        machine.type("E000R\n")
        return true
    }
}
