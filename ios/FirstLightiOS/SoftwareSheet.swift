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
/// Only reachable when `SoftwareGate.current` is on.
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
                    group { deck }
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
        .preferredColorScheme(.dark)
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

    /// The deck's transport, as on the Mac's TapeDeckBar.
    private var deck: some View {
        let loading = controller.nowLoading != nil
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(controller.insertedTapeName.map { "IN DECK: \($0.uppercased())" } ?? "NO CASSETTE")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(controller.insertedTapeName == nil ? .secondary : .primary)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityIdentifier("deck-tape")
                Spacer()
                if loading {
                    Text("\(Int(controller.loadProgress * 100))%")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.orange)
                }
                Text(String(format: "%03d", controller.tapeCounter % 1000))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 3))
                    .accessibilityLabel("Tape counter \(controller.tapeCounter % 1000)")
            }
            HStack(spacing: 6) {
                key("REW", enabled: !loading) { controller.rewindTape() }
                key("PLAY", enabled: controller.powered && controller.insertedTapeName != nil && !loading) {
                    dismiss()
                    controller.playInsertedTape()
                }
                key("F.F", enabled: !loading) { controller.fastForwardTape() }
                key("STOP", enabled: controller.tapeBusy) { controller.stopTape() }
                key("EJECT", enabled: controller.insertedTapeName != nil && !loading) {
                    controller.ejectTape()
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func key(_ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(Color.white.opacity(enabled ? 0.14 : 0.05),
                            in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel("\(label) tape deck key")
        .accessibilityIdentifier("deck-\(label)")
    }
}
