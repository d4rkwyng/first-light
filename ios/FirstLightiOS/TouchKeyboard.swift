import SwiftUI
import UIKit

/// Apple-1 keyboard for touch, styled after the real Datanetics board: cream
/// keycaps with dark legends, a slight bevel and drop shadow, rounded corners,
/// and a clear pressed state. Uppercase only, like the hardware; SHIFT latches
/// for one key and switches the number row to its symbols. RESET and CLR SCR
/// live in the control bar beside it.
struct TouchKeyboard: View {
    let controller: MachineController
    /// Tallest a key row may grow (the portrait layout allows a little more).
    var rowCap: CGFloat = 60
    @ViewState private var shifted = false

    // (base legend, shifted legend, base ascii, shifted ascii)
    private let numbers: [(String, String, UInt8, UInt8)] = [
        ("1", "!", 0x31, 0x21), ("2", "\"", 0x32, 0x22), ("3", "#", 0x33, 0x23),
        ("4", "$", 0x34, 0x24), ("5", "%", 0x35, 0x25), ("6", "&", 0x36, 0x26),
        ("7", "'", 0x37, 0x27), ("8", "(", 0x38, 0x28), ("9", ")", 0x39, 0x29),
        ("0", "0", 0x30, 0x30), (":", "*", 0x3A, 0x2A), ("-", "=", 0x2D, 0x3D),
    ]
    private let rows: [[(String, UInt8)]] = [
        "QWERTYUIOP".map { (String($0), $0.asciiValue!) },
        "ASDFGHJKL".map { (String($0), $0.asciiValue!) },
        "ZXCVBNM".map { (String($0), $0.asciiValue!) },
    ]

    /// Row widths are in key units; every row totals 13 so the rows line up
    /// like the real board's staggered rows.
    var body: some View {
        VStack(spacing: 6) {
            KeyRow(maxHeight: rowCap) {
                Spacer().keyWeight(0.5)
                ForEach(0..<numbers.count, id: \.self) { i in
                    let k = numbers[i]
                    key(shifted ? k.1 : k.0, name: Self.spoken(k.0)) { send(shifted ? k.3 : k.2) }
                }
                Spacer().keyWeight(0.5)
            }
            KeyRow(maxHeight: rowCap) {
                Spacer().keyWeight(1.5)
                ForEach(0..<rows[0].count, id: \.self) { i in
                    key(rows[0][i].0) { send(rows[0][i].1) }
                }
                Spacer().keyWeight(1.5)
            }
            KeyRow(maxHeight: rowCap) {
                Spacer().keyWeight(1)
                ForEach(0..<rows[1].count, id: \.self) { i in
                    key(rows[1][i].0) { send(rows[1][i].1) }
                }
                key("RET", name: "Return", weight: 3, small: true) { send(0x0D) }
            }
            KeyRow(maxHeight: rowCap) {
                key("SHIFT", name: "Shift", weight: 2.5, small: true, lit: shifted,
                    trait: .isToggle) { shifted.toggle() }
                ForEach(0..<rows[2].count, id: \.self) { i in
                    key(rows[2][i].0) { send(rows[2][i].1) }
                }
                key(".", name: "Period") { send(0x2E) }
                key("/", name: "Slash") { send(0x2F) }
                Spacer().keyWeight(1.5)
            }
            KeyRow(maxHeight: rowCap) {
                Spacer().keyWeight(1)
                key("ESC", name: "Escape", weight: 1.5, small: true) { send(0x1B) }
                key("_", name: "Underscore") { send(0x5F) }
                key("", name: "Space", weight: 6.5) { send(0x20) }
                key(",", name: "Comma") { send(0x2C) }
                key("@", name: "At sign") { send(0x40) }
                Spacer().keyWeight(1)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Apple-1 keyboard")
    }

    private func send(_ ascii: UInt8) {
        controller.typeKey(ascii)
        if shifted { shifted = false }
    }

    private static func spoken(_ legend: String) -> String {
        switch legend {
        case ":": return "Colon"
        case "-": return "Minus"
        default: return legend
        }
    }

    private func key(_ legend: String, name: String? = nil, weight: CGFloat = 1,
                     small: Bool = false, lit: Bool = false,
                     trait: AccessibilityTraits = [],
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(legend)
                .font(.system(size: small ? 12 : 20, weight: .semibold, design: .monospaced))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(Color(red: 0.17, green: 0.14, blue: 0.11))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(KeycapStyle(lit: lit))
        .keyWeight(weight)
        .accessibilityLabel(name ?? legend)
        .accessibilityIdentifier("key-" + (name ?? legend))
        .accessibilityAddTraits(trait)
        .accessibilityValue(trait.contains(.isToggle) ? (lit ? "on" : "off") : "")
    }
}

// MARK: - Look

/// A cream keycap: vertical gradient, light top edge, darker bottom edge and a
/// drop shadow. Pressed (or latched, for SHIFT) the cap sinks, darkens and
/// loses most of its shadow, and a light haptic fires on touch-down.
private struct KeycapStyle: ButtonStyle {
    let lit: Bool
    private static let haptic = UIImpactFeedbackGenerator(style: .light)

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed || lit
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return configuration.label
            .background(
                shape.fill(LinearGradient(
                    colors: down
                        ? [Color(red: 0.74, green: 0.71, blue: 0.62), Color(red: 0.82, green: 0.79, blue: 0.70)]
                        : [Color(red: 0.96, green: 0.94, blue: 0.88), Color(red: 0.84, green: 0.81, blue: 0.73)],
                    startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                shape.strokeBorder(LinearGradient(
                    colors: [Color.white.opacity(down ? 0.2 : 0.7), Color.black.opacity(0.35)],
                    startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
            .overlay(lit ? shape.strokeBorder(Color(red: 0.85, green: 0.45, blue: 0.1), lineWidth: 2) : nil)
            .shadow(color: .black.opacity(down ? 0.25 : 0.6), radius: down ? 0.5 : 1.5, y: down ? 0.5 : 2.5)
            .offset(y: down ? 2 : 0)
            .animation(.easeOut(duration: 0.06), value: down)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Self.haptic.impactOccurred() }
            }
            .contentShape(Rectangle())
    }
}

// MARK: - Proportional row layout

private struct KeyWeight: LayoutValueKey { static let defaultValue: CGFloat = 1 }
private extension View {
    func keyWeight(_ w: CGFloat) -> some View { layoutValue(key: KeyWeight.self, value: w) }
}

/// Lays children out left to right, each taking width in proportion to its
/// weight (a plain key is 1), with a fixed gap between them.
private struct KeyRow: Layout {
    var maxHeight: CGFloat = 60
    var gap: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 400, height: min(proposal.height ?? 44, maxHeight))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let total = subviews.reduce(0) { $0 + $1[KeyWeight.self] }
        let free = bounds.width - gap * CGFloat(max(0, subviews.count - 1))
        var x = bounds.minX
        for s in subviews {
            let w = free * s[KeyWeight.self] / total
            s.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                    proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + gap
        }
    }
}
