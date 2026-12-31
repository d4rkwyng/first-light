import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The Datanetics-style ASCII keyboard: cream sculpted caps, black
/// legends (dual on the number row), on a dark plate. SHIFT works —
/// uppercase-only, like the hardware. RESET and CLR are real.
///
/// Shared with iOS. `metrics` is the one knob: the default is the Mac's
/// design size, exactly; iOS passes a fit for the window (see `KeyboardMetrics`).
struct KeyboardView: View {
    let controller: MachineController
    var metrics: KeyboardMetrics = .mac
    private var m: KeyboardMetrics { metrics }
    @ViewState private var shifted = false
    @ViewState private var ctrl = false

    /// Type a key through the live modifiers, then release them (both SHIFT
    /// and CTRL latch for exactly one key, like clicking-and-holding would).
    private func send(_ ascii: UInt8) {
        if ctrl {
            ctrl = false
            shifted = false
            // Datanetics CTRL clears bits 5–6 (`& 0x1F`). The Apple-1 ROM only
            // acts on Ctrl-C — the line break, folded to Return (or Microsoft
            // BASIC's break) exactly as the physical keyboard does (handle()) — and ignores every other
            // control code, so those CTRL combos do nothing here either.
            guard ascii & 0x1F == 0x03 else { return }
            controller.typeKey(controller.controlC)
            return
        }
        controller.typeKey(ascii)
        shifted = false
    }

    // (base legend, shift legend, base ascii, shifted ascii)
    private let numberRow: [(String, String, UInt8, UInt8)] = [
        ("1", "!", 0x31, 0x21), ("2", "\"", 0x32, 0x22), ("3", "#", 0x33, 0x23),
        ("4", "$", 0x34, 0x24), ("5", "%", 0x35, 0x25), ("6", "&", 0x36, 0x26),
        ("7", "'", 0x37, 0x27), ("8", "(", 0x38, 0x28), ("9", ")", 0x39, 0x29),
        ("0", "0", 0x30, 0x30), (":", "*", 0x3A, 0x2A), ("-", "=", 0x2D, 0x3D),
    ]
    private let rowQ: [(String, UInt8)] = [
        ("Q", 0x51), ("W", 0x57), ("E", 0x45), ("R", 0x52), ("T", 0x54),
        ("Y", 0x59), ("U", 0x55), ("I", 0x49), ("O", 0x4F), ("P", 0x50)]
    private let rowA: [(String, UInt8)] = [
        ("A", 0x41), ("S", 0x53), ("D", 0x44), ("F", 0x46), ("G", 0x47),
        ("H", 0x48), ("J", 0x4A), ("K", 0x4B), ("L", 0x4C)]
    private let rowZ: [(String, UInt8)] = [
        ("Z", 0x5A), ("X", 0x58), ("C", 0x43), ("V", 0x56), ("B", 0x42),
        ("N", 0x4E), ("M", 0x4D)]

