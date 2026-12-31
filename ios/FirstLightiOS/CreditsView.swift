import SwiftUI

/// About and credits sheet, for what this app actually ships (NOTICE.md, "The
/// iPhone and iPad app"). It names no place to get other tapes from.
struct CreditsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("First Light", "Made by [d4rkwyng](https://github.com/d4rkwyng) on GitHub.\n\nThe app's own code and the drawing of the board are original to First Light. The items below have their own owners and terms.")
                    section("Woz Monitor", "The Woz Monitor, the Apple-1's built-in startup program, was written by Steve Wozniak and is (c) 1976 Apple. It is included for education and preservation. No ownership is claimed.")
                    section("Glyphs", "Character glyphs: the Signetics 2513 character ROM, from the [P-LAB](https://www.p-l4b.com) dump, licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) (Creative Commons Attribution 4.0 International). Changes: none to the dump, which is used unmodified; First Light only draws its dot patterns as on-screen glyphs.")
                    section("Included tapes", "15 Puzzle by Jeff Jetton, Mandelbrot 65 by Fred Stark and Microchess by Peter Jennings, each under the MIT license. Microsoft BASIC is Microsoft's own 1978 source for the 6502, published under the MIT license and adapted to the Apple-1 for First Light. The licenses:")
                    ForEach([TapeLibrary.microsoftBASIC] + TapeLibrary.phoneTapes) { tape in
                        if let text = TapeLibrary.licenseText(tape) {
                            DisclosureGroup("\(tape.name) license") {
                                Text(text).font(.footnote).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 6)
                                    .accessibilityIdentifier("license-text-\(tape.name)")
                            }
                            .font(.subheadline)
                            .accessibilityIdentifier("license-\(tape.name)")
                        }
                    }
                    section("Your own tapes", "Apple's Integer BASIC isn't included. Tapes you load stay on your device. Load only files you have the right to use.")
                    section("6502 core", "fake6502 v1.1 by Mike Chambers (public domain).")
                    section("Trademarks", "First Light is an unofficial tribute and is not affiliated with, endorsed by, or sponsored by Apple Inc. or Microsoft. \"Apple\" and \"Apple-1\" are used nominatively to describe the historical machine this project emulates, and \"Microsoft\" to name the author of its BASIC.")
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
