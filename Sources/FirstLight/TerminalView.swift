import SwiftUI
import Apple1Core

/// The compiled CRT shader, if its metallib shipped (it's built by
/// `xcrun metal` — see Shaders/CRT.metal). Nil on a CLT-only machine,
/// where the Canvas fallback below takes over.
@MainActor let crtShaderLibrary: ShaderLibrary? = {
    guard let url = FirstLightResources.bundle.firstLightURL(forResource: "CRT",
                                                   withExtension: "metallib",
                                                   subdirectory: "Resources")
    else { return nil }
    return ShaderLibrary(url: url)
}()

/// The Apple-1's TV display: 40×24 characters rendered from the actual
/// Signetics 2513 character ROM — the same dots a 1976 TV drew. Blinking
/// @ cursor, phosphor green. Redraws only when the display changes.
struct TerminalView: View {
    let controller: MachineController

    /// V-HOLD this far off center loses the picture.
    static let vHoldLock = 0.55

    /// How far the picture has rolled, as a fraction of its height. A set in
    /// sync holds still over a range of the knob, so a slightly turned V-HOLD
    /// never pushes the last line off the glass; past the range it rolls.
    static func roll(vHold: Double, frame: Int) -> Double {
        guard abs(vHold) > vHoldLock else { return 0 }
        return Double(frame % 60) / 60 * (vHold > 0 ? 1 : -1)
    }

    var body: some View {
        let _ = controller.displayRevision // sole redraw trigger
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .color(Color(red: 0.02, green: 0.05, blue: 0.02)))

            let terminal = controller.machine.terminal
            let cell = CGSize(width: size.width / CGFloat(Terminal.columns),
                              height: size.height / CGFloat(Terminal.rows))
            let font = GlyphFont.shared
            let shift = CGFloat(Self.roll(vHold: controller.vHold, frame: controller.frame)) * size.height

            let ghosts = controller.crtEffects // phosphor trails only in showcase mode
            context.withCGContext { cg in
                cg.interpolationQuality = .none
                @MainActor func draw(_ ascii: UInt8, _ alpha: CGFloat, _ rect: CGRect) {
                    guard let glyph = font.image(for: ascii) else { return }
                    cg.saveGState()
                    cg.setAlpha(alpha)
                    // CGContext draws images bottom-up; flip per glyph
                    cg.translateBy(x: rect.minX, y: rect.maxY)
                    cg.scaleBy(x: 1, y: -1)
                    cg.draw(glyph, in: CGRect(origin: .zero, size: rect.size))
                    cg.restoreGState()
                }
                for row in 0..<Terminal.rows {
                    for col in 0..<Terminal.columns {
                        let idx = row * Terminal.columns + col
                        let isCursor = row == terminal.cursorY && col == terminal.cursorX
                        // the live glyph (the cursor overrides its own cell)
                        let live: UInt8 = isCursor
                            ? (controller.cursorVisible ? 0x40 : 0x20) // @
                            : terminal.screen[idx]
                        // the fading ghost beneath it (never under the cursor)
                        let ghostGlow = (ghosts && !isCursor) ? controller.phosphorGlow[idx] : 0
                        let liveLit = live != 0x20
                        guard liveLit || ghostGlow > 0 else { continue }

                        // 5 dots + 2 blank columns per character cell
                        let rawY = CGFloat(row) * cell.height + cell.height * 0.06 + shift
                        let wrappedY = rawY.truncatingRemainder(dividingBy: size.height)
                        let rect = CGRect(
                            x: CGFloat(col) * cell.width + cell.width / 7,
                            y: wrappedY < 0 ? wrappedY + size.height : wrappedY,
                            width: cell.width * 5 / 7,
                            height: cell.height * 0.88)

                        if ghostGlow > 0 { draw(controller.phosphorGlyph[idx], CGFloat(ghostGlow), rect) }
                        if liveLit { draw(live, 1, rect) }
                    }
                }
            }
        }
        // T7: the real tube — Metal barrel curvature, raster-locked
        // scanlines, bloom and vignette in one pass. Canvas fallback
        // when the metallib isn't available.
        .modifier(CRTGlassModifier(controller: controller))
        .clipShape(RoundedRectangle(
            cornerRadius: controller.crtEffects ? 14 : 4))
        .overlay {
            if controller.crtEffects {
                LinearGradient(colors: [.white.opacity(0.045), .clear, .clear],
                               startPoint: .topLeading, endPoint: .center)
                    .allowsHitTesting(false)
            }
        }
        // Phosphor warm-up: dim and slightly bloomy until the tube heats
        .opacity(controller.crtEffects ? 0.25 + 0.75 * controller.crtWarmth : 1)
        .brightness(controller.crtBrightness * 0.25
                    - (controller.crtEffects ? (1 - controller.crtWarmth) * 0.18 : 0)
                    + min(0, controller.crtContrast) * 0.28) // contrast down dims green toward black
        .blur(radius: controller.crtEffects ? (1 - controller.crtWarmth) * 1.6 : 0)
        // up = more punch; never below 1 (SwiftUI .contrast pivots on mid-gray,
        // which would lift the black glass to gray — a real CONTRAST dims the phosphor).
        .contrast(1 + max(0, controller.crtContrast) * 0.6)
        .aspectRatio(40.0 * 7.0 / (24.0 * 9.0), contentMode: .fit)
        .padding(8)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        // The picture is pixels only; give VoiceOver the same 40×24 text.
        // Re-read on every displayRevision bump, like the Canvas.
        // (iOS: the view covering the tube, HardwareKeyCapture, is the one
        // accessibility element and the keyboard target, so none here.)
        #if os(macOS)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Apple-1 screen")
        .accessibilityValue(Self.accessibleText(controller.machine.terminal))
        .accessibilityAddTraits(.updatesFrequently)
        #endif
    }

    /// The visible screen as text for VoiceOver: non-blank rows, top to
    /// bottom, trailing spaces trimmed, plus where the cursor sits.
    static func accessibleText(_ terminal: Terminal) -> String {
        let rows = (0..<Terminal.rows).map { row -> String in
            var line = terminal.line(row)
            while line.last == " " { line.removeLast() }
            return line
        }.filter { !$0.isEmpty }
        let cursor = "Cursor on line \(terminal.cursorY + 1), column \(terminal.cursorX + 1)."
        return rows.isEmpty ? "Blank. " + cursor
                            : rows.joined(separator: "\n") + "\n" + cursor
    }
}


/// Applies the Metal CRT pass when available, else the Canvas look.
struct CRTGlassModifier: ViewModifier {
    let controller: MachineController

    func body(content: Content) -> some View {
        if !controller.crtEffects {
            content // clean pixels: the pure emulator
        } else if let library = crtShaderLibrary {
            content.visualEffect { view, proxy in
                view.layerEffect(
                    library.crt(.float2(proxy.size),
                                .float(0.12),
                                .float(0.22)),
                    maxSampleOffset: CGSize(width: 60, height: 60))
            }
        } else {
            content
                .overlay {
                    Canvas { ctx, size in
                        var y: CGFloat = 0
                        while y < size.height {
                            ctx.fill(Path(CGRect(x: 0, y: y,
                                                 width: size.width, height: 1)),
                                     with: .color(.black.opacity(0.15)))
                            y += 3
                        }
                    }
                    .allowsHitTesting(false)
                }
                .overlay {
                    RadialGradient(colors: [.clear, .clear, .black.opacity(0.34)],
                                   center: .center, startRadius: 0, endRadius: 420)
                        .allowsHitTesting(false)
                }
        }
    }
}
