import Testing
import Foundation
@testable import FirstLight
import Apple1Core

/// End-to-end cassette loads through the REAL controller path — insert,
/// spin the deck, and check the program actually runs. These caught two
/// released-quality bugs: a HIMEM poke into open bus ($1000-$1FFF has no
/// RAM — writes vanished and BASIC hung after one line), and Blackjack's
/// dump carrying 518 bytes of tape-recovery slack before the program.
@MainActor
@Suite(.serialized)
struct TapeLoadTests {

    private func loadAndRun(_ name: String, frames: Int = 20_000) -> String {
        let c = MachineController()
        c.sound.enabled = false
        c.connectEverything()
        let tape = TapeLibrary.tapes.first { $0.name == name }!
        c.insert(tape)
        var spins = 0
        while c.nowLoading != nil && spins < 100_000 { c.advanceLoad(); spins += 1 }
        // performInsert has run; drain the autotyped RUN like tick() does.
        for _ in 0..<frames {
            c.pumpAutoTypeForTesting()
            c.machine.run(cycles: Apple1.cyclesPerFrame)
        }
        return c.machine.terminal.transcript
    }

    @Test func apple50thTypesAndRuns() {
        let t = loadAndRun("APPLE 50TH")
        #expect(!t.contains("MEM FULL"), "LOMEM poke should make the listing fit")
        #expect(t.contains("960 END"), "the whole listing should TurboType in")
        #expect(t.contains("APPLE"), "the demo should run and print")
    }

    @Test func blackjackDealsAHand() {
        let t = loadAndRun("Blackjack")
        #expect(!t.contains("MEM FULL"))
        #expect(t.contains("WELCOME TO 21"),
                "the 1976 tape's opening line (per the 1977 Kilobaud review)")
    }
}

/// Wozmon text dumps. Tabs between hex bytes must count as separators;
/// space-separated lines, the address field, empty lines, and encode
/// round-trips stay as they are.
@Suite struct TapeTextParseTests {
    @Test func tabSeparatedBytesOnOneLine() {
        let parsed = TapeText.parse("0300: A9\t2A 60")
        #expect(parsed.count == 1)
        #expect(parsed.first?.address == 0x0300)
        #expect(parsed.first?.bytes == [0xA9, 0x2A, 0x60])
    }

    @Test func tabAfterColonAndRepeatedSpaces() {
        let parsed = TapeText.parse("0300:\tA9  2A")
        #expect(parsed.count == 1)
        #expect(parsed.first?.address == 0x0300)
        #expect(parsed.first?.bytes == [0xA9, 0x2A])
    }

    @Test func spaceSeparatedLineAndAddressUnchanged() {
        let parsed = TapeText.parse("  0300: A9 2A 60")
        #expect(parsed.count == 1)
        #expect(parsed.first?.address == 0x0300)
        #expect(parsed.first?.bytes == [0xA9, 0x2A, 0x60])
    }

    @Test func lineWithNoValidBytesIsSkipped() {
        let parsed = TapeText.parse("0300: ZZ\nnot a dump\n0301: ")
        #expect(parsed.isEmpty)
    }

    @Test func encodeRoundTrip() {
        let bytes: [UInt8] = [0xA9, 0x00, 0x8D, 0x10, 0xD0, 0x60, 0xEA, 0xEA, 0x00, 0x01]
        let parsed = TapeText.parse(TapeText.encode(bytes: bytes, from: 0x0300))
        #expect(parsed.count == 2)
        #expect(parsed.first?.address == 0x0300)
        #expect(parsed.first?.bytes == Array(bytes.prefix(8)))
        #expect(parsed.dropFirst().first?.address == 0x0308)
        #expect(parsed.dropFirst().first?.bytes == Array(bytes.dropFirst(8)))
    }
}
