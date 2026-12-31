import CFake6502
import Foundation

/// A complete Apple-1: 6502 CPU, RAM, Woz Monitor ROM, PIA 6820, and the
/// terminal section. fake6502 keeps its CPU state in C globals, so exactly
/// one machine can exist at a time; the most recently created instance owns
/// the CPU.
public final class Apple1 {
    // MARK: Memory map
    // $0000-$0FFF  4 KB RAM (on-board, bank "W")
    // $1000-$7FFF  28 KB more RAM, only with the RAM card (`ramCardInstalled`)
    // $D010-$D013  PIA 6820: KBD, KBDCR, DSP, DSPCR
    // $E000-$EFFF  4 KB RAM (second bank "X" — Integer BASIC loads here)
    // $FF00-$FFFF  Woz Monitor ROM (256 bytes)

    static let kbd: UInt16 = 0xD010
    static let kbdcr: UInt16 = 0xD011
    static let dsp: UInt16 = 0xD012
    static let dspcr: UInt16 = 0xD013

    /// One video frame of CPU cycles. The Apple-1 clock is derived from
    /// the NTSC colorburst: 14.31818 MHz ÷ 14 = 1.0227 MHz; ÷ 60 Hz =
    /// 17,045 cycles. The display accepts at most one character per
    /// frame — the famous ~60 chars/sec crawl.
    public static let cyclesPerFrame = 17045

    nonisolated(unsafe) static var current: Apple1?

    var mem = [UInt8](repeating: 0, count: 0x10000)
    public private(set) var terminal = Terminal()

    /// Cycles the display takes to accept a character. 0 = instant
    /// (for tests and turbo demos); `Apple1.cyclesPerFrame` = authentic.
    public var displayCyclesPerChar = 0

    /// Whether the second 4 KB bank ($E000, "bank X") is populated. The
    /// base machine shipped with 4 KB; the second bank was the upgrade
    /// that made room for BASIC.
    public var ramXInstalled = true

    /// A memory card that fills $1000-$7FFF, for 32 KB from $0000 up. No
    /// Apple-1 came with one; Microsoft BASIC (iPhone and iPad) needs it.
    public var ramCardInstalled = false
    public static let ramCardRange: ClosedRange<UInt16> = 0x1000...0x7FFF

    /// Socket flags for the other pullable parts. Each absence fails the
    /// way the real hardware does: no PROMs → the reset vector floats and
    /// the CPU leaps into garbage; no bank W → zero page and stack are
    /// gone, the first subroutine call crashes; no PIA → blind and deaf;
    /// no terminal section → the display handshake never answers and the
    /// CPU hangs waiting for it.
    public var ramWInstalled = true
    public var romInstalled = true
    public var piaInstalled = true
    public var videoInstalled = true

    /// The Apple Cassette Interface: its 256-byte ROM at $C100, with
    /// the famous input trick at $C0xx — the tape signal drives address
    /// bit 0, so reads return ROM bytes selected by the input level.
    public var aciInstalled = false
    private var aciROM: [UInt8] = []

    public func installACI(rom: [UInt8]) {
        precondition(rom.count == 256, "ACI ROM must be 256 bytes")
        aciROM = rom
        aciInstalled = true
    }

    // Cycle-timed tape playback for authentic ACI loads
    private var tapeTransitions: [UInt64] = []
    private var tapeStart: UInt64?
    private var tapeIndex = 0

    /// Queue a tape; the signal clock anchors to the FIRST $C0xx poll,
    /// so the ROM always hears the leader from its beginning.
    public func armTape(bytes: [UInt8], leaderSeconds: Double = 6.0,
                        speed: Double = 1.0, byteGapUs: Double = 0) {
        tapeTransitions = TapeEncoding.transitions(bytes: bytes,
                                                   leaderSeconds: leaderSeconds,
                                                   speed: speed,
                                                   byteGapUs: byteGapUs)
        tapeStart = nil
        tapeIndex = 0
    }

    /// Stop and discard the tape (a cancelled load, a restored snapshot):
    /// the ACI hears silence again instead of a stale signal.
    public func disarmTape() {
        tapeTransitions = []
        tapeStart = nil
        tapeIndex = 0
    }

    /// Debug probe: current level + internals.
    public func tapeProbe() -> (level: Int, index: Int, anchored: Bool, total: Int) {
        (tapeLevel(), tapeIndex, tapeStart != nil, tapeTransitions.count)
    }

    public var tapePlaying: Bool {
        !tapeTransitions.isEmpty
            && (tapeStart == nil
                || tapeIndex < tapeTransitions.count)
    }

