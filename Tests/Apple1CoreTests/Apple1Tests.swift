import Testing
import Foundation
@testable import Apple1Core

/// Run until the transcript contains `needle` or the cycle budget runs out.
@discardableResult
func runUntil(_ machine: Apple1, contains needle: String,
              maxCycles: Int = 20_000_000) -> Bool {
    var spent = 0
    while spent < maxCycles {
        machine.run(cycles: 10_000)
        spent += 10_000
        if machine.terminal.transcript.contains(needle) { return true }
    }
    return false
}

@Suite(.serialized) struct Apple1Tests {

    @Test func wozmonBootsAndPrompts() throws {
        let m = try Apple1()
        // On reset the monitor prints "\" then CR and waits for input.
        #expect(runUntil(m, contains: "\\", maxCycles: 1_000_000))
    }

    @Test func wozmonEchoesAndExaminesMemory() throws {
        let m = try Apple1()
        m.type("FF00.FF0F\n")
        // The monitor dumps 8 bytes per line; the ROM starts D8 58 A0 7F.
        #expect(runUntil(m, contains: "FF00: D8 58 A0 7F 8C 12 D0 A9"))
        #expect(m.terminal.transcript.contains("FF08:"))
    }

    @Test func wozmonDepositsBytes() throws {
        let m = try Apple1()
        m.type("300: A9 8D 20 EF FF\n")
        runUntil(m, contains: "0300: A9")
        #expect(m.peek(0x0300) == 0xA9)
        #expect(m.peek(0x0301) == 0x8D)
        #expect(m.peek(0x0304) == 0xFF)
    }

    @Test func runsTheOperationManualSampleProgram() throws {
        // The 1976 Operation Manual's first program: print the character
        // set forever (LDA #0; TAX; loop: JSR ECHO; INX; TXA; JMP loop).
        let m = try Apple1()
        m.type("0:A9 0 AA 20 EF FF E8 8A 4C 2 0\n")
        m.run(cycles: 200_000)
        m.type("0R\n")
        // Each 128-char pass wraps the 40-column screen after CR at $0D:
        // chars $48-$6F land at the start of a line, so H..Z is contiguous.
        #expect(runUntil(m, contains: "HIJKLMNOPQRSTUVWXYZ"))
    }

    @Test func decimalModeArithmeticIsBCD() throws {
        // The stock fake6502 decimal code adjusted A and then stored the
        // binary sum over it, so BCD never happened (Lunar Lander showed
        // heights like 05B0). Known-good NMOS results, carry included.
        let m = try Apple1()
        let program: [UInt8] = [
            0xF8,                                           // SED
            0x18, 0xA9, 0x58, 0x69, 0x46, 0x85, 0x10,       // 58+46 = 04 C=1
            0x08, 0x68, 0x85, 0x11,                         //   (P)
            0x38, 0xA9, 0x12, 0x69, 0x34, 0x85, 0x12,       // 12+34+1 = 47
            0x18, 0xA9, 0x99, 0x69, 0x01, 0x85, 0x13,       // 99+01 = 00 C=1
            0x38, 0xA9, 0x46, 0xE9, 0x12, 0x85, 0x14,       // 46-12 = 34
            0x38, 0xA9, 0x40, 0xE9, 0x13, 0x85, 0x15,       // 40-13 = 27
            0x38, 0xA9, 0x12, 0xE9, 0x21, 0x85, 0x16,       // 12-21 = 91 C=0
            0x08, 0x68, 0x85, 0x17,                         //   (P)
            0x18, 0xA9, 0x32, 0xE9, 0x02, 0x85, 0x18,       // 32-02-1 = 29
            0xD8, 0x4C, 0x1F, 0xFF,                         // CLD; back to wozmon
        ]
        m.load(program, at: 0x0300)
        runUntil(m, contains: "\\", maxCycles: 1_000_000)
        m.type("300R\n")
        m.run(cycles: 1_000_000)
        #expect(m.peek(0x10) == 0x04)
        #expect(m.peek(0x11) & 0x01 == 0x01, "58+46 carries out")
        #expect(m.peek(0x12) == 0x47)
        #expect(m.peek(0x13) == 0x00)
        #expect(m.peek(0x14) == 0x34)
        #expect(m.peek(0x15) == 0x27)
        #expect(m.peek(0x16) == 0x91)
        #expect(m.peek(0x17) & 0x01 == 0x00, "12-21 borrows")
        #expect(m.peek(0x18) == 0x29)
    }

