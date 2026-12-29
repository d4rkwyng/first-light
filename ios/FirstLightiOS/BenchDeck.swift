import SwiftUI

/// The cassette deck on the bench (the Mac's TapeDeckBar, laid flat for touch):
/// the door with the tape and its turning reels, the counter and lamp, and the
/// piano keys, which follow the Mac's enable rules. On the bench, tapping the
/// door opens the cassette library; the library sheet shows the same deck.
/// Shown only when `SoftwareGate.current` is on.
struct BenchDeck: View {
    let controller: MachineController
    /// Tapping the door; nil inside the library itself.
    var openLibrary: (() -> Void)?
    /// After PLAY (the library closes, so the loading monitor is in view).
    var played: () -> Void = {}

    static let height: CGFloat = 96

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                // sized after the keys' least width is set aside, so the row
                // never outgrows a 450 pt half of an open iPhone Duo
                door.frame(minWidth: 130, idealWidth: 130, maxWidth: 190).frame(height: 74)
                    .layoutPriority(1)
                counter.layoutPriority(2)
                keys.frame(minWidth: 214, idealWidth: 214, maxWidth: 300)
            }
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    door.frame(maxWidth: .infinity).frame(height: 74)
                    counter
                }
                keys
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 9)
            .fill(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.09)],
                                 startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .strokeBorder(LinearGradient(colors: [Color(white: 0.80), Color(white: 0.35)],
                                         startPoint: .top, endPoint: .bottom), lineWidth: 1.2))
    }

    private var loading: Bool { controller.nowLoading != nil }

    @ViewBuilder private var door: some View {
        if let openLibrary {
            Button(action: openLibrary) { doorFace }
                .buttonStyle(.plain)
                .accessibilityLabel(controller.insertedTapeName.map { "Cassette deck, \($0) in the deck. Choose a tape" }
                                    ?? "Cassette deck, empty. Choose a tape")
                .accessibilityIdentifier("bench-deck")
        } else {
            doorFace
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(controller.insertedTapeName.map { "IN DECK: \($0.uppercased())" } ?? "NO CASSETTE")
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("deck-tape")
        }
    }

    private var doorFace: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.6))
            if let name = controller.insertedTapeName {
                cassette(name).transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                VStack(spacing: 5) {
                    Image(systemName: "recordingtape").font(.system(size: 20))
                    Text(openLibrary == nil ? "NO CASSETTE" : "CHOOSE A TAPE")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(.white.opacity(0.55))
            }
            LinearGradient(colors: [.white.opacity(0.09), .clear], startPoint: .topLeading, endPoint: .center)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(white: 0.38), lineWidth: 1))
        .contentShape(Rectangle())
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: controller.insertedTapeName != nil)
    }

    private func cassette(_ name: String) -> some View {
        let progress = loading ? controller.loadProgress : 1
        let spin = loading ? Double(controller.pulseFrame) * 6 : 0
        return VStack(spacing: 5) {
            Text(name.uppercased())
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.black.opacity(0.75))
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity).frame(height: 18)
                .background(Color(red: 0.91, green: 0.88, blue: 0.80), in: RoundedRectangle(cornerRadius: 2))
            HStack(spacing: 22) {
                reel(pack: 13 - 6 * progress, spin: spin)
                reel(pack: 7 + 6 * progress, spin: spin)
            }
            .frame(width: 94, height: 30)
            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 3))
        }
        .padding(7)
        .background(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.13)], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 4))
        .padding(4)
    }

    private func reel(pack: CGFloat, spin: Double) -> some View {
        ZStack {
            Circle().fill(Color(red: 0.42, green: 0.28, blue: 0.15)).frame(width: pack * 2, height: pack * 2)
            Circle().fill(Color(white: 0.85)).frame(width: 9, height: 9)
            ForEach(0..<3, id: \.self) { i in
                Rectangle().fill(Color(white: 0.35)).frame(width: 1.4, height: 8)
                    .rotationEffect(.degrees(Double(i) * 60 + spin))
            }
        }
        .frame(width: 26, height: 26)
    }

    private var counter: some View {
        VStack(spacing: 7) {
            Text(String(format: "%03d", controller.tapeCounter % 1000))
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(Color.black)
                .overlay(Rectangle().strokeBorder(Color(white: 0.4), lineWidth: 1))
                .accessibilityLabel("Tape counter \(controller.tapeCounter % 1000)")
            Circle()
                .fill(loading ? Color.orange : Color(white: 0.25))
                .frame(width: 7, height: 7)
                .shadow(color: .orange.opacity(loading ? 0.8 : 0), radius: 3)
                .accessibilityHidden(true)
            Text(loading ? "\(Int(controller.loadProgress * 100))%" : " ")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.orange)
        }
        .fixedSize()
    }

    private var keys: some View {
        HStack(spacing: 3) {
            key("REW", enabled: !loading) { controller.rewindTape() }
            key("PLAY", down: loading,
                enabled: controller.powered && controller.insertedTapeName != nil && !loading) {
                played()
                controller.playInsertedTape()
            }
            key("F.F", enabled: !loading) { controller.fastForwardTape() }
            key("STOP", enabled: controller.tapeBusy) { controller.stopTape() }
            key("EJECT", enabled: controller.insertedTapeName != nil && !loading) { controller.ejectTape() }
        }
    }

    private func key(_ label: String, down: Bool = false, enabled: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label) }
            .buttonStyle(PianoKeyStyle(down: down, enabled: enabled))
            .disabled(!enabled)
            .accessibilityLabel("\(label) tape deck key")
            // both decks are in the tree when the library is open over the bench
            .accessibilityIdentifier((openLibrary == nil ? "deck-" : "bench-deck-") + label)
    }
}

/// A mechanical piano key; PLAY stays down while a tape runs.
private struct PianoKeyStyle: ButtonStyle {
    let down: Bool
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = down || configuration.isPressed
        VStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1).fill(Color(white: pressed ? 0.30 : 0.5)).frame(height: 2)
            configuration.label
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(.white.opacity(enabled || down ? 0.85 : 0.35))
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity).frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 3)
            .fill(LinearGradient(colors: pressed ? [Color(white: 0.12), Color(white: 0.18)]
                                                 : [Color(white: 0.32), Color(white: 0.16)],
                                 startPoint: .top, endPoint: .bottom)))
        .shadow(color: .black.opacity(pressed ? 0 : 0.5), radius: 1, y: 1.5)
        .offset(y: pressed ? 1.5 : 0)
        .contentShape(Rectangle())
    }
}