    private func tapeLevel() -> Int {
        guard !tapeTransitions.isEmpty else { return 0 }
        if tapeStart == nil { tapeStart = totalCycles }
        let elapsed = totalCycles - tapeStart!
        while tapeIndex < tapeTransitions.count,
              tapeTransitions[tapeIndex] <= elapsed {
            tapeIndex += 1
        }
        if tapeIndex >= tapeTransitions.count {
            tapeTransitions = [] // tape ran out
            return 0
        }
        return tapeIndex % 2 == 0 ? 1 : 0
    }

    public private(set) var totalCycles: UInt64 = 0

    /// Current program counter (for debugging and the future board view).
    public var pc: UInt16 { fake6502_pc() }

    /// True iff the CPU is executing the ACI loader RIGHT NOW: the emulator's
    /// own "a cassette load is in flight" signal (not a UI/playback flag).
    ///
    /// - `pc` in $C100-$C1FF: the ACI ROM window (busRead, $C100-$C1FF); the
    ///   loader polls the tape through $C0xx (busRead $C000-$C0FF ->
    ///   `tapeLevel()`), so the whole read happens with pc in this window.
    /// - `pc` in the Woz Monitor's ECHO ($FFEF-$FFF7: BIT DSP, BMI, STA DSP,
    ///   RTS in wozmon.bin) AND the return address on top of the stack lies in
    ///   the window. A disassembly of wozaci.bin shows the loader calls ECHO
    ///   only with JSR $FFEF at $C102, $C107 and $C118 (returns $C105, $C10A,
    ///   $C11B) while it echoes its command line. ECHO pushes nothing, so the
    ///   return address stays on top of the stack for its whole run.
    /// - The loader ends with JMP $FF1A at $C163, back to the monitor's
    ///   GETLINE: pc leaves the window for good, so it needs no special case.
    ///
    /// The stack read wraps inside page 1 ($0100 + ((SP+n) & $FF)), as the
    /// 6502's own stack does.
    ///
    /// Residual risk: a user program that deliberately calls into $C1xx (or
    /// into ECHO from there) is read as "the loader" while it is inside that
    /// call; a snapshot saved at that instant loses the "loaded program"
    /// exemption, so a restore may report a false crash after 121 silent frames.
    public var aciActive: Bool {
        guard aciInstalled else { return false }
        let here = Int(pc)
        if (0xC100...0xC1FF).contains(here) { return true }
        guard (0xFFEF...0xFFF7).contains(here) else { return false }
        let sp = Int(fake6502_sp())
        let lo = Int(mem[0x0100 + ((sp + 1) & 0xFF)])
        let hi = Int(mem[0x0100 + ((sp + 2) & 0xFF)])
        return (0xC100...0xC1FF).contains(((hi << 8) | lo) + 1)
    }

    /// Full register file (the Scope inspector reads these).
    public var registers: (a: UInt8, x: UInt8, y: UInt8, sp: UInt8, status: UInt8, pc: UInt16) {
        (fake6502_a(), fake6502_x(), fake6502_y(),
         fake6502_sp(), fake6502_status(), fake6502_pc())
    }

    // PIA state. Control-register bit 2 selects whether the port address
    // reaches the data register (1) or the data-direction register (0) —
    // wozmon's first `STY DSP` is a DDR setup write, not a character.
    private var keyQueue: [UInt8] = []
    private var lastKey: UInt8 = 0
    private var kbdCR: UInt8 = 0
    private var dspCR: UInt8 = 0
    private var dspChar: UInt8 = 0
    private var dspBusyUntil: UInt64 = 0
    private var dspPending = false

    /// Called whenever the terminal accepts a character (UI refresh hook).
    public var onDisplay: ((UInt8) -> Void)?

    /// Bus-access counts since the last `takeActivity()` — drives the
    /// board view's chip-activity glow. `pia` counts real I/O events
    /// (keys consumed, characters written), not idle polling.
    public struct Activity {
        public var ramW = 0   // $0000-$0FFF
        public var ramX = 0   // $E000-$EFFF
        public var rom = 0    // $FF00-$FFFF (wozmon PROMs)
        public var pia = 0
    }
    private var activity = Activity()

    public func takeActivity() -> Activity {
        defer { activity = Activity() }
        return activity
    }

    /// The Woz Monitor PROM contents, kept so nothing can leave the ROM
    /// window altered: `load` skips it, `restore` re-installs it.
    private let wozmonROM: [UInt8]
    static let romRange = 0xFF00...0xFFFF

