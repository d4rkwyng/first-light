import SwiftUI
import UniformTypeIdentifiers

/// The cassette library on iOS: the deck, a button that loads a tape file of
/// the person's own, and the tapes that come with the app (only those whose
/// authors license them, see `TapeLibrary.phoneTapes`). A tap loads a tape
/// through the same `MachineController` calls the Mac uses: the sheet closes,
/// the deck spins (the loading toast on the monitor), and the program runs.
/// The strip on top is the Mac deck's transport: the tape in the deck, its
/// counter, and REW / PLAY / F.F / STOP / EJECT with the Mac's enable rules.
/// Recording is not on iOS.
///
/// On a folded iPhone Duo the root view shows it on one half instead of as a
/// sheet.
struct SoftwareSheet: View {
    let controller: MachineController
    let dismiss: () -> Void
    @ViewState private var picking = false

    var body: some View {
        NavigationStack {
            // Not a List: every row exists at once (no lazy cells), like the
            // Mac chooser's ScrollView + VStack, so VoiceOver and UI tests
            // can reach any tape without scrolling first.
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    BenchDeck(controller: controller, played: dismiss).frame(maxWidth: .infinity)
                    ownTapes
                    section("INCLUDED TAPES") {
                        ForEach(Array(TapeLibrary.phoneTapes.enumerated()), id: \.element.id) { i, tape in
                            if i > 0 { Divider() }
                            row(tape).padding(.vertical, 8)
                        }
                    }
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
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .data, .audio]) { result in
            guard case .success(let url) = result else { return }
            controller.insertCustom(url: url)
            // a tape that can't load leaves the library open, with the reason
            if controller.customTapeError == nil { dismiss() }
        }
        .tapeAlert(controller, when: true)
    }

    private var ownTapes: some View {
        section("YOUR OWN TAPES") {
            Button { picking = true } label: {
                Label("Load a Tape from Files", systemImage: "folder")
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityIdentifier("load-own-tape")
            Divider()
            Text("""
                Tape recordings (WAV, AIFF, MP3, M4A), program files (.bin) and text files (.txt) \
                with monitor hex or a BASIC listing. You can also open one from Files or the share sheet.

                BASIC isn't included. If you have an Integer BASIC tape, load it first, then your \
                BASIC programs. Load only files you have the right to use.
                """)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 8)
                .accessibilityIdentifier("own-tape-note")
        }
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 12))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            group(content)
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

extension View {
    /// Why a person's own tape can't load (`MachineController.customTapeError`).
    func tapeAlert(_ controller: MachineController, when active: Bool) -> some View {
        alert("Can't load that tape",
              isPresented: Binding(get: { active && controller.customTapeError != nil },
                                   set: { if !$0 { controller.customTapeError = nil } })) {
            Button("OK", role: .cancel) { controller.customTapeError = nil }
        } message: {
            Text(controller.customTapeError ?? "")
        }
    }
}
