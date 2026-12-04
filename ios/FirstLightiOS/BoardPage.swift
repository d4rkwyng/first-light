import SwiftUI

/// A simplified, original drawing of the Apple-1 board for the iOS "board"
/// page: a green board, a row of gold edge fingers, and the main parts
/// (CPU, PIA, ROM, RAM, the video section, the power corner) as labeled
/// rectangles in roughly the real arrangement. Drawn from scratch in SwiftUI;
/// it does not reuse the Mac bench's gerber renders or any photographs.
struct BoardPage: View {
    private struct Part {
        let label: String
        let sub: String
        let rect: CGRect          // in a 1000 x 560 design space
        let tone: Tone
    }
    private enum Tone { case cpu, memory, video, logic, power, io }

    private static let parts: [Part] = [
        Part(label: "6502", sub: "CPU", rect: CGRect(x: 300, y: 250, width: 130, height: 60), tone: .cpu),
        Part(label: "6820", sub: "PIA", rect: CGRect(x: 150, y: 250, width: 120, height: 60), tone: .io),
        Part(label: "ROM", sub: "Woz Monitor", rect: CGRect(x: 40, y: 400, width: 160, height: 70), tone: .memory),
        Part(label: "RAM", sub: "4K", rect: CGRect(x: 460, y: 400, width: 230, height: 70), tone: .memory),
        Part(label: "RAM", sub: "4K", rect: CGRect(x: 710, y: 400, width: 230, height: 70), tone: .memory),
        Part(label: "RAM", sub: "4K", rect: CGRect(x: 460, y: 300, width: 230, height: 70), tone: .memory),
        Part(label: "RAM", sub: "4K", rect: CGRect(x: 710, y: 300, width: 230, height: 70), tone: .memory),
        Part(label: "VIDEO MEMORY", sub: "6 shift registers", rect: CGRect(x: 40, y: 40, width: 250, height: 60), tone: .video),
        Part(label: "CHAR GEN", sub: "glyph ROM", rect: CGRect(x: 320, y: 40, width: 150, height: 60), tone: .video),
        Part(label: "TIMING", sub: "counters", rect: CGRect(x: 500, y: 40, width: 220, height: 60), tone: .logic),
        Part(label: "GLUE LOGIC", sub: "gates + decoder", rect: CGRect(x: 40, y: 150, width: 430, height: 60), tone: .logic),
        Part(label: "CRYSTAL", sub: "14.318 MHz", rect: CGRect(x: 750, y: 40, width: 110, height: 60), tone: .logic),
        Part(label: "POWER", sub: "regulators", rect: CGRect(x: 760, y: 150, width: 180, height: 110), tone: .power),
        Part(label: "KEYBOARD", sub: "socket", rect: CGRect(x: 500, y: 150, width: 220, height: 60), tone: .io),
    ]

    private static func fill(_ t: Tone) -> Color {
        switch t {
        case .cpu: return Color(red: 0.16, green: 0.16, blue: 0.18)
        case .memory: return Color(red: 0.2, green: 0.2, blue: 0.22)
        case .video: return Color(red: 0.14, green: 0.2, blue: 0.2)
        case .logic: return Color(red: 0.22, green: 0.22, blue: 0.2)
        case .power: return Color(red: 0.32, green: 0.18, blue: 0.14)
        case .io: return Color(red: 0.2, green: 0.17, blue: 0.24)
        }
    }

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 1000, size.height / 560)
            let origin = CGPoint(x: (size.width - 1000 * s) / 2, y: 0)  // top-aligned, so the board sits right under the screen
            func r(_ rect: CGRect) -> CGRect {
                CGRect(x: origin.x + rect.minX * s, y: origin.y + rect.minY * s,
                       width: rect.width * s, height: rect.height * s)
            }
            // board
            let board = Path(roundedRect: r(CGRect(x: 0, y: 0, width: 1000, height: 560)), cornerRadius: 14 * s)
            ctx.fill(board, with: .linearGradient(
                Gradient(colors: [Color(red: 0.16, green: 0.38, blue: 0.24), Color(red: 0.1, green: 0.28, blue: 0.17)]),
                startPoint: origin, endPoint: CGPoint(x: origin.x, y: origin.y + 560 * s)))
            ctx.stroke(board, with: .color(.black.opacity(0.5)), lineWidth: 1.5)
            // traces
            for i in 0..<10 {
                var p = Path()
                let y = 20 + CGFloat(i) * 54
                p.move(to: r(CGRect(x: 10, y: y, width: 0, height: 0)).origin)
                p.addLine(to: r(CGRect(x: 990, y: y, width: 0, height: 0)).origin)
                ctx.stroke(p, with: .color(Color(red: 0.5, green: 0.75, blue: 0.55).opacity(0.12)), lineWidth: 1)
            }
            // gold edge fingers along the bottom
            for i in 0..<22 {
                let f = r(CGRect(x: 40 + CGFloat(i) * 42, y: 520, width: 24, height: 34))
                ctx.fill(Path(f), with: .color(Color(red: 0.8, green: 0.66, blue: 0.3)))
            }
            // parts
            for part in Self.parts {
                let rect = r(part.rect)
                let body = Path(roundedRect: rect, cornerRadius: 3 * s)
                ctx.drawLayer { l in
                    l.addFilter(.shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 2))
                    l.fill(body, with: .color(Self.fill(part.tone)))
                }
                ctx.stroke(body, with: .color(.white.opacity(0.18)), lineWidth: 1)
                // pin rows and the notch on the left end
                let pins = max(4, Int(part.rect.width / 14))
                for i in 0..<pins {
                    let x = rect.minX + (CGFloat(i) + 0.5) * rect.width / CGFloat(pins)
                    ctx.fill(Path(CGRect(x: x - 1.5 * s, y: rect.minY - 4 * s, width: 3 * s, height: 4 * s)), with: .color(.gray))
                    ctx.fill(Path(CGRect(x: x - 1.5 * s, y: rect.maxY, width: 3 * s, height: 4 * s)), with: .color(.gray))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: rect.minX + 4 * s, y: rect.midY - 3 * s, width: 6 * s, height: 6 * s)),
                         with: .color(.black.opacity(0.6)))
                ctx.draw(Text(part.label).font(.system(size: max(8, 15 * s), weight: .bold, design: .monospaced))
                    .foregroundColor(.white), at: CGPoint(x: rect.midX, y: rect.midY - 7 * s))
                ctx.draw(Text(part.sub).font(.system(size: max(7, 11 * s), design: .monospaced))
                    .foregroundColor(.white.opacity(0.7)), at: CGPoint(x: rect.midX, y: rect.midY + 9 * s))
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("apple1-board")
        .accessibilityLabel("Simplified diagram of the Apple-1 board: 6502 CPU, 6820 PIA, Woz Monitor ROM, four banks of RAM, video section, keyboard socket and power regulators")
    }
}
