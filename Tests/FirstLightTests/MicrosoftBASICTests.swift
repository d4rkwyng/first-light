import Testing
import Foundation
import Apple1Core
@testable import FirstLight

/// Microsoft BASIC, which only the iPhone and iPad app holds (ios/Tapes),
/// and how that app picks a BASIC for a typed listing.
@MainActor
@Suite(.serialized)
struct MicrosoftBASICTests {

    private static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let hello = "10 PRINT \"HELLO\"\n20 END\n"
    private static let forInteger = "10 IF RND(6)#2 THEN 10\n20 PRINT \"SIX\"\n30 END\n"

    private func phone() throws -> MachineController {
        let c = MachineController()
        c.sound.enabled = false
        c.bundledBASIC = nil
        c.microsoftBASIC = [UInt8](try Data(contentsOf: Self.repo.appendingPathComponent("ios/Tapes/microsoft-basic.bin")))
        c.connectEverything()
        return c
    }

    private func finish(_ c: MachineController, seconds: Int = 20) {
        var spins = 0
        while c.nowLoading != nil && spins < 100_000 { c.advanceLoad(); spins += 1 }
        run(c, seconds: seconds)
    }

    private func run(_ c: MachineController, seconds: Int) {
        for _ in 0..<(seconds * 60) {
            c.pumpAutoTypeForTesting()
            c.machine.run(cycles: Apple1.cyclesPerFrame)
        }
    }

    private func open(_ text: String, on c: MachineController, as name: String = "p.txt") throws {
        try open(Data(text.utf8), on: c, as: name)
    }

