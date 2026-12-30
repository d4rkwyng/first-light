import Testing
import Foundation
@testable import FirstLight
import Apple1Core

/// Controller-level tests for the 6800 processor-swap and the snapshot
/// round-trip — the two newest features, and the ones that had bugs in
/// 2026-06. These never call `start()`, so no Timer, NSEvent monitor,
/// or window is created. Sound is disabled so nothing plays (the
/// SoundEngine still creates and starts its AVAudioEngine in init).
/// `.serialized` because each controller's Apple1 owns the shared fake6502
/// CPU globals.
@MainActor
@Suite(.serialized)
struct MachineControllerTests {

    private func makeController() -> MachineController {
        let c = MachineController()
        c.sound.enabled = false // no audio engine in tests
        return c
    }

    // MARK: Assembly defaults

    @Test func startsAsAFullyAssembled6502() {
        let c = makeController()
        #expect(c.cpuVariant == .mos6502)
        #expect(c.populate6800 == false)
        #expect(c.essentialsPlaced)
    }

    // MARK: The 6800 what-if

    @Test func processorSwapTogglesPopulate6800() {
        let c = makeController()
        c.cpuVariant = .m6800
        #expect(c.populate6800)
        c.cpuVariant = .mos6502
        #expect(c.populate6800 == false)
    }

    @Test func ensure6502RecoversFromTheWhatIf() {
        let c = makeController()
        c.cpuVariant = .m6800
        c.ensure6502()
        #expect(c.cpuVariant == .mos6502)
    }

    @Test func loadingBASICForcesThe6502Back() {
        // The bug: ⌘B / a tape / a demo in 6800 mode used to strand the load
        // and swallow keystrokes. Now every load entry point flips the 6502
        // back in first (ensure6502).
        let c = makeController()
        c.connectEverything()
        c.cpuVariant = .m6800
        #expect(c.cpuVariant == .m6800)
        c.loadBASIC()
        #expect(c.cpuVariant == .mos6502)
    }

    @Test func insertingATapeForcesThe6502Back() {
        let c = makeController()
        c.connectEverything()
        c.cpuVariant = .m6800
        c.insert(TapeLibrary.tapes[0]) // any tape; insert() calls ensure6502()
        #expect(c.cpuVariant == .mos6502)
    }

    // MARK: Socket failure modes (syncSockets)

    @Test func pullingChipsMatchesTheMachineFlags() {
        let c = makeController()
        c.connect(.power)
        c.unplace(.proms)
        #expect(c.machine.romInstalled == false)   // no PROMs → floating vector
        c.unplace(.ramW)
        #expect(c.machine.ramWInstalled == false)   // no bank W → no zero page
        c.place(.proms)
        c.place(.ramW)
        #expect(c.machine.romInstalled)
        #expect(c.machine.ramWInstalled)
    }

    @Test func stripBoardClearsChipsAndPeripherals() {
        let c = makeController()
        c.connectEverything()
        c.stripBoard()
        #expect(c.placed.isEmpty)
        #expect(c.connected.isEmpty)
    }

    // MARK: Snapshot round-trip (the M1 / cpuVariant / M4 fixes)

    @Test func snapshotPersistsCpuVariant() {
        let c = makeController()
        c.connectEverything()
        c.cpuVariant = .m6800
        let data = c.encodeBenchState()
        #expect(data != nil)
        c.cpuVariant = .mos6502 // diverge from the snapshot
        #expect(c.applyBenchState(data!))
        #expect(c.cpuVariant == .m6800) // saved in 6800 → restored as 6800
    }

    @Test func snapshotReconcilesTheACIBus() {
        let c = makeController()
        c.connectEverything() // seats and installs the ACI card
        #expect(c.machine.aciInstalled)
        let data = c.encodeBenchState()!
        c.disconnect(.aciCard) // pull the card out from under the machine
        #expect(c.machine.aciInstalled == false)
        #expect(c.applyBenchState(data))
        #expect(c.machine.aciInstalled) // bus state re-derived from `connected`
    }

    private func silentLoop(asDemo: Bool) throws -> MachineController {
        let c = makeController()
        c.connectEverything()
        c.machine.load([0x4C, 0x00, 0x03], at: 0x0300) // JMP $0300
        let command = "300R\n"
        if asDemo {
            let demo = DemoProgram(name: "Silent loop", needsBASIC: false, text: command)
            try #require(c.run(demo))
        } else {
            c.autoType(command)
        }
        for _ in 0..<60 { c.tickForTesting() }
        try #require(c.machine.pc == 0x0300)
        return c
    }

    @Test func restoredLoadedProgramCanStaySilentWithoutCrashing() throws {
        let manual = try silentLoop(asDemo: false)
        for _ in 0..<300 { manual.tickForTesting() }
        try #require(manual.looksCrashed)

        let loaded = try silentLoop(asDemo: true)
        let saved = try #require(loaded.encodeBenchState())
        let restored = makeController()
        try #require(restored.applyBenchState(saved))
        for _ in 0..<300 { restored.tickForTesting() }
        #expect(restored.running)
        #expect(restored.machine.pc == 0x0300)
        #expect(restored.looksCrashed == false)
    }

    @Test func restoredManualLoopStillTriggersCrashDetection() throws {
        let manual = try silentLoop(asDemo: false)
        let saved = try #require(manual.encodeBenchState())
        let restored = makeController()
        try #require(restored.applyBenchState(saved))
        for _ in 0..<300 { restored.tickForTesting() }
        #expect(restored.looksCrashed)
    }

    @Test func legacySnapshotDefaultsToCrashDetection() throws {
        let c = try silentLoop(asDemo: true)
        let saved = try #require(c.encodeBenchState())
        let object = try JSONSerialization.jsonObject(with: saved)
        var state = try #require(object as? [String: Any])
        state.removeValue(forKey: "ranLoadedProgram")
        let legacy = try JSONSerialization.data(withJSONObject: state)

        try #require(c.applyBenchState(legacy))
        for _ in 0..<300 { c.tickForTesting() }
        #expect(c.looksCrashed)
    }

    @Test func restoringManualLoopClearsLoadedProgramExemption() throws {
        let manual = try silentLoop(asDemo: false)
        let saved = try #require(manual.encodeBenchState())
        let loaded = try silentLoop(asDemo: true)
        try #require(loaded.applyBenchState(saved))
        for _ in 0..<300 { loaded.tickForTesting() }
        #expect(loaded.looksCrashed)
    }

