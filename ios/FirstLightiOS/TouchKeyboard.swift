import SwiftUI

/// A minimal Apple-1 keyboard for touch: uppercase only, like the Datanetics
/// board. RESET and CLR SCR live in the control bar beside it.
struct TouchKeyboard: View {
    let controller: MachineController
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

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                ForEach(0..<numbers.count, id: \.self) { i in
                    let k = numbers[i]
                    key(shifted ? k.1 : k.0) { send(shifted ? k.3 : k.2) }
                }
            }
            HStack(spacing: 5) {
                ForEach(0..<rows[0].count, id: \.self) { i in
                    key(rows[0][i].0) { send(rows[0][i].1) }
                }
            }
            HStack(spacing: 5) {
                ForEach(0..<rows[1].count, id: \.self) { i in
                    key(rows[1][i].0) { send(rows[1][i].1) }
                }
                key("RET", wide: true) { send(0x0D) }
            }
            HStack(spacing: 5) {
                key("SHIFT", wide: true, lit: shifted) { shifted.toggle() }
                ForEach(0..<rows[2].count, id: \.self) { i in
                    key(rows[2][i].0) { send(rows[2][i].1) }
                }
                key(".") { send(0x2E) }
                key("/") { send(0x2F) }
            }
            HStack(spacing: 5) {
                key("ESC", wide: true) { send(0x1B) }
                key("_", wide: true) { send(0x5F) }
                key("SPACE", flex: 5) { send(0x20) }
                key(",", wide: true) { send(0x2C) }
                key("@", wide: true) { send(0x40) }
            }
        }
    }

    private func send(_ ascii: UInt8) {
        controller.typeKey(ascii)
        if shifted { shifted = false }
    }

    private func key(_ legend: String, wide: Bool = false, flex: CGFloat = 1,
                     lit: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(legend)
                .font(.system(size: legend.count > 1 ? 11 : 16, weight: .semibold, design: .monospaced))
                .minimumScaleFactor(0.6)
                .frame(maxWidth: wide ? 70 : .infinity, minHeight: 34)
                .foregroundStyle(lit ? .black : Color(white: 0.9))
                .background(lit ? Color(red: 0.4, green: 1, blue: 0.45) : Color(white: 0.2),
                            in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .layoutPriority(flex > 1 ? 1 : 0)
        .frame(maxWidth: flex > 1 ? .infinity : nil)
    }
}