    public init(wozmon: [UInt8]) {
        precondition(wozmon.count == 256, "Woz Monitor ROM must be 256 bytes")
        wozmonROM = wozmon
        mem.replaceSubrange(Apple1.romRange, with: wozmon)
        Apple1.current = self
        reset()
    }

    public convenience init() throws {
        self.init(wozmon: try ROM.wozmon())
    }

    // MARK: Control

    /// Mains power removed: the display loses its loop and pending I/O dies.
    public func powerDown() {
        terminal.clear()
        keyQueue.removeAll()
        dspPending = false
    }

    /// Mains power restored: DRAM wakes up full of noise (it held its
    /// contents only while refreshed), then the 6502 takes the reset
    /// vector. Anything you had in RAM — including BASIC — is gone.
    public func powerUp() {
        var state = UInt32(truncatingIfNeeded: totalCycles) | 1
        for range in [0x0000...(ramCardInstalled ? 0x7FFF : 0x0FFF), 0xE000...0xEFFF] {
            for address in range {
                state = state &* 1664525 &+ 1013904223 // LCG noise
                mem[address] = UInt8(truncatingIfNeeded: state >> 16)
            }
        }
        reset()
    }

    // MARK: Snapshots (T6)

    public struct Snapshot: Codable {
        public var mem: Data
        public var a, x, y, sp, status: UInt8
        public var pc: UInt16
        public var totalCycles: UInt64
        public var kbdCR, dspCR, dspChar: UInt8
        public var dspBusyUntil: UInt64
        public var dspPending: Bool
        public var keyQueue: [UInt8]
        public var lastKey: UInt8
        public var ramX, ramW, rom, pia, video: Bool
        public var ramCard: Bool? // nil in snapshots from before it
        public var screen: Data
        public var cursorX, cursorY: Int
        public var transcript: String
    }

    public func takeSnapshot() -> Snapshot {
        Snapshot(mem: Data(mem),
                 a: fake6502_a(), x: fake6502_x(), y: fake6502_y(),
                 sp: fake6502_sp(), status: fake6502_status(),
                 pc: fake6502_pc(), totalCycles: totalCycles,
                 kbdCR: kbdCR, dspCR: dspCR, dspChar: dspChar,
                 dspBusyUntil: dspBusyUntil, dspPending: dspPending,
                 keyQueue: keyQueue, lastKey: lastKey,
                 ramX: ramXInstalled, ramW: ramWInstalled,
                 rom: romInstalled, pia: piaInstalled,
                 video: videoInstalled,
                 ramCard: ramCardInstalled ? true : nil,
                 screen: Data(terminal.screen),
                 cursorX: terminal.cursorX, cursorY: terminal.cursorY,
                 transcript: terminal.transcript)
    }

    public func restore(_ snap: Snapshot) {
        guard snap.mem.count == 0x10000 else { return } // reject a corrupt image
        mem = [UInt8](snap.mem)
        // the PROMs are not RAM: whatever the file says, $FF00-$FFFF is wozmon
        mem.replaceSubrange(Apple1.romRange, with: wozmonROM)
        fake6502_restore(snap.a, snap.x, snap.y, snap.sp, snap.status, snap.pc)
        disarmTape() // the tape clock is anchored to the old totalCycles
        totalCycles = snap.totalCycles
        kbdCR = snap.kbdCR
        dspCR = snap.dspCR
        dspChar = snap.dspChar
        dspBusyUntil = snap.dspBusyUntil
        dspPending = snap.dspPending
        keyQueue = snap.keyQueue
        lastKey = snap.lastKey
        ramXInstalled = snap.ramX
        ramWInstalled = snap.ramW
        romInstalled = snap.rom
        piaInstalled = snap.pia
        videoInstalled = snap.video
        ramCardInstalled = snap.ramCard ?? false
        terminal.restore(screen: [UInt8](snap.screen),
                         cursorX: snap.cursorX, cursorY: snap.cursorY,
                         transcript: snap.transcript)
    }

    // MARK: Integer BASIC

    /// True when these bytes are an image of Apple-1 Integer BASIC: its jump
    /// table at $E000 and the two calls its cold start opens with. Recognized
    /// by shape, not against a bundled copy, because the iOS app has none.
    public static func isIntegerBASIC(_ bytes: [UInt8]) -> Bool {
        bytes.count >= 0x0F00 && bytes.count <= 0x1100
            && bytes[0] == 0x4C && bytes[1] == 0xB0 && bytes[2] == 0xE2
            && bytes[0x2B0] == 0x20 && bytes[0x2B3] == 0x20
    }

    /// The Integer BASIC now in bank X, if there is one.
    public var residentBASIC: [UInt8]? {
        let bank = Array(mem[0xE000...0xEFFF])
        return Self.isIntegerBASIC(bank) ? bank : nil
    }