    @Test func restoreMidAuthenticLoadDoesNotKeepTheLoadedProgramExemption() throws {
        let c = makeController()
        c.connectEverything()
        c.authenticLoads = true
        c.turboFactor = 1
        let binary = try #require(TapeLibrary.tapes.first {
            if case .binary(_, let load, _) = $0.kind { return load < 0xE000 }
            return false
        })
        c.insert(binary)
        try #require(c.nowLoading != nil)
        // A few frames in: the typed C100R has run and the CPU is polling
        // inside the ACI ROM while the tape is still playing.
        for _ in 0..<60 { c.tickForTesting() }
        try #require(c.nowLoading != nil)
        try #require((0xC100..<0xC200).contains(Int(c.machine.pc)))
        let saved = try #require(c.encodeBenchState())

        let restored = makeController()
        try #require(restored.applyBenchState(saved))
        #expect(restored.nowLoading == nil) // the in-flight load is not restored
        for _ in 0..<300 { restored.tickForTesting() }
        // The tape is gone and nothing will ever arrive: the silent CPU
        // below $E000 must be reported, not exempted as a "loaded program".
        #expect((0xC100..<0xC200).contains(Int(restored.machine.pc)))
        #expect(restored.looksCrashed)
    }

    @Test func restoreDuringQuickTheaterLoadKeepsTheRunningProgramExemption() throws {
        // A quick-staged load only plays the deck theater: the program that was
        // already running keeps running, so its exemption must survive a save.
        let c = try silentLoop(asDemo: true)
        c.authenticLoads = false
        let binary = try #require(TapeLibrary.tapes.first {
            if case .binary = $0.kind { return true }
            return false
        })
        c.insert(binary)
        try #require(c.nowLoading != nil)
        for _ in 0..<5 { c.tickForTesting() }
        try #require(c.nowLoading != nil)
        try #require(c.machine.pc == 0x0300)
        let saved = try #require(c.encodeBenchState())

        let restored = makeController()
        try #require(restored.applyBenchState(saved))
        for _ in 0..<300 { restored.tickForTesting() }
        #expect(restored.machine.pc == 0x0300)
        #expect(restored.looksCrashed == false)
    }

    @Test func restoreIntoTheSameControllerDisarmsTheAuthenticTape() throws {
        let c = makeController()
        c.connectEverything()
        c.authenticLoads = true
        c.turboFactor = 1
        let tape = try #require(TapeLibrary.tapes.first {
            if case .binary(_, let load, _) = $0.kind { return load < 0xE000 }
            return false
        })
        c.insert(tape)
        for _ in 0..<60 { c.tickForTesting() }
        try #require(c.machine.tapePlaying) // the ACI is hearing the tape
        let saved = try #require(c.encodeBenchState())
        try #require(c.applyBenchState(saved)) // the real UI restores in place
        // The in-flight load is cancelled, so its tape must stop playing too.
        #expect(c.machine.tapePlaying == false)
    }

    @Test func stopDuringAnAuthenticLoadReportsTheStrandedCPU() throws {
        let c = makeController()
        c.connectEverything()
        c.authenticLoads = true
        c.turboFactor = 1
        let tape = try #require(TapeLibrary.tapes.first {
            if case .binary(_, let load, _) = $0.kind { return load < 0xE000 }
            return false
        })
        c.insert(tape)
        for _ in 0..<60 { c.tickForTesting() }
        try #require(c.nowLoading != nil)
        try #require(c.machine.tapePlaying)
        c.stopTape()
        try #require(c.nowLoading == nil)
        for _ in 0..<300 { c.tickForTesting() }
        // The tape is gone and will never arrive: the CPU sits polling the
        // ACI ROM, which must be reported, not exempted as a "loaded program".
        #expect((0xC100..<0xC200).contains(Int(c.machine.pc)))
        #expect(c.looksCrashed)
    }

    @Test func resetDuringAnAuthenticLoadKeepsTheTapePlaying() throws {
        // RESET is not a cancel: the cassette keeps turning (audio and ACI
        // signal together), so the tape must stay armed and the load in flight.
        let c = makeController()
        c.connectEverything()
        c.authenticLoads = true
        c.turboFactor = 1
        let tape = try #require(TapeLibrary.tapes.first {
            if case .binary(_, let load, _) = $0.kind { return load < 0xE000 }
            return false
        })
        c.insert(tape)
        for _ in 0..<60 { c.tickForTesting() }
        try #require(c.machine.tapePlaying)
        c.reset()
        #expect(c.nowLoading != nil)
        #expect(c.machine.tapePlaying)
        #expect(c.machine.tapeProbe().total > 0)
    }

    // MARK: Save-time "load in flight" = the loader's own CPU state

    /// The `ranLoadedProgram` value a save would store.
    private func savedExemption(_ c: MachineController) throws -> Bool? {
        let data = try #require(c.encodeBenchState())
        let object = try JSONSerialization.jsonObject(with: data)
        return (object as? [String: Any])?["ranLoadedProgram"] as? Bool
    }

    /// Execute the REAL ROMs one instruction at a time (the controller's own
    /// autotype feed, one key per frame's worth of cycles) until `stop(prev, pc)`
    /// holds: `prev` is the pc of the instruction just executed, `pc` the new one.
    @discardableResult
    private func step(_ c: MachineController, maxSteps: Int = 40_000_000,
                      until stop: (_ prev: UInt16, _ pc: UInt16) -> Bool) -> Bool {
        var prev = c.machine.pc
        for i in 0..<maxSteps {
            if i % Apple1.cyclesPerFrame == 0 { c.pumpAutoTypeForTesting() }
            c.machine.run(cycles: 1) // exactly one instruction
            let pc = c.machine.pc
            if stop(prev, pc) { return true }
            prev = pc
        }
        return false
    }

    /// The address the 6502 would RTS to: stack top + 1 (page-1 wrap).
    private func returnTarget(_ c: MachineController) -> Int {
        let sp = Int(c.machine.registers.sp)
        let lo = Int(c.machine.peek(UInt16(0x0100 + ((sp + 1) & 0xFF))))
        let hi = Int(c.machine.peek(UInt16(0x0100 + ((sp + 2) & 0xFF))))
        return ((hi << 8) | lo) + 1
    }

    /// An authentic binary load just inserted: the machine is reset, the
    /// typed `C100R` is queued, the tape is armed. Nothing has executed yet.
    private func freshAuthenticLoad() throws -> MachineController {
        let c = makeController()
        c.connectEverything()
        c.authenticLoads = true
        c.turboFactor = 1
        let binary = try #require(TapeLibrary.tapes.first {
            if case .binary(_, let load, _) = $0.kind { return load < 0xE000 }
            return false
        })
        c.insert(binary)
        try #require(c.nowLoading != nil)
        return c
    }

    /// Premise, by real execution: wozaci.bin calls the monitor's ECHO
    /// ($FFEF) only at $C102, $C107 and $C118, and each return address is
    /// inside the ACI window ($C100-$C1FF). (Disassembly of wozaci.bin:
    /// C102 20 EF FF, C107 20 EF FF, C118 20 EF FF; no other JSR/JMP leaves
    /// the window except JMP $FF1A at $C163.)
    @Test func theACIsEchoCallsReturnInsideItsOwnWindow() throws {
        let c = try freshAuthenticLoad()
        var seen: [UInt16: Int] = [:] // calling site -> return target
        step(c, maxSteps: 3_000_000) { prev, pc in
            if pc == 0xFFEF, (0xC100...0xC1FF).contains(prev) {
                seen[prev] = self.returnTarget(c)
            }
            return seen.count == 3
        }
        #expect(seen == [0xC102: 0xC105, 0xC107: 0xC10A, 0xC118: 0xC11B])
    }

    /// A program loaded authentically and now running silently OUTSIDE the
    /// ACI (here Lunar Lander at its prompt) must save with the exemption,
    /// however long the tape signal lingers.
    @Test func authenticallyLoadedProgramRunningOutsideTheACISavesTheExemption() throws {
        let c = makeController()
        c.connectEverything()
        c.authenticLoads = true
        c.turboFactor = 1
        let lander = try #require(TapeLibrary.tapes.first { $0.name == "Lunar Lander" })
        c.insert(lander)
        try #require(c.nowLoading != nil)
        var frames = 0
        while c.nowLoading != nil && frames < 20_000 { c.tickForTesting(); frames += 1 }
        try #require(c.nowLoading == nil)
        for _ in 0..<600 { c.tickForTesting() } // the program is up, waiting silently
        let pc = c.machine.pc
        try #require((0x0200..<0xC000).contains(Int(pc))) // running, outside the ACI
        try #require(c.looksCrashed == false)
        #expect(try savedExemption(c) == true)

        // Snapshot BEFORE makeController(): a new Apple1 resets the shared fake6502 CPU.
        let saved = try #require(c.encodeBenchState())
        let restored = makeController()
        try #require(restored.applyBenchState(saved))
        for _ in 0..<300 { restored.tickForTesting() }
        #expect(restored.looksCrashed == false)
    }

    /// STOP cancels the deck but the CPU is still inside the loader, so a
    /// save then restore would never get its tape.
    @Test func stopMidAuthenticLoadWhileTheLoaderRunsSavesNoExemption() throws {
        let c = try freshAuthenticLoad()
        for _ in 0..<60 { c.tickForTesting() }
        try #require((0xC100...0xC1FF).contains(Int(c.machine.pc)))
        c.stopTape()
        try #require(c.nowLoading == nil)
        try #require((0xC100...0xC1FF).contains(Int(c.machine.pc)))
        #expect(try savedExemption(c) == false)

        // Snapshot BEFORE makeController(): a new Apple1 resets the shared fake6502 CPU.
        let saved = try #require(c.encodeBenchState())
        let restored = makeController()
        try #require(restored.applyBenchState(saved))
        #expect(restored.nowLoading == nil)
        for _ in 0..<300 { restored.tickForTesting() } // 121 silent frames, then flagged
        #expect(restored.looksCrashed)
    }

    /// While the ACI echoes it is INSIDE the monitor's ECHO ($FFEF-$FFF7), called
    /// from one of its three real call sites ($C102, $C107, $C118): still the
    /// loader, so still no exemption. Each site is reached by real execution.
    @Test(arguments: [
        (site: UInt16(0xC102), target: 0xC105),
        (site: UInt16(0xC107), target: 0xC10A),
        (site: UInt16(0xC118), target: 0xC11B),
    ])
    func saveInsideEchoCalledByTheACISavesNoExemption(site: UInt16, target: Int) throws {
        let c = try freshAuthenticLoad()
        // Real execution up to the first echo from this call site.
        try #require(step(c, maxSteps: 3_000_000) { prev, pc in
            pc == 0xFFEF && prev == site
        })
        try #require(returnTarget(c) == target)
        c.stopTape() // isolate the CPU-state rule from the deck/afterTape state
        for pcTarget: UInt16 in [0xFFEF, 0xFFF2, 0xFFF7] { // BIT, BMI, RTS of ECHO
            if c.machine.pc != pcTarget {
                try #require(step(c, maxSteps: 200_000) { _, pc in pc == pcTarget })
            }
            try #require(returnTarget(c) == target)
            #expect(try savedExemption(c) == false, "pc \(String(c.machine.pc, radix: 16))")
        }

        // Snapshot BEFORE makeController(): a new Apple1 resets the shared fake6502 CPU.
        let saved = try #require(c.encodeBenchState())
        let restored = makeController()
        try #require(restored.applyBenchState(saved))
        for _ in 0..<300 { restored.tickForTesting() }
        #expect(restored.looksCrashed) // the ACI resumes, hears no tape, stays silent
    }

    /// A user program that merely calls ECHO (return address outside the ACI)
    /// is an ordinary running program: the exemption survives the save.
    @Test func userProgramCallingEchoFromOutsideTheACIKeepsTheExemption() throws {
        let c = makeController()
        c.connectEverything()
        // LDA #'A'; JSR $FFEF; JMP $0300  (the JSR is at $0302)
        c.machine.load([0xA9, 0xC1, 0x20, 0xEF, 0xFF, 0x4C, 0x00, 0x03], at: 0x0300)
        let demo = DemoProgram(name: "Echo loop", needsBASIC: false, text: "300R\n")
        try #require(c.run(demo))
        for _ in 0..<60 { c.tickForTesting() }
        try #require(step(c, maxSteps: 200_000) { prev, pc in
            pc == 0xFFEF && prev == 0x0302
        })
        try #require(returnTarget(c) == 0x0305)
        #expect(try savedExemption(c) == true)
    }

    /// The return-address read wraps inside page 1: with SP at $FE or $FF the
    /// bytes are at $01FF/$0100 and $0100/$0101, never past $01FF; SP $00 (no wrap)
    /// pins the plain sp+1/sp+2 read (not sp/sp+1).
    /// (Controlled stack setup, not real execution: the monitor image of a real
    /// ACI call is moved to the top of the stack; the pc/return are real values.)
    @Test(arguments: [UInt8(0x00), UInt8(0xFE), UInt8(0xFF)])
    func echoReturnAddressReadWrapsWithinTheStackPage(sp: UInt8) throws {
        let c = try silentLoop(asDemo: true)
        var snap = c.machine.takeSnapshot()
        var mem = [UInt8](snap.mem)
        // the ACI's real return target $C11B is stored as $C11A (JSR pushes PC-1)
        mem[0x0100 + ((Int(sp) + 1) & 0xFF)] = 0x1A
        mem[0x0100 + ((Int(sp) + 2) & 0xFF)] = 0xC1
        // the bytes just past the page must NOT be what is read: $FF there would
        // make an unwrapped read yield $C200 (lo) or $FF1B (hi), outside the window
        mem[0x0200] = 0xFF
        mem[0x0201] = 0x00
        snap.mem = Data(mem)
        snap.sp = sp
        snap.pc = 0xFFEF
        c.machine.restore(snap)
        try #require(c.machine.pc == 0xFFEF)
        try #require(c.machine.registers.sp == sp)
        try #require(returnTarget(c) == 0xC11B)
        #expect(try savedExemption(c) == false)
    }

    /// The return target is the stacked address PLUS ONE (JSR pushes PC-1, RTS
    /// adds 1): the window edges must be judged on the target, not the stacked value.
    /// (Controlled stack setup at SP $F0, pc = $FFEF in ECHO.)
    @Test(arguments: [
        (stacked: 0xC0FF, loaderActive: true),   // target $C100: first window byte
        (stacked: 0xC1FE, loaderActive: true),   // target $C1FF: last window byte
        (stacked: 0xC1FF, loaderActive: false),  // target $C200: just past the window
        (stacked: 0xC0FE, loaderActive: false),  // target $C0FF: just before it
    ])
    func echoReturnTargetIsTheStackedAddressPlusOne(stacked: Int, loaderActive: Bool) throws {
        let c = try silentLoop(asDemo: true)
        var snap = c.machine.takeSnapshot()
        var mem = [UInt8](snap.mem)
        let sp = 0xF0
        mem[0x0100 + sp + 1] = UInt8(stacked & 0xFF)
        mem[0x0100 + sp + 2] = UInt8(stacked >> 8)
        snap.mem = Data(mem)
        snap.sp = UInt8(sp)
        snap.pc = 0xFFEF
        c.machine.restore(snap)
        try #require(c.machine.pc == 0xFFEF)
        try #require(returnTarget(c) == stacked + 1)
        #expect(try savedExemption(c) == !loaderActive)
    }

    /// Both edges of the ACI ROM window are real addresses the loader executes:
    /// $C100 (its first instruction) and $C1FF (the RTS ending $C1F1).
    @Test func saveAtTheEdgesOfTheACIWindowSavesNoExemption() throws {
        let d = try freshAuthenticLoad()
        try #require(step(d, maxSteps: 3_000_000) { _, pc in pc == 0xC100 })
        d.stopTape() // isolate the CPU-state rule from the deck/afterTape state
        #expect(try savedExemption(d) == false)

        let e = try freshAuthenticLoad()
        // $C1FF is reached once the tape's data bytes are being read.
        try #require(step(e, maxSteps: 40_000_000) { _, pc in pc == 0xC1FF })
        e.stopTape()
        #expect(try savedExemption(e) == false)
    }

    @Test func corruptSnapshotIsRejectedWithoutTouchingState() {
        let c = makeController()
        c.connect(.power)
        c.cpuVariant = .m6800
        // Not JSON at all:
        #expect(c.applyBenchState(Data("not a bench".utf8)) == false)
        // Valid JSON, wrong shape:
        #expect(c.applyBenchState(Data(#"{"foo":1}"#.utf8)) == false)
        // Live state is untouched by a rejected restore:
        #expect(c.cpuVariant == .m6800)
        #expect(c.powered)
    }

    // MARK: Missing-part warning

    @Test func missingPartsForLoadReflectsPulledChips() {
        let c = makeController() // starts fully assembled
        let binary = TapeLibrary.tapes.first { if case .binary = $0.kind { return true }; return false }!
        let basic = TapeLibrary.tapes.first { if case .integerBASIC = $0.kind { return true }; return false }!
        #expect(c.missingParts(for: binary).isEmpty)
        c.unplace(.proms)
        #expect(c.missingParts(for: binary).contains(.proms)) // can't run without the PROMs
        c.unplace(.ramX) // bank X is the BASIC upgrade
        #expect(!c.missingParts(for: binary).contains(.ramX)) // a binary doesn't need it
        #expect(c.missingParts(for: basic).contains(.ramX))   // BASIC does
    }

    // MARK: Cassette speed applies to the load that's already running

    @Test func loadSpeedTracksCpuSpeedAndRealtimeToggle() {
        let c = makeController()
        c.connectEverything()
        // Stage an AUTHENTIC load, then play with the dials mid-flight.
        c.authenticLoads = true; c.turboFactor = 1
        c.insert(TapeLibrary.tapes[0]) // Integer BASIC — a raw-bytes tape
        #expect(c.nowLoading != nil)
        #expect(c.loadSpeed == 1)          // real-time
        c.turboFactor = 100
        #expect(c.loadSpeed == 100)        // crank CPU Speed → load speeds up
        c.turboFactor = 1; c.authenticLoads = false
        #expect(c.loadSpeed >= 12)         // drop real-time mid-load → fast-forward
        c.stopTape()
        // A QUICK-staged load keeps its short theater at 1× — running it at
        // 12× chopped the deck whirr after a fraction of a second.
        c.insert(TapeLibrary.tapes[0])
        #expect(c.nowLoading != nil)
        #expect(c.loadSpeed == 1)
    }

    // MARK: Drop zones don't cover each other

    @Test func videoDropZoneClearsTheRAMChips() {
        // The terminal-section chips scatter into row B, level with RAM-X, so
        // a full bounding box would put the video drop zone on top of the
        // RAM-X chips and steal their clicks/drops. The zone is bounded to the
        // top rows; assert it sits entirely above the RAM-X and RAM-W zones.
        let video = BoardView.zone(for: .video)
        #expect(video.maxY <= BoardView.zone(for: .ramX).minY)
        #expect(video.maxY <= BoardView.zone(for: .ramW).minY)
        #expect(video.width > 0 && video.height > 0) // still a real target
    }

    @Test func crankingCpuSpeedMidLoadFinishesItSooner() {
        let c = makeController()
        c.connectEverything()
        c.authenticLoads = true
        let basic = TapeLibrary.tapes.first {
            if case .integerBASIC = $0.kind { return true }; return false
        }!
        // real-time (1×): how many frames the authentic load spans
        c.turboFactor = 1
        c.insert(basic)
        #expect(c.nowLoading != nil)
        var slow = 0
        while c.nowLoading != nil && slow < 200_000 { c.advanceLoad(); slow += 1 }
        #expect(slow > 100, "an authentic real-time load should span many frames")
        // ×100: the SAME tape finishes in far fewer frames
        c.turboFactor = 100
        c.insert(basic)
        #expect(c.nowLoading != nil)
        var fast = 0
        while c.nowLoading != nil && fast < 200_000 { c.advanceLoad(); fast += 1 }
        #expect(fast * 10 < slow,
                "×100 should finish the load far sooner (\(fast) vs \(slow))")
    }

    // MARK: Info-bar facts

    @Test func previousFactNeverIndexesNegative() {
        // The bug: one click on the "previous fact" arrow in the first 15 s
        // gave (0 + -1) % count == -1 and trapped on the array subscript.
        let c = makeController()
        c.previousFact()
        #expect(c.factOffset == -1)
        let count = 7
        #expect(MachineController.factIndex(frame: 0, offset: c.factOffset,
                                            count: count) == count - 1)
        for offset in -50...50 {
            for frame in [0, 899, 900, 54_000] {
                let i = MachineController.factIndex(frame: frame, offset: offset,
                                                    count: count)
                #expect((0..<count).contains(i), "frame \(frame) offset \(offset) → \(i)")
            }
        }
        // Forward rotation is unchanged.
        #expect(MachineController.factIndex(frame: 900 * 3, offset: 1, count: count) == 4)
    }

    // MARK: Keyboard routing

    @Test func textFieldsAndModalsKeepTheirKeys() {
        // The bug: the app-wide monitor fed hex typed into the Scope's
        // address field to the Apple-1 (only a fixed list of sheets was
        // exempt), and a save panel's name field would have lost keys too.
        #expect(MachineController.apple1MayTakeKeys(
            uiHasKeyboard: false, modalUp: false, textInputFocused: false))
        #expect(!MachineController.apple1MayTakeKeys(
            uiHasKeyboard: false, modalUp: false, textInputFocused: true))
        #expect(!MachineController.apple1MayTakeKeys(
            uiHasKeyboard: false, modalUp: true, textInputFocused: false))
        #expect(!MachineController.apple1MayTakeKeys(
            uiHasKeyboard: true, modalUp: false, textInputFocused: false))
    }

    @Test func onlyTheApple1KeyboardRefusesToRepeat() {
        let c = makeController()
        c.connectEverything()
        #expect(c.powered && c.connected.contains(.keyboard))
        let kbdcr: UInt16 = 0xD011
        // Let wozmon set up the PIA so a waiting key shows in KBDCR bit 7.
        c.machine.run(cycles: 200_000)
        #expect(c.machine.busPeek(kbdcr) & 0x80 == 0)
        // A held key's repeats are swallowed and never reach the machine...
        #expect(c.handle(keyCode: 0, characters: "a", command: false, isRepeat: true))
        #expect(c.machine.busPeek(kbdcr) & 0x80 == 0, "a repeat must not press")
        // ...the first press does...
        #expect(c.handle(keyCode: 0, characters: "a", command: false))
        #expect(c.machine.busPeek(kbdcr) & 0x80 != 0)
        // ...and keys the Apple-1 has no use for (arrows) repeat normally,
        // as do ⌘-shortcuts.
        #expect(!c.handle(keyCode: 123, characters: "\u{F702}", command: false, isRepeat: true))
        #expect(!c.handle(keyCode: 6, characters: "z", command: true, isRepeat: true))
    }

    // MARK: Custom tape limits

    private func tempURL(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fl-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name)
    }

    @Test func oversizedCustomTapeIsRefusedWithAMessage() throws {
        // The bug: any file of any size was read and its FSK audio
        // synthesized on the main thread (~265 samples per byte).
        let c = makeController()
        c.connectEverything()
        let big = tempURL("huge.bin")
        try Data(count: MachineController.maxCustomTapeBytes + 1).write(to: big)
        c.insertCustom(url: big)
        #expect(c.nowLoading == nil, "an oversized tape must not start loading")
        let message = try #require(c.customTapeError)
        #expect(message.contains("huge.bin") && message.contains("64 KB"))

        // A tape at the limit still loads, and clears the old error.
        let ok = tempURL("fits.bin")
        try Data(repeating: 0xEA, count: MachineController.maxCustomTapeBytes).write(to: ok)
        c.insertCustom(url: ok)
        #expect(c.customTapeError == nil)
        #expect(c.nowLoading == "fits")
    }

    @Test func tapeDecoderCapsDurationAndSizeAndStillRoundTrips() throws {
        let c = makeController()
        let wav = tempURL("t.wav")
        let bytes: [UInt8] = [0xA9, 0x0D, 0x20, 0xEF, 0xFF]
        try c.sound.writeTapeWAV(bytes: bytes, to: wav) // 10 s leader
        #expect(try TapeDecoder.decode(url: wav) == bytes, "chunked decode round-trips")
        #expect(throws: TapeDecoder.DecodeError.self) {
            try TapeDecoder.decode(url: wav, maxSeconds: 5)
        }
        #expect(throws: TapeDecoder.DecodeError.tooLarge(bytes: 5)) {
            try TapeDecoder.decode(url: wav, maxBytes: 4)
        }
    }

    @Test func tapeDurationMatchesRenderedAudio() {
        // tapePlay reports duration without rendering; it must agree with
        // what rendering would produce (authentic loads time off it).
        let phases = TapeEncoding.phases(bytes: [0x00, 0xFF, 0x5A], leaderSeconds: 0.6)
        let rendered = Double(SoundEngine.tapeSamples(phases: phases).count) / SoundEngine.tapeRate
        #expect(SoundEngine.tapeDuration(phases: phases) == rendered)
    }

    // MARK: Accessibility

    @Test func screenTextIsExposedToVoiceOver() {
        // The bug: the 40×24 display was a bare Canvas with no text at all.
        let c = makeController()
        c.connectEverything()
        c.machine.run(cycles: 200_000) // wozmon prints its "\\" prompt
        c.machine.type("FF00\n")
        c.machine.displayCyclesPerChar = 0
        c.machine.run(cycles: 2_000_000)
        let text = TerminalView.accessibleText(c.machine.terminal)
        #expect(text.contains("FF00: D8"), "screen text: \(text)")
        #expect(text.contains("Cursor on line"))
        #expect(!text.contains("  \n"), "trailing blanks are trimmed")
    }

    @Test func hexLookingTapeNameStillLoadsAt0300() throws {
        // The bug: "2048.bin" (no "@") parsed as load address $2048, where
        // there is no RAM. Only "name@ADDR.bin" names an address.
        func load(_ file: String) throws -> MachineController {
            let c = makeController()
            c.connectEverything()
            let url = tempURL(file)
            try Data([0xA9, 0x42, 0x60]).write(to: url)
            c.insertCustom(url: url)
            var spins = 0
            while c.nowLoading != nil && spins < 10_000 { c.advanceLoad(); spins += 1 }
            return c
        }
        let plain = try load("2048.bin")
        #expect(plain.machine.peek(0x0300) == 0xA9)
        let addressed = try load("demo@0280.bin")
        #expect(addressed.machine.peek(0x0280) == 0xA9)
    }

    // MARK: Own tapes without a BASIC in the app (iPhone and iPad)

    /// A powered machine whose app has no Integer BASIC of its own.
    private func phoneController() -> MachineController {
        let c = makeController()
        c.bundledBASIC = nil
        c.connectEverything()
        return c
    }

    /// Plays a file to the end of its load and lets the program run a while.
    private func play(_ data: Data, as file: String, on c: MachineController, seconds: Int = 20) throws {
        let url = tempURL(file)
        try data.write(to: url)
        c.insertCustom(url: url)
        finishLoad(c, seconds: seconds)
    }

    private func finishLoad(_ c: MachineController, seconds: Int = 20) {
        var spins = 0
        while c.nowLoading != nil && spins < 100_000 { c.advanceLoad(); spins += 1 }
        for _ in 0..<(seconds * 60) {
            c.pumpAutoTypeForTesting()
            c.machine.run(cycles: Apple1.cyclesPerFrame)
        }
    }

    @Test func basicProgramWithoutBASICSaysSo() throws {
        let c = phoneController()
        try play(Data("10 PRINT \"HI\"\n20 END\n".utf8), as: "hi.txt", on: c, seconds: 0)
        #expect(c.nowLoading == nil)
        let message = try #require(c.customTapeError)
        #expect(message.contains("hi.txt") && message.contains("Integer BASIC tape first"), "\(message)")

        c.customTapeError = nil
        try play(Data("Dear diary,\nno program here.\n".utf8), as: "diary.txt", on: c, seconds: 0)
        #expect(c.customTapeError?.contains("No Apple-1 program") == true, "\(c.customTapeError ?? "nil")")
        c.customTapeError = nil
        try play(Data(), as: "nothing.bin", on: c, seconds: 0)
        #expect(c.customTapeError?.contains("empty") == true)
    }

    @Test func ownBASICTapeRunsAndThenBASICProgramsDo() throws {
        let basic = Data(try ROM.integerBASIC())
        let listing = Data("10 PRINT \u{201C}HELLO FROM A FILE\u{201D}\r\n20 END\r\n".utf8)
        // no address in the name: it is recognized
        let c = phoneController()
        try play(basic, as: "my basic.bin", on: c)
        #expect(c.customTapeError == nil)
        #expect(c.machine.terminal.transcript.contains("E000R"))
        #expect(c.machine.terminal.transcript.hasSuffix(">"), "\(c.machine.terminal.transcript.suffix(40))")
        try play(listing, as: "hello.txt", on: c)
        #expect(c.machine.terminal.transcript.contains("RUN\nHELLO FROM A FILE"),
                "\(c.machine.terminal.transcript.suffix(200))")
        #expect(c.machine.holdsBASICProgram)

        // the machine forgets it when the power goes; the app doesn't
        c.disconnect(.power)
        try play(listing, as: "hello.txt", on: c)
        #expect(c.customTapeError == nil)
        #expect(c.machine.terminal.transcript.hasSuffix("HELLO FROM A FILE\n\n>")
                || c.machine.terminal.transcript.contains("HELLO FROM A FILE"))
    }

    @Test func ownBASICTapeAsMonitorTextOrARecording() async throws {
        let bytes = try ROM.integerBASIC()
        let text = "004A: 00 08 00 10\n" + TapeText.encode(bytes: bytes, from: 0xE000)
        let c = phoneController()
        try play(Data(text.utf8), as: "basic.woz.txt", on: c)
        #expect(c.machine.terminal.transcript.hasSuffix(">"), "\(c.machine.terminal.transcript.suffix(40))")

        let d = phoneController()
        let wav = tempURL("tape one.wav")
        try d.sound.writeTapeWAV(bytes: bytes, to: wav)
        d.insertCustom(url: wav)
        await d.customDecode?.value
        #expect(d.customTapeError == nil)
        finishLoad(d)
        #expect(d.machine.terminal.transcript.hasSuffix(">"), "\(d.machine.terminal.transcript.suffix(40))")
    }

    @Test func savedBASICProgramNeedsBASICAndWarmStartsIt() throws {
        // the two ranges Record to Cassette saves for a BASIC program
        let mac = makeController()
        mac.connectEverything()
        try play(Data("10 PRINT \"SAVED\"\n20 END\n".utf8), as: "p.txt", on: mac)
        let saved = TapeText.encode(bytes: mac.machine.read(from: 0x4A, to: 0xFF), from: 0x4A) + "\n"
            + TapeText.encode(bytes: mac.machine.read(from: 0x300, to: 0xFFF), from: 0x300)

        let c = phoneController()
        try play(Data(saved.utf8), as: "saved.woz.txt", on: c, seconds: 0)
        #expect(c.customTapeError?.contains("Integer BASIC tape first") == true)
        c.customTapeError = nil
        try play(Data(try ROM.integerBASIC()), as: "basic.bin", on: c)
        try play(Data(saved.utf8), as: "saved.woz.txt", on: c)
        c.machine.type("RUN\n")
        c.machine.run(cycles: 5_000_000)
        #expect(c.machine.terminal.transcript.contains("RUN\nSAVED"), "\(c.machine.terminal.transcript.suffix(120))")
    }

    @Test func monitorTextStartsAtTheProgramNotAtItsZeroPage() throws {
        let c = phoneController()
        // prints ! forever from $0280, with a setting at $44 and a run line
        let program = "44: 21\n0280: A5 44\n: 20 EF FF 4C 80 02\n"
        for text in [program, program + "280R\n"] {
            try play(Data(text.utf8), as: "bang.txt", on: c, seconds: 5)
            #expect(c.customTapeError == nil)
            #expect(c.machine.terminal.transcript.hasSuffix("!!!!"), "\(c.machine.terminal.transcript.suffix(40))")
        }
    }

    @Test func theCassetteInterfaceROMIsNotNeededToLoadATape() throws {
        let c = phoneController()
        c.machine.aciInstalled = false
        try play(Data([0xA9, 0xAA, 0x20, 0xEF, 0xFF, 0x4C, 0x00, 0x03]), as: "stars.bin", on: c, seconds: 5)
        #expect(c.machine.terminal.transcript.hasSuffix("****"), "\(c.machine.terminal.transcript.suffix(40))")
    }

    @Test func restoringASnapshotCancelsAnInFlightLoad() throws {
        let c = makeController()
        c.connectEverything()
        c.machine.load([0x11, 0x22], at: 0x0300)
        let saved = try #require(c.encodeBenchState())
        let tape = try #require(TapeLibrary.tapes.first)
        c.insert(tape)
        #expect(c.nowLoading != nil)
        #expect(c.applyBenchState(saved))
        #expect(c.nowLoading == nil, "the old session's load must not survive")
        for _ in 0..<400 { c.advanceLoad(); c.pumpAutoTypeForTesting() }
        #expect(c.machine.peek(0x0300) == 0x11 && c.machine.peek(0x0301) == 0x22,
                "restored RAM must not be overwritten by the cancelled tape")
    }

    @Test func aLateAudioDecodeNeverStagesAfterStopResetRestoreOrAnotherLoad() async throws {
        // The off-main decode wasn't tracked, so STOP, a snapshot restore
        // or another tape during the decode was undone when the old decode
        // finished and staged its tape anyway.
        let c = makeController()
        c.connectEverything()
        let wav = tempURL("late.wav")
        try c.sound.writeTapeWAV(bytes: [0xA9, 0x01, 0x60], to: wav)

        c.insertCustom(url: wav)
        let stopped = try #require(c.customDecode)
        c.stopTape()
        await stopped.value
        #expect(c.nowLoading == nil, "STOP during decode must stick")
        #expect(c.customTapeError == nil)

        let saved = try #require(c.encodeBenchState())
        c.insertCustom(url: wav)
        let restored = try #require(c.customDecode)
        #expect(c.applyBenchState(saved))
        await restored.value
        #expect(c.nowLoading == nil, "a restore during decode must stick")

        c.insertCustom(url: wav)
        let reset = try #require(c.customDecode)
        c.reset()
        await reset.value
        #expect(c.nowLoading == nil, "RESET during decode must stick")

        // Another tape inserted during the decode wins — on the authentic
        // ACI path (which doesn't go through stageLoad) as well as showcase.
        for authentic in [true, false] {
            c.authenticLoads = authentic
            c.insertCustom(url: wav)
            let superseded = try #require(c.customDecode)
            let tape = try #require(TapeLibrary.tapes.first {
                if case .integerBASIC = $0.kind { return true } else { return false }
            })
            c.insert(tape)
            #expect(c.nowLoading == tape.name)
            await superseded.value
            #expect(c.nowLoading == tape.name,
                    "authentic=\(authentic): the late decode must not replace the new load")
            c.stopTape()
        }
        c.authenticLoads = false

        // Left alone, the same recording does load.
        c.insertCustom(url: wav)
        await c.customDecode?.value
        #expect(c.nowLoading == "late")
        #expect(c.customDecode == nil)
    }

    @Test func tutorialAndStripDropAPendingDecodeOnAnUnpoweredBench() async throws {
        // Tutorial and strip used to be suspected of leaking a pending
        // decode when the bench was already unpowered. They don't:
        // disconnect(.power) cancels unconditionally. This pins that down,
        // plus STOP's availability.
        let wav = tempURL("pending.wav")
        try makeController().sound.writeTapeWAV(bytes: [0xEA], to: wav)
        for action in ["tutorial", "strip"] {
            let c = makeController()
            #expect(!c.powered)
            c.insertCustom(url: wav)
            let pending = try #require(c.customDecode)
            #expect(c.tapeBusy, "STOP must be available while decoding")
            if action == "tutorial" { c.startTutorial() } else { c.stripBoard() }
            await pending.value
            #expect(c.nowLoading == nil, "\(action) during decode must stick")
            #expect(!c.tapeBusy)
        }
    }

    @Test func cancelledDecodeAndRenderStopWorking() async throws {
        // Cancelling used to only suppress the result; the detached
        // decode/render ran to completion. Both now stop when cancelled.
        let wav = tempURL("cancel.wav")
        try makeController().sound.writeTapeWAV(bytes: [0xEA, 0xEA], to: wav)
        let decode = Task.detached { () throws -> [UInt8] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try TapeDecoder.decode(url: wav)
        }
        await #expect(throws: CancellationError.self) { try await decode.value }

        let phases = TapeEncoding.phases(bytes: [UInt8](repeating: 0x55, count: 4096),
                                         leaderSeconds: 6)
        let render = Task.detached { () -> Int in
            withUnsafeCurrentTask { $0?.cancel() }
            return SoundEngine.tapeSamples(phases: phases).count
        }
        #expect(await render.value == 0)
        #expect(!SoundEngine.tapeSamples(phases: phases).isEmpty, "uncancelled renders fully")
    }

    // MARK: Live BASIC program

    /// Records each question and answers it the same way every time.
    @MainActor private final class Prompter {
        var asked: [DiscardReason] = []
        var answer: DiscardChoice
        var saves = 0
        var saveWorks = true
        init(_ answer: DiscardChoice) { self.answer = answer }
        func install(on c: MachineController) {
            c.discardPrompt = { [self] reason in asked.append(reason); return answer }
            c.stateSaver = { [self] _ in saves += 1; return saveWorks }
        }
    }

    /// A powered bench with BASIC running and one line typed in.
    private func benchHoldingAProgram() -> MachineController {
        let c = makeController()
        c.connectEverything()
        c.machine.displayCyclesPerChar = 0
        c.loadBASIC()
        c.machine.run(cycles: 6_000_000)
        c.machine.type("10 PRINT 6*7\n")
        c.machine.run(cycles: 2_000_000)
        return c
    }

    /// The BASIC program's bytes: PP ($CA) up to HIMEM ($4C).
    private func programBytes(_ c: MachineController) -> [UInt8] {
        let pp = Int(c.machine.peek(0xCA)) | (Int(c.machine.peek(0xCB)) << 8)
        let himem = Int(c.machine.peek(0x4C)) | (Int(c.machine.peek(0x4D)) << 8)
        guard pp < himem else { return [] }
        return (pp..<himem).map { c.machine.peek(UInt16($0)) }
    }

    /// Lets any queued autotype land and the CPU act on it.
    private func letTypingLand(_ c: MachineController) {
        for _ in 0..<60 {
            c.pumpAutoTypeForTesting()
            c.machine.run(cycles: 200_000)
        }
    }

    private func bareBench() -> MachineController {
        let c = makeController()
        c.connectEverything()
        c.machine.displayCyclesPerChar = 0
        c.loadBASIC()
        c.machine.run(cycles: 6_000_000)
        return c
    }

    private func savedBench(marker: UInt8) -> Data {
        let c = bareBench()
        c.machine.load([marker], at: 0x0300)
        return c.encodeBenchState()!
    }

    @Test func tutorialAsksBeforeWipingAProgramAndCancelKeepsIt() {
        let c = benchHoldingAProgram()
        #expect(c.holdsLiveProgram)
        let p = Prompter(.cancel)
        p.install(on: c)
        #expect(c.startTutorial(track: 0) == false)
        #expect(p.asked == [.tutorial])
        #expect(c.tutorialStep == nil, "a cancelled tour must not start")
        #expect(c.powered, "a cancelled tour must not pull the power")
        #expect(c.holdsLiveProgram)
        p.answer = .replace
        #expect(c.startTutorial(track: 0))
        #expect(c.tutorialStep != nil)
        #expect(p.asked == [.tutorial, .tutorial])
    }

    @Test func aBASICDemoAsksBeforeColdStartingAndCancelKeepsTheProgram() throws {
        let c = benchHoldingAProgram()
        let demo = try #require(Programs.all.first { $0.needsBASIC })
        let pp = c.machine.peek(0xCA)
        let p = Prompter(.cancel)
        p.install(on: c)
        #expect(c.run(demo) == false)
        #expect(p.asked == [.demo(demo.name)])
        #expect(c.holdsLiveProgram, "a cancelled demo must leave the program in memory")
        #expect(c.machine.peek(0xCA) == pp)
        p.answer = .replace
        #expect(c.run(demo))
        #expect(p.asked.count == 2)
    }

    @Test func aMachineCodeDemoNeverAsks() throws {
        let c = benchHoldingAProgram()
        let demo = try #require(Programs.all.first { !$0.needsBASIC })
        let p = Prompter(.cancel)
        p.install(on: c)
        #expect(c.run(demo))
        #expect(p.asked.isEmpty, "a machine-code demo does not cold-start BASIC")
    }

    @Test func restoreAsksBeforeReplacingAProgramAndCancelLeavesMemoryAlone() {
        let saved = savedBench(marker: 0x11)
        let c = benchHoldingAProgram()
        c.machine.load([0x99], at: 0x0300)
        let p = Prompter(.cancel)
        p.install(on: c)
        #expect(c.restoreBench(from: saved) == false)
        #expect(p.asked == [.restore])
        #expect(c.machine.peek(0x0300) == 0x99, "a cancelled restore must not touch memory")
        #expect(c.holdsLiveProgram)
        p.answer = .replace
        #expect(c.restoreBench(from: saved))
        #expect(c.machine.peek(0x0300) == 0x11)
    }

    @Test func restoreOfAnUnusableFileNeverAsks() {
        let c = benchHoldingAProgram()
        let p = Prompter(.replace)
        p.install(on: c)
        #expect(c.restoreBench(from: Data("not a bench".utf8)) == false)
        #expect(p.asked.isEmpty, "a file that would be rejected anyway needs no question")
    }

    @Test func saveFirstGoesAheadOnlyWhenTheStateWasSaved() {
        let saved = savedBench(marker: 0x11)
        let c = benchHoldingAProgram()
        c.machine.load([0x99], at: 0x0300)
        let p = Prompter(.saveFirst)
        p.saveWorks = false
        p.install(on: c)
        #expect(c.restoreBench(from: saved) == false, "a cancelled or failed save must stop the restore")
        #expect(p.saves == 1)
        #expect(c.machine.peek(0x0300) == 0x99)
        p.saveWorks = true
        #expect(c.restoreBench(from: saved))
        #expect(p.saves == 2)
        #expect(c.machine.peek(0x0300) == 0x11)
    }

    @Test func quitAsksWhenAProgramIsLiveAndCancelStays() {
        // Closing the last window and Quit both end in shouldTerminate().
        let c = benchHoldingAProgram()
        let p = Prompter(.cancel)
        p.install(on: c)
        #expect(c.shouldTerminate() == false)
        p.answer = .replace
        #expect(c.shouldTerminate())
        p.answer = .saveFirst
        #expect(c.shouldTerminate())
        #expect(p.saves == 1)
        #expect(p.asked == [.quit, .quit, .quit])
    }

    @Test func nothingAsksWhenMemoryHoldsNoProgram() throws {
        // An unpowered bench, and a powered one with BASIC at its prompt and no lines.
        let off = makeController()
        let benches = [off, bareBench()]
        for c in benches {
            #expect(!c.holdsLiveProgram)
            let p = Prompter(.cancel)
            p.install(on: c)
            #expect(c.shouldTerminate())
            #expect(c.restoreBench(from: savedBench(marker: 0x11)))
            let demo = try #require(Programs.all.first { $0.needsBASIC })
            #expect(c.run(demo))
            #expect(c.startTutorial(track: 0))
            #expect(p.asked.isEmpty)
        }
    }

    @Test func theColdStartPaletteActionAsksAndCancelKeepsTheProgram() {
        let c = benchHoldingAProgram()
        let program = programBytes(c)
        #expect(!program.isEmpty)
        let p = Prompter(.cancel)
        p.install(on: c)
        #expect(c.coldStartBASIC() == false)
        #expect(p.asked == [.coldStart])
        letTypingLand(c)
        #expect(c.holdsLiveProgram, "a cancelled cold start must leave the program in memory")
        #expect(programBytes(c) == program, "the program's bytes must be identical after Cancel")
        p.answer = .replace
        #expect(c.coldStartBASIC())
        #expect(p.asked == [.coldStart, .coldStart])
    }

    @Test func theTwoLinerPaletteActionAsksAndCancelTypesNothing() {
        let c = benchHoldingAProgram()
        let program = programBytes(c)
        #expect(!program.isEmpty)
        let p = Prompter(.cancel)
        p.install(on: c)
        #expect(c.typeClassicTwoLiner() == false)
        #expect(p.asked == [.twoLiner])
        letTypingLand(c)
        #expect(c.holdsLiveProgram)
        #expect(programBytes(c) == program, "the program's bytes must be identical after Cancel and any typing")
        p.answer = .replace
        #expect(c.typeClassicTwoLiner())
        #expect(p.asked == [.twoLiner, .twoLiner])
    }

    @Test func nothingAsksFromThePaletteWhenMemoryHoldsNoProgram() {
        let c = bareBench()
        let p = Prompter(.cancel)
        p.install(on: c)
        #expect(c.coldStartBASIC())
        #expect(c.typeClassicTwoLiner())
        #expect(p.asked.isEmpty)
    }

    @Test func aBASICSessionSurvivesAPowerCycleAndARestore() {
        // At the controller level: the saved bench carries bank X.
        let c = benchHoldingAProgram()
        let data = c.encodeBenchState()!
        c.disconnect(.power)
        c.connect(.power) // DRAM wakes as noise
        #expect(!c.machine.holdsBASICProgram)
        #expect(c.applyBenchState(data))
        #expect(c.machine.holdsBASICProgram)
        let before = c.machine.terminal.transcript.count
        c.machine.type("RUN\n")
        c.machine.run(cycles: 2_000_000)
        #expect(String(c.machine.terminal.transcript.dropFirst(before)).contains("42"))
    }
}
