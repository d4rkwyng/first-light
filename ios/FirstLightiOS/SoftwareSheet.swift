import SwiftUI
import UniformTypeIdentifiers

/// The cassette library on iOS: the deck, the two BASICs (Microsoft's, which
/// comes with the app, and a slot for the person's own Integer BASIC tape), a
/// button that loads any other tape file of theirs, and the tapes that come with the app (only those whose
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
    /// The file being picked is for the Integer BASIC slot.
    @ViewState private var forSlot = false
    @ViewState private var removing = false

    var body: some View {
        NavigationStack {
            // Not a List: every row exists at once (no lazy cells), like the
            // Mac chooser's ScrollView + VStack, so VoiceOver and UI tests
            // can reach any tape without scrolling first.
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    BenchDeck(controller: controller, played: dismiss).frame(maxWidth: .infinity)
                    basics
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
            controller.insertCustom(url: url, basicSlot: forSlot)
            // a tape that can't load, or needs an answer first, leaves the library open
            if controller.customTapeError == nil, controller.basicQuestion == nil { dismiss() }
        }
        .tapeAlert(controller, when: true, answered: dismiss)
        .alert("Remove your BASIC tape?", isPresented: $removing) {
            Button("Remove", role: .destructive) { controller.forgetOwnBASIC() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("First Light forgets its copy. Your own file stays where it is.")
        }
    }

    private var basics: some View {
        section("BASIC") {
            row(TapeLibrary.microsoftBASIC, id: "basic-microsoft").padding(.vertical, 8)
            Divider()
            if controller.ownBASIC != nil {
                HStack {
                    row(ownBASIC, id: "basic-integer")
                    Button { removing = true } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Remove your BASIC tape")
                    .accessibilityIdentifier("basic-integer-remove")
                }
                .padding(.vertical, 8)
            } else {
                Button { pick(slot: true) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Add Your BASIC Tape", systemImage: "plus.circle")
                            .font(.system(.body, design: .monospaced).weight(.semibold))
                            .foregroundStyle(.tint)
                        Text("Apple's Integer BASIC isn't included. If you have a copy, add it once and it stays here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("basic-integer-add")
            }
        }
    }

    private var ownBASIC: Tape {
        Tape(name: "Integer BASIC", kind: .integerBASIC, blurb: "Your own tape of Apple's 1976 BASIC. Loads at $E000.")
    }

    private func pick(slot: Bool) {
        forSlot = slot
        picking = true
    }

    private var ownTapes: some View {
        section("YOUR OWN TAPES") {
            Button { pick(slot: false) } label: {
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
                Recordings (WAV, AIFF, MP3, M4A), .bin programs, and .txt files with monitor hex or BASIC. \
                Load only files you have the right to use.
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

    private func row(_ tape: Tape, id: String? = nil) -> some View {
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
        .accessibilityIdentifier(id ?? "tape-\(tape.name)")
    }
}

extension View {
    /// Why a person's own tape can't load (`MachineController.customTapeError`),
    /// or which BASIC it should run in (`basicQuestion`).
    func tapeAlert(_ controller: MachineController, when active: Bool,
                   answered: @escaping () -> Void = {}) -> some View {
        alert("Can't load that tape",
              isPresented: Binding(get: { active && controller.customTapeError != nil },
                                   set: { if !$0 { controller.customTapeError = nil } })) {
            Button("OK", role: .cancel) { controller.customTapeError = nil }
        } message: {
            Text(controller.customTapeError ?? "")
        }
        .alert("Which BASIC?",
               isPresented: Binding(get: { active && controller.basicQuestion != nil },
                                    set: { if !$0 { controller.basicQuestion = nil } }),
               presenting: controller.basicQuestion) { question in
            if question.hasInteger {
                Button("Integer BASIC") { controller.answer(question, with: .integer); answered() }
            }
            Button(question.hasInteger ? "Microsoft BASIC" : "Try Microsoft BASIC") {
                controller.answer(question, with: .microsoft); answered()
            }
            Button("Cancel", role: .cancel) {}
        } message: { question in
            Text(question.message)
        }
    }
}