    var body: some View {
        VStack(spacing: m.gap.height) {
            HStack(spacing: m.gap.width) {
                ForEach(0..<numberRow.count, id: \.self) { i in
                    let key = numberRow[i]
                    dualCap(key.0, key.1, code: key.2, shiftCode: key.3,
                            name: Self.spoken(key.0)) {
                        send(shifted ? key.3 : key.2)
                    }
                }
                cap("RESET", width: 56, legend: .red, name: "Reset key", holdHint: "Hold to reset") { controller.reset() }
            }
            HStack(spacing: m.gap.width) {
                cap("ESC", width: 44, code: 0x1B, name: "Escape") { send(0x1B) }
                ForEach(0..<rowQ.count, id: \.self) { i in
                    cap(rowQ[i].0, code: rowQ[i].1, name: rowQ[i].0) { send(rowQ[i].1) }
                }
                dualCap("@", "`", code: 0x40, name: "At sign") { send(0x40) }
                cap("CLR", width: 44, legend: .red, name: "Clear screen key", holdHint: "Hold to clear the screen") { controller.clearScreen() }
            }
            HStack(spacing: m.gap.width) {
                cap("CTRL", width: 52, dim: !ctrl, pressed: ctrl, name: "Control", toggle: ctrl) { ctrl.toggle() }
                ForEach(0..<rowA.count, id: \.self) { i in
                    cap(rowA[i].0, code: rowA[i].1, name: rowA[i].0) { send(rowA[i].1) }
                }
                dualCap(";", "+", code: 0x3B, shiftCode: 0x2B, name: "Semicolon") {
                    send(shifted ? 0x2B : 0x3B)
                }
                cap("RETURN", width: 68, code: 0x0D, name: "Return") { send(0x0D) }
            }
            HStack(spacing: m.gap.width) {
                cap("SHIFT", width: 66, pressed: shifted, name: "Shift", id: "Shift-left",
                    toggle: shifted) { shifted.toggle() }
                ForEach(0..<rowZ.count, id: \.self) { i in
                    cap(rowZ[i].0, code: rowZ[i].1, name: rowZ[i].0) { send(rowZ[i].1) }
                }
                dualCap(",", "<", code: 0x2C, shiftCode: 0x3C, name: "Comma") {
                    send(shifted ? 0x3C : 0x2C)
                }
                dualCap(".", ">", code: 0x2E, shiftCode: 0x3E, name: "Period") {
                    send(shifted ? 0x3E : 0x2E)
                }
                dualCap("/", "?", code: 0x2F, shiftCode: 0x3F, name: "Slash") {
                    send(shifted ? 0x3F : 0x2F)
                }
                cap("SHIFT", width: 66, pressed: shifted, name: "Shift", id: "Shift-right",
                    toggle: shifted) { shifted.toggle() }
            }
            HStack(spacing: m.gap.width) {
                cap("", width: 320, code: 0x20, name: "Space") { send(0x20) } // space
                cap("←", width: 44, code: 0x5F, name: "Underscore, rubout", id: "Underscore") { send(0x5F) } // rubout
            }
        }
        .padding(.vertical, 14 * m.y)
        .padding(.horizontal, 16 * m.x)
        .background(KeyboardPCB(ribbonStub: m.ribbonStub))
        .opacity(controller.connected.contains(.keyboard) ? 1 : 0.8)
    }

    private enum LegendColor { case black, red }

    private func flashing(_ code: UInt8?) -> Bool {
        guard let code, let flash = controller.keyFlash else { return false }
        return flash.ascii == code && controller.pulseFrame - flash.frame < 9
    }

    /// Spoken name of a key's base legend (iOS accessibility only).
    private static func spoken(_ legend: String) -> String {
        switch legend {
        case ":": return "Colon"
        case "-": return "Minus"
        default: return legend
        }
    }

    private func cap(_ label: String, width: CGFloat = 32,
                     legend: LegendColor = .black, dim: Bool = false,
                     pressed: Bool = false, code: UInt8? = nil,
                     name: String, id: String? = nil, toggle: Bool? = nil,
                     holdHint: String? = nil,
                     action: @escaping () -> Void) -> some View {
        let lit = pressed || flashing(code)
        return Button(action: tapAction(holdHint, action)) {
            Text(label)
                .font(.system(size: 9.5 * m.text, weight: .medium, design: .monospaced))
                .foregroundStyle(legend == .red
                    ? Color(red: 0.72, green: 0.18, blue: 0.12)
                    : Color.black.opacity(dim ? 0.4 : 0.8))
                .frame(width: width * m.x, height: 28 * m.y)
                .background(capBody(pressed: lit))
                .offset(y: lit ? 1.2 * m.y : 0)
        }
        .buttonStyle(KeycapStyle(travel: 1.4 * m.y))
        .keyAccessibility(name, id: id, hint: holdHint, toggle: toggle)
        .holdToActivate(holdHint, action)
    }

    /// What a plain tap does. On iOS a cap with a `holdHint` (RESET, CLR)
    /// ignores a tap, so a stray touch can't wipe the machine; `holdToActivate`
    /// runs it after a half-second hold. Everywhere else a tap just acts.
    private func tapAction(_ holdHint: String?, _ action: @escaping () -> Void) -> () -> Void {
        #if os(iOS)
        return holdHint == nil ? action : {}
        #else
        return action
        #endif
    }

