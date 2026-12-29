import SwiftUI

/// The bench's control bar as a piece of 1976 hardware: a steel strip in the
/// Sanyo's finish, with toggle switches for what is on or off, round
/// pushbuttons for RESET and CLEAR, and small black keys for the app itself.
/// One row where it fits; two rows or two columns in a narrow place.
struct ControlPanel: View {
    let items: [Item]

    static let rowHeight: CGFloat = 56
    private static let cell: CGFloat = 38      // the narrowest a control gets
    private static let cellMax: CGFloat = 62

    struct Item: Identifiable {
        enum Look: Equatable {
            /// A bat-handle switch with its lamp.
            case toggle(on: Bool)
            case push(red: Bool)
            case key(symbol: String)
        }
        let id: String
        let title: String
        let look: Look
        let label: String
        let action: () -> Void
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            grid(columns: items.count)
            grid(columns: (items.count + 1) / 2)
            grid(columns: 2)
        }
        .padding(.horizontal, 6)
        .background(PanelSteel())
    }

    private func grid(columns: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                HStack(spacing: 0) {
                    ForEach(items[start..<min(start + columns, items.count)]) { item in
                        Button(action: item.action) { Color.clear }
                            .buttonStyle(PanelControlStyle(title: item.title, look: item.look))
                            .frame(minWidth: Self.cell, idealWidth: Self.cell, maxWidth: Self.cellMax)
                            .frame(height: Self.rowHeight)
                            .accessibilityLabel(item.label)
                            .accessibilityIdentifier(item.id)
                    }
                }
            }
        }
    }
}

/// The steel the controls are mounted on (MonitorView's cabinet colors).
private struct PanelSteel: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(LinearGradient(colors: [Color(red: 0.25, green: 0.25, blue: 0.26),
                                          Color(red: 0.12, green: 0.12, blue: 0.13)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .black.opacity(0.4)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 4, y: 3)
    }
}

private struct PanelControlStyle: ButtonStyle {
    let title: String
    let look: ControlPanel.Item.Look
    private static let haptic = UIImpactFeedbackGenerator(style: .light)

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        VStack(spacing: 4) {
            Group {
                switch look {
                case .toggle(let on): BatSwitch(on: on)
                case .push(let red): PushCap(red: red, pressed: pressed)
                case .key(let symbol): BlackKey(symbol: symbol, pressed: pressed)
                }
            }
            .frame(height: 32)
            Text(title)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.72))
                .fixedSize()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())   // the whole cell takes the finger
        .onChange(of: pressed) { _, now in if now { Self.haptic.impactOccurred() } }
    }
}

/// A chrome bat-handle toggle, up for on, with a red lamp beside it.
private struct BatSwitch: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle()   // the threaded collar and its nut
                .fill(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.30)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 19, height: 19)
            Circle().fill(Color(white: 0.07)).frame(width: 11, height: 11)
            UnevenRoundedRectangle(topLeadingRadius: on ? 4.5 : 2.5, bottomLeadingRadius: on ? 2.5 : 4.5,
                                   bottomTrailingRadius: on ? 2.5 : 4.5, topTrailingRadius: on ? 4.5 : 2.5)
                .fill(LinearGradient(colors: [Color(white: 0.60), Color(white: 0.97), Color(white: 0.50)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 9, height: 17)
                .shadow(color: .black.opacity(0.6), radius: 1.5, y: 2)
                .offset(y: on ? -7 : 7)
        }
        .overlay {
            Circle()
                .fill(on ? Color(red: 1, green: 0.22, blue: 0.16) : Color(white: 0.10))
                .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 0.5))
                .frame(width: 6, height: 6)
                .shadow(color: .red.opacity(on ? 0.9 : 0), radius: 4)
                .offset(x: 15, y: -9)
        }
        .animation(.snappy(duration: 0.12), value: on)
    }
}

/// A round pushbutton in a chrome ring.
private struct PushCap: View {
    let red: Bool
    let pressed: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.24)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 28, height: 28)
            Circle().fill(Color(white: 0.06)).frame(width: 24, height: 24)
            Circle()
                .fill(RadialGradient(colors: red
                    ? [Color(red: 0.93, green: 0.34, blue: 0.26), Color(red: 0.60, green: 0.10, blue: 0.07)]
                    : [Color(red: 0.96, green: 0.94, blue: 0.89), Color(red: 0.70, green: 0.68, blue: 0.62)],
                    center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: 16))
                .frame(width: 21, height: 21)
                .shadow(color: .black.opacity(pressed ? 0 : 0.6), radius: 1, y: 1.5)
                .scaleEffect(pressed ? 0.92 : 1)
                .brightness(pressed ? -0.08 : 0)
        }
    }
}

/// A small black keycap with a white legend.
private struct BlackKey: View {
    let symbol: String
    let pressed: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color(red: 0.93, green: 0.91, blue: 0.86))
            .frame(width: 32, height: 26)
            .background {
                RoundedRectangle(cornerRadius: 4.5)
                    .fill(LinearGradient(colors: [Color(white: pressed ? 0.09 : 0.17), Color(white: 0.06)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 4.5)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
                    .shadow(color: .black.opacity(pressed ? 0 : 0.6), radius: 1, y: 1.6)
            }
            .offset(y: pressed ? 1.2 : 0)
    }
}