    @Test func decimalModeTakesNoExtraCycleOnNMOS() throws {
        // The NMOS 6502 times ADC/SBC identically in binary and decimal mode
        // (only the 65C02 adds a cycle). fake6502 charged one extra.
        let m = try Apple1()
        let program: [UInt8] = [
            0xF8,             // SED
            0x69, 0x01,       // ADC #$01   (decimal)
            0xE9, 0x01,       // SBC #$01   (decimal)
            0x65, 0x10,       // ADC $10    (decimal, zero page)
            0xD8,             // CLD
            0x69, 0x01,       // ADC #$01   (binary)
            0xE9, 0x01,       // SBC #$01   (binary)
            0x65, 0x10,       // ADC $10    (binary, zero page)
        ]
        m.load(program, at: 0x0300)
        var snap = m.takeSnapshot()
        snap.pc = 0x0300
        m.restore(snap)
        func step() -> UInt64 {
            let t0 = m.totalCycles
            m.run(cycles: 1) // exactly one instruction
            return m.totalCycles - t0
        }
        let decimal = (0..<4).map { _ in step() }
        let binary = (0..<4).map { _ in step() }
        #expect(m.pc == 0x030E)
        #expect(decimal == [2, 2, 2, 3])
        #expect(binary == [2, 2, 2, 3])
    }

    @Test func pulledPIAPrintsNothing() throws {
        // The bug: busWrite ignored piaInstalled, so with the PIA pulled the
        // monitor's STA DSP still reached the terminal and "\\" appeared.
        let m = try Apple1()
        m.piaInstalled = false
        m.reset()
        m.run(cycles: 1_000_000)
        #expect(m.terminal.transcript.isEmpty)
        // Seat it again and the prompt comes back.
        m.piaInstalled = true
        m.reset()
        #expect(runUntil(m, contains: "\\", maxCycles: 1_000_000))
    }

    @Test func resetClearsDecimalAndSetsInterruptDisable() throws {
        // The bug: reset6502() only OR-ed in the constant bit, so a program
        // that ran SED left decimal mode on across ⌘R, and I was never set.
        let m = try Apple1()
        runUntil(m, contains: "\\", maxCycles: 1_000_000)
        m.load([0xF8, 0x58, 0x4C, 0x02, 0x03], at: 0x0300) // SED; CLI; JMP $0302
        m.type("300R\n")
        m.run(cycles: 200_000)
        let before = m.registers.status
        #expect(before & 0x08 != 0, "program left D set")
        #expect(before & 0x04 == 0, "program left I clear")
        m.reset()
        let after = m.registers.status
        #expect(after & 0x08 == 0, "RESET must clear D")
        #expect(after & 0x04 != 0, "RESET must set I")
        #expect(m.pc == 0xFF00)
        // ...and the monitor still works after the reset.
        runUntil(m, contains: "\\", maxCycles: 1_000_000)
        m.type("FF00\n")
        #expect(runUntil(m, contains: "FF00: D8", maxCycles: 2_000_000))
    }

    @Test func integerBASICBootsAndRunsAProgram() throws {
        let m = try Apple1()
        m.load(try ROM.integerBASIC(), at: 0xE000)
        m.type("E000R\n")
        #expect(runUntil(m, contains: ">"), "BASIC should print its > prompt")
        m.type("10 PRINT \"HELLO FROM 1976\"\n")
        m.type("20 END\n")
        m.type("RUN\n")
        #expect(runUntil(m, contains: "HELLO FROM 1976"))
    }

    @Test func displayGovernorThrottlesTo60cps() throws {
        let m = try Apple1()
        m.displayCyclesPerChar = Apple1.cyclesPerFrame
        m.type("FF00.FFFF\n")
        // One second of CPU time can emit at most ~60 characters.
        m.run(cycles: 1_023_000)
        #expect(m.terminal.transcript.count <= 62)
        #expect(m.terminal.transcript.count > 30)
    }

