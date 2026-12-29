import SwiftUI

/// About and credits sheet. Credits mirror README.md ("Credits & legal") and
/// NOTICE.md for what this app actually ships: no museum photographs and no
/// expansion-card art are bundled on iOS, so neither is credited here.
struct CreditsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("First Light", "Made by [d4rkwyng](https://github.com/d4rkwyng) on GitHub. Source code: [d4rkwyng/first-light](https://github.com/d4rkwyng/first-light).\n\nFirst Light's own code is released under the MIT license. The MIT license covers only our original code; the ROM images, software, and board data above have their own owners and terms.")
                    section("Glyphs", "Character glyphs: the Signetics 2513 character ROM, from the [P-LAB](https://www.p-l4b.com) dump, licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) (Creative Commons Attribution 4.0 International). Changes: none to the dump, which is used unmodified; First Light only draws its dot patterns as on-screen glyphs.")
                    section("Board art", "The Apple-1 board you see is rendered from PCB fabrication files (gerbers) from the [Applefritter](https://applefritter.com) A1replica project. Component placement follows the XS-Labs layout diagram.")
                    section("Woz Monitor", "The Woz Monitor and Apple Integer BASIC are (c) Apple. They have circulated freely in the Apple-1 preservation community for decades and are included for education and preservation. No ownership is claimed.")
                    section("Tapes and programs", "Era software and cassette images collected from the Apple-1 community: the [Apple-1 Software Library](https://apple1software.com), [Mike Willegal](https://willegal.net), and [Applefritter](https://applefritter.com). Modern homebrew (15 Puzzle by Jeff Jetton, 2048, APPLE 30TH by Dave Schmenk, Mandelbrot 65) belongs to its authors. Microchess is (c) 1976 Peter Jennings. APPLE 50TH is original to this project.")
                    section("6502 core", "fake6502 v1.1 by Mike Chambers (public domain).")
                    section("Trademarks", "First Light is an unofficial tribute and is not affiliated with, endorsed by, or sponsored by Apple Inc. \"Apple\" and \"Apple-1\" are used nominatively to describe the historical machine this project emulates.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .accessibilityIdentifier("credits-sheet")
            .navigationTitle("About First Light")
            .navigationBarTitleDisplayMode(.inline)
            .keepsNavigationBar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("credits-done")
                }
            }
        }
    }

    private func section(_ title: String, _ body: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(body).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