    // MARK: Live BASIC program

    /// True when Integer BASIC is resident in bank X and its pointers show a
    /// program the user typed (or loaded). BASIC stores a program downward
    /// from HIMEM ($4C/$4D); PP ($CA/$CB) is the bottom of it, and NEW or a
    /// cold start sets PP = HIMEM, so PP below HIMEM means at least one line.
    /// The resident check keeps power-up noise from reading as a program.
    public var holdsBASICProgram: Bool {
        guard residentBASIC != nil else { return false }
        let himem = Int(mem[0x4C]) | (Int(mem[0x4D]) << 8)
        let pp = Int(mem[0xCA]) | (Int(mem[0xCB]) << 8)
        // 0x1000 is the real top of RAM: bank W is $0000-$0FFF only, and writes above it float away (memory map :10, bus write :428-441).
        return himem <= 0x1000 && pp >= 0x0200 && pp < himem
    }

    /// The keyboard's CLR SCR key: clears the terminal hardware.
    public func clearTerminal() {
        terminal.clear()
    }

    public func reset() {
        keyQueue.removeAll()
        kbdCR = 0
        dspCR = 0
        dspPending = false
        dspBusyUntil = 0
        reset6502()
    }

    /// Run the CPU for at least `cycles` clock ticks.
    public func run(cycles: Int) {
        let start = fake6502_clockticks()
        while Int(fake6502_clockticks() &- start) < cycles {
            let before = fake6502_clockticks()
            step6502()
            totalCycles &+= UInt64(fake6502_clockticks() &- before)
            serviceDisplay()
        }
    }

    private func serviceDisplay() {
        // No terminal section → the CB1 "frame done" pulse never comes;
        // the display stays busy forever and the CPU waits on it.
        guard videoInstalled else { return }
        if dspPending && totalCycles >= dspBusyUntil {
            dspPending = false
            terminal.put(dspChar)
            onDisplay?(dspChar)
        }
    }

    // MARK: Keyboard

    /// Queue one ASCII key press (the PIA sets bit 7 on read, as the
    /// keyboard hardware did).
    public func press(_ ascii: UInt8) {
        keyQueue.append(ascii)
    }

    /// Type a whole string: uppercased, "\n" becomes CR.
    public func type(_ text: String) {
        for ch in text.uppercased().unicodeScalars {
            if ch == "\n" {
                press(0x0D)
            } else if ch.isASCII {
                press(UInt8(ch.value))
            }
        }
    }

    /// Deposit a binary image into RAM (e.g. Integer BASIC at 0xE000).
    /// Bytes that would run past $FFFF are dropped: user-supplied tapes
    /// (a "name@FF00.bin", a "FFFC: ..." wozmon line) reach here unchecked,
    /// and an unclamped range traps and kills the app. Bytes aimed at the
    /// Woz Monitor PROMs ($FF00-$FFFF) are ignored, as the bus would: a
    /// tape can't overwrite the ROM for the rest of the session.
    public func load(_ bytes: [UInt8], at address: UInt16) {
        let start = Int(address)
        let end = min(start + bytes.count, Apple1.romRange.lowerBound)
        guard end > start else { return }
        mem.replaceSubrange(start ..< end, with: bytes.prefix(end - start))
    }

    public func peek(_ address: UInt16) -> UInt8 { mem[Int(address)] }

    /// A copy of a memory range (for tape recording).
    public func read(from: Int, to: Int) -> [UInt8] {
        let lo = max(0, min(from, 0xFFFF))
        let hi = max(lo, min(to, 0xFFFF))
        return Array(mem[lo...hi])
    }

    /// What the CPU would READ at `address` right now — floating 0xFF over empty
    /// sockets, the ACI ROM at $C0/$C1xx, the PIA registers. Side-effect-free,
    /// unlike `busRead` (no activity counted, no key consumed, no tape advanced):
    /// the Scope's panes must show exactly what the 6502 sees, not the raw array.
    public func busPeek(_ address: UInt16) -> UInt8 {
        switch address {
        case Apple1.kbd:
            guard piaInstalled else { return 0xFF }
            return kbdCR & 0x04 != 0 ? (lastKey | 0x80) : 0x00 // DDR selected
        case Apple1.kbdcr: return piaInstalled ? ((keyQueue.isEmpty ? 0x00 : 0x80) | (kbdCR & 0x3F)) : 0x00
        case Apple1.dsp:
            guard piaInstalled else { return 0x00 }
            return dspCR & 0x04 != 0 ? (dspPending ? 0x80 : 0x00) : 0x00 // DDR selected
        case Apple1.dspcr: return dspCR & 0x3F
        case 0x0000...0x0FFF: return ramWInstalled ? mem[Int(address)] : 0xFF
        case 0xE000...0xEFFF: return ramXInstalled ? mem[Int(address)] : 0x00
        case 0xC000...0xC1FF: return aciInstalled ? aciROM[Int(address) & 0xFF] : 0xFF
        case 0xFF00...0xFFFF: return romInstalled ? mem[Int(address)] : 0xFF
        default: return mem[Int(address)]
        }
    }