    @Test func activityCountersTrackBusTraffic() throws {
        let m = try Apple1()
        m.run(cycles: 50_000) // boot: prints "\" and CR through the PIA
        var a = m.takeActivity()
        #expect(a.rom > 0, "wozmon executes from the PROMs")
        m.run(cycles: 100_000) // now idle at the prompt, just polling
        a = m.takeActivity()
        #expect(a.pia == 0, "idle polling is not I/O activity")
        m.type("A\n")
        m.run(cycles: 100_000)
        a = m.takeActivity()
        #expect(a.pia > 0, "consuming keys and echoing counts as PIA activity")
    }

    @Test func powerCycleLosesRAMAndScreen() throws {
        let m = try Apple1()
        m.type("300: A9 5C\n")
        runUntil(m, contains: "0300: A9")
        #expect(m.peek(0x0300) == 0xA9)
        #expect(m.terminal.line(0).contains("\\"))
        m.powerDown()
        #expect(m.terminal.line(0).trimmingCharacters(in: .whitespaces).isEmpty)
        m.powerUp()
        // DRAM woke up as noise; deposited bytes shouldn't have survived
        // as a coherent pair, and the monitor must boot fresh.
        #expect(!(m.peek(0x0300) == 0xA9 && m.peek(0x0301) == 0x5C))
        #expect(runUntil(m, contains: "\\", maxCycles: 1_000_000))
    }

    @Test func terminalRendersLikeTheHardware() throws {
        var t = Terminal()
        for b in Array("HELLO".utf8) { t.put(b) }
        #expect(t.line(0).hasPrefix("HELLO"))
        // The 2513 only has 64 glyphs: lowercase 'h' ($68) renders as the
        // 6-bit-truncated '(' ($28), exactly as on real hardware.
        t.put(0x68)
        #expect(t.line(0).hasPrefix("HELLO("))
        for _ in 0..<30 { t.put(0x0D) }
        #expect(t.cursorY == Terminal.rows - 1)
    }

    @Test func snapshotRoundTripsMachineState() throws {
        let m = try Apple1()
        m.type("300: A9 7E\n")
        runUntil(m, contains: "0300: A9")
        let snap = m.takeSnapshot()
        let savedPC = m.registers.pc
        m.load([0x00, 0x00], at: 0x0300) // diverge from the snapshot
        #expect(m.peek(0x0300) == 0x00)
        m.restore(snap)
        #expect(m.peek(0x0300) == 0xA9)
        #expect(m.peek(0x0301) == 0x7E)
        #expect(m.registers.pc == savedPC)
        #expect(m.terminal.line(0).contains("\\"))
    }

    /// Cold-starts Integer BASIC the way the app does, with the screen delay off.
    private func bootBASIC(_ m: Apple1) throws {
        m.displayCyclesPerChar = 0
        m.load(try ROM.integerBASIC(), at: 0xE000)
        m.type("E000R\n")
        m.run(cycles: 6_000_000)
    }

    @Test func holdsBASICProgramIsFalseOnABareMachineAndOnFreshBASIC() throws {
        let m = try Apple1()
        #expect(!m.holdsBASICProgram, "no BASIC in bank X")
        try bootBASIC(m)
        #expect(!m.holdsBASICProgram, "BASIC is running but holds no lines")
        m.powerUp()
        #expect(!m.holdsBASICProgram, "power-up noise must not read as a program")
    }

    @Test func holdsBASICProgramSeesATypedLineAndAColdStartClearsIt() throws {
        let m = try Apple1()
        try bootBASIC(m)
        m.type("10 PRINT 6*7\n")
        m.run(cycles: 2_000_000)
        #expect(m.holdsBASICProgram, "PP drops below HIMEM once a line is stored")
        // A cold start (reset, then E000R) runs mem_init, which sets PP = HIMEM.
        m.reset()
        m.type("E000R\n")
        m.run(cycles: 6_000_000)
        #expect(!m.holdsBASICProgram, "a cold start puts PP back at HIMEM")
    }

