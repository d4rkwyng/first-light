# Notices — bundled third-party and historical material

First Light's original code is MIT-licensed (see [LICENSE](LICENSE)). The app
also bundles historical software and preservation material that is **not**
covered by that license. This file records what it is, where it came from,
and on what basis it ships. First Light is an unofficial tribute and is not
affiliated with, endorsed by, or sponsored by Apple Inc.

## Apple-1 ROMs (© Apple)

`Sources/Apple1Core/Resources/ROMs/` (Woz Monitor) and
`Sources/Apple1Software/Resources/ROMs/` (Integer BASIC and ACI, in their own
target so the iPhone and iPad app can leave them out)

| File | What it is |
|---|---|
| `wozmon.bin` (256 B) | The Woz Monitor — the Apple-1's resident firmware (Steve Wozniak, 1976) |
| `wozaci.bin` (256 B) | The Apple Cassette Interface ROM at $C100 (Wozniak, 1976) |
| `apple1basic.bin` (4 KB) | Apple Integer BASIC — hand-assembled by Wozniak (1976) |

These remain Apple copyrights. They have circulated freely in the Apple-1
preservation community for decades and are bundled here — as in essentially
every open-source Apple-1 emulator — solely for education and preservation.
No ownership is claimed. If Apple Inc. objects to their inclusion, they will
be removed promptly on request.

The Integer BASIC image is the verified-good dump (the widely circulated copy
with two corrupted bytes — $F2 where $12 belongs — breaks input; ours is cross-checked
against the napple1 project's).

## Character generator

`charrom2513.bin` (2 KB) — the Signetics 2513 character ROM, from the
[P-LAB](https://www.p-l4b.com) dump, CC BY 4.0.

**Changes (CC BY 4.0 notice):** none to the dump. `charrom2513.bin` is the
file P-LAB publishes as
[`2513_Apple-1.bin`](https://p-l4b.github.io/2513/2513_Apple-1.bin),
byte for byte (SHA-256
`8b98c5ef224cffd56716e55b25e559ace99132dd4165cb36f7c80974feb37ffc`). First
Light only reads it and draws its 5×7 dot patterns as on-screen glyphs
(phosphor green, scaled up, with CRT effects); the glyph data itself is not
edited, cropped or re-encoded.

## Cassette software library

`Sources/FirstLight/Resources/Tapes/` — the 1976–77 Apple-1 cassette catalog
plus modern homebrew, collected from the Apple-1 preservation community:
the [Apple-1 Software Library](https://apple1software.com) preservation
project, [Mike Willegal](https://willegal.net), and
[Applefritter](https://applefritter.com).

- **Era software** (Hamurabi, Mini-Startrek, Lunar Lander, Mastermind,
  Dis-Assembler, Extended Monitor, Blackjack, Conway's Life): distributed on
  Apple's $5 cassettes or in period newsletters; preserved and shared by the
  community for education.
  Hamurabi and Mini-Startrek are the apple1software.com listings (Hamurabi's
  line 252 corrects a typo in that listing, `"FS;` → `";S;`, that Integer BASIC
  rejects). Life is the tape that came with the Apple-1, decoded from the
  [Apple 1 Notes](https://apple1notes.com) recording ($0280-$0900, run 400R).
- **Microchess** — © 1976 Peter Jennings, the first commercial game software
  for a personal computer. MIT license, by the terms on
  [benlo.com](http://www.benlo.com/microchess/index.html)
  (`ios/Licenses/microchess.txt`).
- **Modern homebrew** (written for real Apple-1s, this century):
  15 Puzzle (Jeff Jetton, 2020), 2048, APPLE 30TH (Dave Schmenk),
  Mandelbrot 65 (Fred Stark, 2024). Credit belongs to their authors. 15 Puzzle
  and Mandelbrot 65 are MIT-licensed (`ios/Licenses/`).
- **APPLE 50TH** is original to this project (MIT, like the rest of our code).

## Emulation core

`Sources/CFake6502/` — **fake6502** v1.1 © 2011 Mike Chambers, released into
the public domain ("but if you use it please do give credit" — credit given,
gladly). Modified only to disable the NES quirk flag; to make decimal-mode
(BCD) `ADC`/`SBC` actually store their BCD result — the stock code computed
it and then overwrote it with the binary sum — without the extra cycle the
stock code charged (that cycle is 65C02 behaviour, not NMOS); and to have
RESET set the I flag and clear D.

## Board fabrication data

The rendered PCB (`board-copper.png`, `board-silk.png`, `board-power.png`)
derives from the Apple-1 gerbers recreated by the Applefritter **A1replica**
project; the ACI card (`aci-copper.png`) from
[kalinchuk/apple_1](https://github.com/kalinchuk/apple_1). Component
placement follows the XS-Labs layout diagram and Computer History Museum
photographs.

## The iPhone and iPad app

It holds only part of the material above: the Woz Monitor, the 2513 character
ROM, fake6502, three tapes, 15 Puzzle, Mandelbrot 65 and Microchess, and
Microsoft BASIC, with their licenses (`ios/Licenses/`). It has no Integer BASIC, no ACI ROM, no other
tape and no photograph. Its board (`ios/BoardArt/`) is First Light's own
drawing, made by `Tools/drawboard.swift` without fabrication files as input; the
positions of the parts are the ones measured for the Mac app. A build phase
fails the build if anything else is in the app.

**Microsoft BASIC** (`ios/Tapes/microsoft-basic.bin`, 8 KB) is built from
Microsoft's own source, *Microsoft BASIC for 6502 Microprocessor, Version 1.1*,
published under the MIT license at
[microsoft/BASIC-M6502](https://github.com/microsoft/BASIC-M6502). Changes:
`Tools/msbasic/apple1.patch` adds the Apple-1 as a machine (its keyboard and
display, 32 KB of RAM, no start-up questions, its own banner).
`Tools/msbasic/build.sh` rebuilds the file from that source.

## Photographs

`Resources/Gallery/` — all CC BY-SA, Wikimedia Commons:

- Arnold Reinhold — Woz's Apple-1 at the Computer History Museum (CC BY-SA 4.0)
- Ed Uthman — the Smithsonian's Apple-1 (CC BY-SA 2.0)
- Jordiipa — Apple-1 in its wooden tray, CHM (CC BY-SA 3.0)
- Sergei Magel / Heinz Nixdorf MuseumsForum — complete 1976 setup (CC BY-SA 4.0)

## Trademarks

"Apple" and "Apple-1" are used nominatively to describe the historical
machine this project emulates. This project is not affiliated with Apple Inc.