    /// Range version of `busPeek`, for the Scope's memory dump.
    public func busPeek(from: Int, to: Int) -> [UInt8] {
        let lo = max(0, min(from, 0xFFFF)), hi = max(lo, min(to, 0xFFFF))
        return (lo...hi).map { busPeek(UInt16($0)) }
    }

    // MARK: Bus (called from the fake6502 trampolines)

    func busRead(_ address: UInt16) -> UInt8 {
        switch address {
        case Apple1.kbd:
            guard piaInstalled else { return 0xFF } // floating bus
            guard kbdCR & 0x04 != 0 else { return 0x00 } // DDR selected
            if !keyQueue.isEmpty {
                lastKey = keyQueue.removeFirst()
                activity.pia += 60 // a key is a big event, not one cycle
            }
            return lastKey | 0x80
        case Apple1.kbdcr:
            guard piaInstalled else { return 0x00 } // no key ever ready
            return (keyQueue.isEmpty ? 0x00 : 0x80) | (kbdCR & 0x3F)
        case Apple1.dsp:
            guard piaInstalled else { return 0x00 } // writes vanish happily
            guard dspCR & 0x04 != 0 else { return 0x00 } // DDR selected
            return dspPending ? 0x80 : 0x00
        case Apple1.dspcr:
            return dspCR & 0x3F
        default:
            switch address {
            case 0x0000...0x0FFF:
                guard ramWInstalled else { return 0xFF } // empty sockets
                activity.ramW += 1
            case 0xE000...0xEFFF:
                guard ramXInstalled else { return 0x00 } // empty sockets
                activity.ramX += 1
            case 0xC000...0xC0FF:
                guard aciInstalled else { return 0xFF }
                // tape input drives A0: ROM byte selected by the signal
                return aciROM[(Int(address) & 0xFE | tapeLevel()) & 0xFF]
            case 0xC100...0xC1FF:
                guard aciInstalled else { return 0xFF }
                return aciROM[Int(address) & 0xFF]
            case 0xFF00...0xFFFF:
                guard romInstalled else { return 0xFF } // floating vector
                activity.rom += 1
            default: break
            }
            return mem[Int(address)]
        }
    }

    func busWrite(_ address: UInt16, _ value: UInt8) {
        // No PIA: its four registers aren't there, so the monitor's setup and
        // STA DSP go nowhere and nothing ever reaches the display.
        if !piaInstalled, (Apple1.kbd...Apple1.dspcr).contains(address) { return }
        switch address {
        case Apple1.dsp:
            guard dspCR & 0x04 != 0 else { break } // DDR setup write
            dspChar = value
            dspPending = true
            dspBusyUntil = totalCycles &+ UInt64(displayCyclesPerChar)
            activity.pia += 60
        case Apple1.kbdcr:
            kbdCR = value
        case Apple1.dspcr:
            dspCR = value
        case Apple1.kbd:
            break // port A is wired as input; DDR write changes nothing
        case 0x0000...0x0FFF:
            guard ramWInstalled else { break }
            activity.ramW += 1
            mem[Int(address)] = value
        case 0xE000...0xEFFF:
            guard ramXInstalled else { break }
            activity.ramX += 1
            mem[Int(address)] = value
        case Apple1.ramCardRange where ramCardInstalled:
            mem[Int(address)] = value
        default:
            break // unpopulated address space or ROM: writes float away
        }
    }
}

// fake6502's externally-provided memory bus.
// These must be `public`: an internal @_cdecl symbol is emitted with hidden
// visibility, and the release build (Swift Build backend, Swift 6.4) prelinks
// each target into a single object, which localizes hidden symbols — the
// final link then can't resolve CFake6502's references ("Undefined symbols:
// _read6502"). Debug builds happen to link either way.
@_cdecl("read6502")
public func fl_read6502(_ address: UInt16) -> UInt8 {
    Apple1.current?.busRead(address) ?? 0
}

@_cdecl("write6502")
public func fl_write6502(_ address: UInt16, _ value: UInt8) {
    Apple1.current?.busWrite(address, value)
}