    private func open(_ data: Data, on c: MachineController, as name: String, slot: Bool = false) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fl-ms-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        c.insertCustom(url: url, basicSlot: slot)
    }

    private func screen(_ c: MachineController) -> String { c.machine.terminal.transcript }

    @Test func tapeStartsAndCalculates() throws {
        let c = try phone()
        #expect(!c.machine.ramCardInstalled)
        c.insert(TapeLibrary.microsoftBASIC)
        #expect(c.nowLoading == "Microsoft BASIC")
        finish(c)
        #expect(c.machine.ramCardInstalled)
        #expect(screen(c).contains("5E00R") && screen(c).contains("23295 BYTES FREE"))
        #expect(screen(c).contains("COPYRIGHT 1978 MICROSOFT") && screen(c).hasSuffix("OK\n"))
        for (typed, answer) in [("PRINT 1/4;SQR(2)", ".25  1.41421356"), ("PRINT LEFT$(\"APPLE\",3)", "APP"),
                                ("PRINT ATN(1)*4", "3.14159266"), ("PRINT 1/0", "?/0 ERROR"), ("FOO", "?SN ERROR")] {
            let before = screen(c).count
            c.autoType(typed + "\n")
            run(c, seconds: 10)
            #expect(screen(c).dropFirst(before).contains("\(typed)\n"), "\(typed)")
            #expect(screen(c).dropFirst(before).contains(answer), "\(screen(c).suffix(120))")
        }
        c.autoType("PRUNT_____PRINT 7\n") // the Apple-1's rubout
        run(c, seconds: 10)
        #expect(screen(c).hasSuffix(" 7 \n\nOK\n"), "\(screen(c).suffix(80))")
    }

    /// A program's own lines and the 40 columns: no blank line after a full one.
    @Test func fullLineIsNotFollowedByABlankOne() throws {
        let c = try phone()
        try open("10 PRINT CHR$(65);\n20 FOR I=1 TO 50\n30 PRINT \"X\";\n40 NEXT\n", on: c)
        finish(c)
        #expect(screen(c).contains("A" + String(repeating: "X", count: 39) + "\n" + String(repeating: "X", count: 11) + "\n"),
                "\(screen(c).suffix(160))")
    }

    @Test func escAndControlCStopAProgram() throws {
        for key in [UInt8(0x1B), 0x03] {
            let c = try phone()
            #expect(c.controlC == 0x0D)
            try open("10 A=INT(1.5)\n20 GOTO 10\n", on: c)
            finish(c, seconds: 5)
            #expect(c.controlC == 0x03)
            #expect(screen(c).hasSuffix("RUN\n"))
            c.typeKey(0x41) // any other key does not
            run(c, seconds: 2)
            #expect(screen(c).hasSuffix("RUN\n"))
            c.typeKey(key == 0x03 ? c.controlC : key)
            run(c, seconds: 3)
            #expect(screen(c).contains("BREAK IN  "), "\(screen(c).suffix(80))")
            #expect(screen(c).hasSuffix("OK\n"))
        }
    }

    /// GET takes one key without an echo, also one pressed while it was busy.
    @Test func getReadsAKey() throws {
        let c = try phone()
        try open("10 GET A$\n20 PRINT \"<\";A$;\">\"\n30 GOTO 10\n", on: c)
        finish(c, seconds: 5)
        for key in "AB" { c.typeKey(key.asciiValue!); run(c, seconds: 2) }
        #expect(screen(c).hasSuffix("RUN\n<A>\n<B>\n"), "\(screen(c).suffix(80))")
        c.typeKey(0x1B)
        run(c, seconds: 3)
        #expect(screen(c).hasSuffix("OK\n"))
    }

    /// RESET goes back to the monitor, and 0R to BASIC with the program there.
    @Test func resetAndWarmStartKeepTheProgram() throws {
        let c = try phone()
        try open(Self.hello, on: c)
        finish(c)
        c.reset()
        c.autoType("0R\n")
        run(c, seconds: 3)
        c.autoType("LIST\n")
        run(c, seconds: 5)
        #expect(screen(c).hasSuffix(" 10 PRINT \"HELLO\"\n 20 END\nOK\n"), "\(screen(c).suffix(120))")
        // power gone, program gone
        c.disconnect(.power)
        c.connect(.power)
        #expect(c.machine.peek(0x5E00) != 0x4C)
    }

    @Test func anotherTapeTakesTheMemoryCardOut() throws {
        let c = try phone()
        c.insert(TapeLibrary.microsoftBASIC)
        finish(c, seconds: 5)
        c.insert(TapeLibrary.phoneTapes[0])
        finish(c, seconds: 5)
        #expect(!c.machine.ramCardInstalled)
        try open(Data(try ROM.integerBASIC()), on: c, as: "b.bin")
        finish(c, seconds: 5)
        #expect(screen(c).hasSuffix(">") && !c.machine.ramCardInstalled)
    }

    // MARK: Which BASIC

    @Test(arguments: [
        ("10 N=RND(100)+1", BASICDialect.integer), ("10 IF A#B THEN 20", .integer), ("LOMEM=768\n10 A=1", .integer),
        ("10 PRINT A MOD 2", .integer), ("10 TAB 5: PRINT 1", .integer), ("10 INPUT \"N\",N", .integer),
        ("10 PRINT A$(1,2)", .integer), ("10 CALL -936", .integer),
        ("10 PRINT INT(RND(1)*6)", .microsoft), ("10 FOR I=1 TO 2\n20 NEXT", .microsoft), ("10 A=1.5", .microsoft),
        ("10 READ A\n20 DATA 1", .microsoft), ("10 ON A GOTO 10,20", .microsoft), ("10 INPUT \"N\";N", .microsoft),
        ("10 PRINT MID$(A$(I),2,1)", .microsoft), ("10 print tab(5);chr$(65)", .microsoft),
    ])
    func dialectIsRecognized(listing: String, dialect: BASICDialect) {
        #expect(BASICDialect(of: listing) == dialect, "\(listing)")
    }

    @Test func textAndRemarksDoNotDecide() {
        for listing in [Self.hello, "10 PRINT \"#1: 2.5 MOD\"", "10 REM USES DATA AND CALL\n20 GOTO 20", "10 PRINT \u{201C}1.5\u{201D}"] {
            #expect(BASICDialect(of: listing) == nil, "\(listing)")
        }
        #expect(BASICDialect(of: TapeLibrary.basicSource("hamurabi")!) == .integer)
        #expect(BASICDialect(of: TapeLibrary.basicSource("mini-startrek")!) == .integer)
    }

    @Test func plainListingRunsInMicrosoftBASICWithoutAQuestion() throws {
        let c = try phone()
        for text in [Self.hello, "10 PRINT \u{201C}HELLO\u{201D}\r\n20 END\r\nRUN\r\n"] {
            try open(text, on: c)
            #expect(c.basicQuestion == nil && c.customTapeError == nil)
            finish(c)
            #expect(screen(c).hasSuffix("RUN\nHELLO\n\nOK\n"), "\(screen(c).suffix(80))")
        }
        try open("Dear diary", on: c)
        #expect(c.customTapeError?.contains("No Apple-1 program") == true)
    }

    @Test func integerListingWithoutItsBASICAsks() throws {
        let c = try phone()
        try open(Self.forInteger, on: c, as: "dice.txt")
        let question = try #require(c.basicQuestion)
        #expect(!question.hasInteger && question.message.contains("dice.txt") && question.message.contains("haven't added"))
        #expect(c.nowLoading == nil && c.insertedTapeName == nil)
        c.answer(question, with: .microsoft)
        #expect(c.basicQuestion == nil && c.nowLoading == "dice")
        finish(c)
        #expect(screen(c).contains("?SN ERROR"), "\(screen(c).suffix(120))")
    }

    @Test func withBothAClearListingPicksAndAnUnclearOneAsks() throws {
        let c = try phone()
        try open(Data(try ROM.integerBASIC()), on: c, as: "basic.bin", slot: true)
        finish(c, seconds: 5)
        try open(Self.forInteger, on: c)
        #expect(c.basicQuestion == nil)
        finish(c, seconds: 60)
        #expect(screen(c).contains("RUN\nSIX"), "\(screen(c).suffix(120))")

        try open(Self.hello, on: c)
        let question = try #require(c.basicQuestion)
        #expect(question.hasInteger)
        c.answer(question, with: .integer)
        finish(c)
        #expect(!c.machine.ramCardInstalled && screen(c).contains("RUN\nHELLO"))
        c.playInsertedTape() // PLAY does not ask again
        #expect(c.basicQuestion == nil && c.nowLoading == "p")
        finish(c)

        try open("10 PRINT 1.5\n", on: c)
        #expect(c.basicQuestion == nil)
        finish(c)
        #expect(c.machine.ramCardInstalled && screen(c).hasSuffix("RUN\n 1.5 \n\nOK\n"), "\(screen(c).suffix(80))")
    }

    // MARK: The slot for the person's own Integer BASIC

    @Test func slotKeepsTheTapeForTheNextLaunch() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fl-slot-\(UUID().uuidString)/basic.bin")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let c = try phone()
        c.keepOwnBASIC(in: file)
        #expect(c.ownBASIC == nil)
        try open(Data([0xA9, 0xAA, 0x20, 0xEF, 0xFF]), on: c, as: "stars.bin", slot: true)
        #expect(c.customTapeError?.contains("stars.bin isn't Apple-1 Integer BASIC") == true)
        #expect(c.nowLoading == nil && c.ownBASIC == nil)
        c.customTapeError = nil
        try open(Self.hello, on: c)
        finish(c, seconds: 1)
        #expect(c.ownBASIC == nil)

        let rom = try ROM.integerBASIC()
        try open(Data(TapeText.encode(bytes: rom, from: 0xE000).utf8), on: c, as: "b.txt", slot: true)
        #expect(c.customTapeError == nil && c.ownBASIC == rom)

        let next = try phone()
        next.keepOwnBASIC(in: file)
        #expect(next.ownBASIC == rom)
        next.insert(TapeLibrary.integerBASIC)
        finish(next, seconds: 5)
        #expect(screen(next).contains("E000R") && screen(next).hasSuffix(">"))

        next.forgetOwnBASIC()
        #expect(next.ownBASIC == nil && !FileManager.default.fileExists(atPath: file.path))
    }

    /// The Mac keeps its own BASIC and never fills a slot.
    @Test func macIsUnchanged() throws {
        let c = MachineController()
        c.sound.enabled = false
        c.connectEverything()
        try open("10 PRINT \"HELLO\"\n20 END\n", on: c)
        #expect(c.basicQuestion == nil && c.customTapeError == nil)
        finish(c)
        #expect(screen(c).contains("RUN\nHELLO"))
        #expect(!c.machine.ramCardInstalled && c.controlC == 0x0D)
        try open(Data(try ROM.integerBASIC()), on: c, as: "b.bin")
        #expect(c.ownBASIC == nil)
    }
}