    @Test func aSnapshotRestoreBringsBackTheBASICBankAndASavedSessionRuns() throws {
        // fl-astra-96: the other snapshot tests only touch $0300, so a restore
        // that dropped bank X ($E000-$EFFF, where BASIC lives) still passed.
        // Save at the BASIC prompt with a program, power-cycle (noise in both
        // banks), restore, and RUN the program: it must print 42.
        let m = try Apple1()
        try bootBASIC(m)
        m.type("10 PRINT 6*7\n")
        m.run(cycles: 2_000_000)
        #expect(m.holdsBASICProgram)
        let snap = m.takeSnapshot()
        m.powerUp()
        #expect(!m.holdsBASICProgram, "the power cycle must have wiped both banks")
        m.restore(snap)
        let rom = try ROM.integerBASIC()
        let bankX = (0xE000...0xEFFF).map { m.peek(UInt16($0)) }
        #expect(bankX == rom, "bank X must come back byte for byte")
        #expect(m.holdsBASICProgram)
        let before = m.terminal.transcript.count
        m.type("RUN\n")
        m.run(cycles: 2_000_000)
        #expect(String(m.terminal.transcript.dropFirst(before)).contains("42"),
                "the restored session must resume at the BASIC prompt and run the program")
    }

    @Test func restoreRejectsCorruptMemoryImage() throws {
        // A truncated/hand-edited .a1state must be rejected, not crash with
        // an out-of-bounds access on the next bus read.
        let m = try Apple1()
        m.type("300: A9 42\n")
        runUntil(m, contains: "0300: A9")
        var bad = m.takeSnapshot()
        bad.mem = Data([0x00, 0x01, 0x02]) // wrong size
        m.restore(bad) // guarded — state preserved
        #expect(m.peek(0x0300) == 0xA9)
    }

    @Test func terminalRestoreClampsOutOfRangeCursor() throws {
        var t = Terminal()
        let screen = [UInt8](repeating: 0x20, count: Terminal.columns * Terminal.rows)
        t.restore(screen: screen, cursorX: 9999, cursorY: -5, transcript: "")
        #expect(t.cursorX == Terminal.columns - 1)
        #expect(t.cursorY == 0)
        t.put(0x41) // would have been an out-of-bounds write before the clamp
        #expect(t.line(0).hasSuffix("A"))
    }

    @Test func authenticACILoadBootsBASICAtProductionLeader() throws {
        // The app's authentic load arms the tape at a 6 s leader; a shorter one
        // (an earlier 2.5 s) never locks the ACI ROM and the load silently fails
        // after ~30 s. Lock the working value in via the real ROM read.
        let m = try Apple1()
        m.displayCyclesPerChar = 0
        m.installACI(rom: try ROM.wozaci())
        m.run(cycles: 500_000)
        m.armTape(bytes: try ROM.integerBASIC(), leaderSeconds: 6.0)
        m.type("C100R\n")
        m.run(cycles: 1_000_000)
        m.type("E000.EFFFR\n")
        m.run(cycles: 60_000_000) // 6 s leader + ~31 s data + the ROM's warm-up
        #expect(m.peek(0xE000) == 0x4C, "BASIC cold-start JMP should land at $E000")
        let before = m.terminal.transcript
        m.type("E000R\n")
        m.run(cycles: 4_000_000)
        #expect(String(m.terminal.transcript.dropFirst(before.count)).contains(">"),
                "BASIC prompt should appear after the authentic tape read")
    }

    @Test func pokedLomemGivesBigListingsRoom() throws {
        // Apple-1 Integer BASIC's cold start sets LOMEM=$0800 HIMEM=$1000
        // (mem_init_4k at $EFD3) — 2 KB for program + variables, which the
        // larger cassette listings overflow with *** MEM FULL ERR. HIMEM
        // must NOT be raised: $1000-$1FFF is open bus on this machine (bank
        // X holds BASIC at $E000), so a program stored "up there" silently
        // vanishes byte by byte. The period fix goes the other way: poke
        // LOMEM ($4A/$4B) down to $0300, reclaiming free real RAM. Confirm
        // the cold-start values, then that a ~3 KB listing fits AND RUNS.
        let m = try Apple1()
        m.displayCyclesPerChar = 0
        m.load(try ROM.integerBASIC(), at: 0xE000)
        m.type("E000R\n")
        m.run(cycles: 6_000_000) // cold start
        #expect(Int(m.peek(0x4C)) | (Int(m.peek(0x4D)) << 8) == 0x1000,
                "cold start should cap HIMEM at $1000")
        #expect(Int(m.peek(0x4A)) | (Int(m.peek(0x4B)) << 8) == 0x0800,
                "cold start should set LOMEM to $0800")
        m.load([0x00, 0x03], at: 0x4A) // poke LOMEM := $0300
        m.load([0x00, 0x03], at: 0xCC) // PV := LOMEM
        var listing = ""
        for n in stride(from: 100, through: 750, by: 10) { // 66 lines, ~3 KB
            listing += "\(n) PRINT \"FIFTY YEARS OF APPLE COMPUTER COMPANY\"\n"
        }
        m.type(listing + "760 PRINT \"DONE\"\n770 END\nRUN\n")
        m.run(cycles: 200_000_000)
        #expect(!m.terminal.transcript.contains("MEM FULL"),
                "with LOMEM poked to $0300 a ~3 KB listing should fit")
        // A poke into open bus would pass the MEM FULL check while silently
        // losing the program — the bug this test used to hide. RUN proves it.
        #expect(m.terminal.transcript.contains("DONE"),
                "the stored program must actually RUN")
    }

    @Test func loadPastTopOfMemoryIsClampedNotFatal() throws {
        // A user tape can name any load address ("x@FFFE.bin", "FFFC: ..."),
        // so a deposit that runs off the end of the address space must drop
        // the overflow rather than trap.
        // $FFFE-$FFFF is now write-protected Woz Monitor ROM (see
        // loadNeverOverwritesTheWozMonitorROM), so the deposit must leave the
        // ROM's own bytes there rather than 0x11/0x22.
        let m = try Apple1()
        let rom = try ROM.wozmon()
        m.load([0x11, 0x22, 0x33, 0x44], at: 0xFFFE)
        #expect(m.peek(0xFFFE) == rom[0xFE])
        #expect(m.peek(0xFFFF) == rom[0xFF])
        #expect(m.peek(0x0000) == 0x00 && m.peek(0x0001) == 0x00,
                "overflow must not wrap into zero page")
    }

    @Test func loadNeverOverwritesTheWozMonitorROM() throws {
        // A "name@FF00.bin" tape or a "FF00: ..." line used to replace the
        // monitor for the rest of the session (reset/power-up never restore
        // it). ROM writes are now ignored; RAM below the ROM still loads.
        let m = try Apple1()
        let rom = try ROM.wozmon()
        m.load([UInt8](repeating: 0xEA, count: 0x200), at: 0xFE00)
        for i in 0..<256 {
            #expect(m.peek(UInt16(0xFF00 + i)) == rom[i])
        }
        #expect(m.peek(0xFEFF) == 0xEA, "bytes below the ROM still land")
        // A snapshot whose ROM window was altered can't corrupt it either.
        var snap = m.takeSnapshot()
        var bytes = [UInt8](snap.mem)
        bytes[0xFF00] = 0x00
        snap.mem = Data(bytes)
        m.restore(snap)
        #expect(m.peek(0xFF00) == rom[0])
        // ...and the monitor still boots.
        m.reset()
        #expect(runUntil(m, contains: "\\", maxCycles: 1_000_000))
    }

    @Test func busPeekMatchesBusReadWhilePIADDRSelected() throws {
        // Right after reset both PIA control registers are 0, so KBD/DSP
        // address the data-direction registers and the CPU reads $00 there.
        // The Scope's side-effect-free view must agree.
        let m = try Apple1()
        m.press(0x41)
        #expect(m.busPeek(0xD010) == m.busRead(0xD010))
        #expect(m.busPeek(0xD012) == m.busRead(0xD012))
        // Once wozmon has set CR bit 2, the data registers are visible.
        runUntil(m, contains: "\\", maxCycles: 1_000_000)
        #expect(m.busPeek(0xD010) & 0x80 != 0)
    }
}