    private func dualCap(_ base: String, _ shift: String,
                         code: UInt8? = nil, shiftCode: UInt8? = nil,
                         name: String,
                         action: @escaping () -> Void) -> some View {
        let lit = flashing(code) || flashing(shiftCode)
        return Button(action: action) {
            VStack(spacing: 0) {
                Text(shift).font(.system(size: 7 * m.text, design: .monospaced))
                Text(base).font(.system(size: 9.5 * m.text, weight: .medium,
                                        design: .monospaced))
            }
            .foregroundStyle(Color.black.opacity(0.8))
            .frame(width: 32 * m.x, height: 28 * m.y)
            .background(capBody(pressed: lit))
            .offset(y: lit ? 1.2 * m.y : 0)
        }
        .buttonStyle(KeycapStyle(travel: 1.4 * m.y))
        .keyAccessibility(name, hint: shift != base ? "With Shift: \(shift)" : nil)
    }

    private func capBody(pressed: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4.5)
            .fill(LinearGradient(colors: pressed
                ? [Color(red: 0.78, green: 0.76, blue: 0.70),
                   Color(red: 0.84, green: 0.82, blue: 0.76)]
                : [Color(red: 0.93, green: 0.91, blue: 0.86),
                   Color(red: 0.82, green: 0.80, blue: 0.74)],
                startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 4.5)
                .strokeBorder(Color.black.opacity(0.25), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.45), radius: 1, y: 1.6)
    }
}

private struct KeycapStyle: ButtonStyle {
    var travel: CGFloat = 1.4
    #if os(iOS)
    private static let haptic = UIImpactFeedbackGenerator(style: .light)
    #endif

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .offset(y: configuration.isPressed ? travel : 0)
            .brightness(configuration.isPressed ? -0.05 : 0)
        #if os(iOS)
        // A light tap on touch-down, like a real key's click.
        return label.onChange(of: configuration.isPressed) { _, pressed in
            if pressed { Self.haptic.impactOccurred() }
        }
        #else
        return label
        #endif
    }
}

private extension View {
    /// iOS only: runs `action` once the cap has been held for half a second (the
    /// press visual shows while the finger is down, via the button style), and
    /// as the VoiceOver default activation, so VoiceOver users just double-tap.
    @ViewBuilder func holdToActivate(_ holdHint: String?, _ action: @escaping () -> Void) -> some View {
        #if os(iOS)
        if holdHint != nil {
            self.simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in action() })
                .accessibilityAction(.default) { action() }
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// VoiceOver name, UI-test identifier ("key-<name>") and, for SHIFT and
    /// CTRL, the on/off toggle state. iOS only: the Mac keyboard is untouched.
    @ViewBuilder func keyAccessibility(_ name: String, id: String? = nil,
                                       hint: String? = nil, toggle: Bool? = nil) -> some View {
        #if os(iOS)
        self.accessibilityLabel(name)
            .accessibilityIdentifier("key-" + (id ?? name))
            .accessibilityHint(hint ?? "")
            .accessibilityAddTraits(toggle != nil ? .isToggle : [])
            .accessibilityValue(toggle.map { $0 ? "on" : "off" } ?? "")
        #else
        self
        #endif
    }
}

/// How a `KeyboardView` is sized. The Mac draws the keyboard at its design
/// size (`.mac`, all ones). iOS gets a fit for the window from `fit(in:)`:
/// cap widths and gaps scale by `x`, heights and vertical gaps by `y`, legend
/// type by `text`. Keeping `x` and `y` separate lets a narrow phone keep the
/// Mac's look while making the keys taller than wide, so they stay easy to hit.
struct KeyboardMetrics: Equatable {
    var x: CGFloat = 1
    var y: CGFloat = 1
    var text: CGFloat = 1
    /// Draw the ribbon-header stub on the board's left edge (the Mac does).
    var ribbonStub = true
    static let mac = KeyboardMetrics()

    /// Gap between caps (5 pt at design size).
    var gap: CGSize { CGSize(width: 5 * x, height: 5 * y) }

    /// The keyboard at design size, caps and board padding included: the
    /// widest row is SHIFT..SHIFT (507 pt) plus 2 x 16 pt of board; five 28 pt
    /// rows plus four 5 pt gaps plus 2 x 14 pt of board.
    static let designSize = CGSize(width: 539, height: 188)

