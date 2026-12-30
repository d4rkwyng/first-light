import SwiftUI

extension SoftwareGate {
    /// The gate for this run, read once at launch (see SoftwareGate.swift).
    /// Release builds pass no arguments, so only the build setting counts.
    static let current: Bool = {
        #if DEBUG
        return isEnabled(infoValue: Bundle.main.object(forInfoDictionaryKey: infoKey),
                         arguments: CommandLine.arguments, debugBuild: true)
        #else
        return isEnabled(infoValue: Bundle.main.object(forInfoDictionaryKey: infoKey),
                         arguments: [], debugBuild: false)
        #endif
    }()
}

/// The cassette library on iOS: the Mac's tape chooser (Cassettes menu,
/// double-click on the deck) as a sheet. The same tapes in the same order,
/// the 1976-77 library first and the homebrew tapes after, and a tap loads
/// one through the same `MachineController.insert(_:)` the Mac uses: the
/// sheet closes, the deck spins (the loading toast on the monitor), and the
/// program runs. The strip on top is the Mac deck's transport: the tape in
/// the deck, its counter, and REW / PLAY / F.F / STOP / EJECT with the
/// Mac's enable rules. Recording and custom cassettes are not on iOS yet.
///
/// On a folded iPhone Duo the root view shows it on one half instead of as a
/// sheet. Only reachable when `SoftwareGate.current` is on.
struct SoftwareSheet: View {
    let controller: MachineController
    let dismiss: () -> Void

    var body: some View {
        NavigationStack {
            // Not a List: all 15 rows exist at once (no lazy cells), like the
            // Mac chooser's ScrollView + VStack, so VoiceOver and UI tests
            // can reach any tape without scrolling first.
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    BenchDeck(controller: controller, played: dismiss).frame(maxWidth: .infinity)
                    section("CASSETTE LIBRARY", TapeLibrary.library)
                    section("HOMEBREW", TapeLibrary.homebrewTapes)
                }
                .padding(16)
            }
            .background(Color(white: 0.07))
            .navigationTitle("Cassettes")
            .navigationBarTitleDisplayMode(.inline)
            .keepsNavigationBar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: dismiss).accessibilityIdentifier("tapes-done")
                }
            }
        }
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 12))
    }

    private func section(_ title: String, _ tapes: [Tape]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            group {
                ForEach(Array(tapes.enumerated()), id: \.element.id) { i, tape in
                    if i > 0 { Divider() }
                    row(tape).padding(.vertical, 8)
                }
            }
        }
    }

    private func row(_ tape: Tape) -> some View {
        Button {
            dismiss()
            controller.insert(tape)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(tape.name)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.primary)
                Text(tape.blurb)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Load \(tape.name)")
        .accessibilityHint(tape.blurb)
        .accessibilityIdentifier("tape-\(tape.name)")
    }
}