    /// Tallest a cap grows relative to its width scale (3x on a phone, where
    /// width is the scarce thing and height is free; 1.5x once the caps are
    /// bigger than the Mac's), and in absolute terms (64 pt caps).
    private static func maxAspect(forWidthScale x: CGFloat) -> CGFloat { x < 1 ? 3.0 : 1.5 }
    private static let maxCapHeight: CGFloat = 64

    /// Scale to the window's width (the limit on a phone: 12 to 13 caps a
    /// row), stretch the caps taller as far as height allows, and keep legends
    /// at least 1.2x so they stay readable when the caps shrink.
    static func fit(in size: CGSize) -> KeyboardMetrics {
        guard size.width > 0, size.height > 0 else { return .mac }
        let x = size.width / designSize.width
        let y = min(size.height / designSize.height, x * maxAspect(forWidthScale: x), maxCapHeight / 28)
        return KeyboardMetrics(x: x, y: max(y, 0.1), text: max(x, 1.2), ribbonStub: false)
    }
}


/// The bare keyboard PCB the caps mount to — no enclosure, like the
/// Datanetics assemblies shipped: phenolic board, traces, mounting
/// holes, and the solder side of the switch matrix peeking through.
private struct KeyboardPCB: View {
    /// The Mac draws the ribbon-header stub on the left edge; a phone fit omits it.
    var ribbonStub = true
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [
                    Color(red: 0.45, green: 0.33, blue: 0.16),
                    Color(red: 0.36, green: 0.26, blue: 0.12)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            // switch-matrix traces running between key rows
            Canvas { ctx, size in
                let trace = Color(red: 0.62, green: 0.50, blue: 0.28).opacity(0.55)
                for i in 0..<6 {
                    let y = size.height * (0.08 + 0.165 * CGFloat(i))
                    var p = Path()
                    p.move(to: CGPoint(x: 8, y: y))
                    p.addLine(to: CGPoint(x: size.width - 8, y: y))
                    ctx.stroke(p, with: .color(trace), lineWidth: 1)
                }
                for i in 0..<16 {
                    let x = size.width * (0.05 + 0.06 * CGFloat(i))
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 6))
                    p.addLine(to: CGPoint(x: x, y: size.height - 6))
                    ctx.stroke(p, with: .color(trace.opacity(0.4)), lineWidth: 0.7)
                }
                // solder pads scattered along rows
                for i in 0..<40 {
                    let x = size.width * (0.04 + 0.024 * CGFloat(i))
                    for j in 0..<5 {
                        let y = size.height * (0.16 + 0.165 * CGFloat(j))
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 1.2, y: y - 1.2,
                                                        width: 2.4, height: 2.4)),
                                 with: .color(Color(red: 0.78, green: 0.66,
                                                    blue: 0.38).opacity(0.5)))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(Color(red: 0.28, green: 0.20, blue: 0.09),
                              lineWidth: 1.5)
        }
        .overlay {
            // corner mounting holes with gold annular rings
            ForEach(0..<4, id: \.self) { i in
                ZStack {
                    Circle().fill(Color(red: 0.78, green: 0.66, blue: 0.38))
                        .frame(width: 9, height: 9)
                    Circle().fill(Color(red: 0.10, green: 0.085, blue: 0.06))
                        .frame(width: 5.5, height: 5.5)
                }
                .position(x: i % 2 == 0 ? 10 : nil ?? 10, y: 10)
                .opacity(0)
            }
            GeometryReader { geo in
                ForEach(0..<4, id: \.self) { i in
                    ZStack {
                        Circle().fill(Color(red: 0.78, green: 0.66, blue: 0.38))
                            .frame(width: 9, height: 9)
                        Circle().fill(Color(red: 0.10, green: 0.085, blue: 0.06))
                            .frame(width: 5, height: 5)
                    }
                    .position(x: i % 2 == 0 ? 11 : geo.size.width - 11,
                              y: i < 2 ? 11 : geo.size.height - 11)
                }
                // ribbon header stub on the left edge, where the rainbow
                // cable runs to the board
                if ribbonStub {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color(white: 0.12))
                        .frame(width: 7, height: 44)
                        .position(x: 5, y: geo.size.height * 0.5)
                }
            }
        }
    }
}
