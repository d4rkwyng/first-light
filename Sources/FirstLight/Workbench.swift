import SwiftUI

// Shared by the Mac app and the iOS app: pure SwiftUI, no AppKit or UIKit.

/// The garage workbench: worn wood under a desk lamp. All static —
/// drawn once, no animation cost.
struct WorkbenchBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.085),
                                    Color(red: 0.11, green: 0.08, blue: 0.055)],
                           startPoint: .top, endPoint: .bottom)
            // wood grain: long uneven streaks
            Canvas { ctx, size in
                var seed: UInt64 = 0x1976
                func rnd() -> CGFloat {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat(seed >> 33) / CGFloat(UInt32.max)
                }
                for _ in 0..<70 {
                    let y = rnd() * size.height
                    let x0 = rnd() * size.width * 0.3
                    let len = size.width * (0.3 + rnd() * 0.7)
                    var path = Path()
                    path.move(to: CGPoint(x: x0, y: y))
                    path.addCurve(to: CGPoint(x: x0 + len, y: y + (rnd() - 0.5) * 6),
                                  control1: CGPoint(x: x0 + len * 0.3, y: y + (rnd() - 0.5) * 4),
                                  control2: CGPoint(x: x0 + len * 0.7, y: y + (rnd() - 0.5) * 4))
                    ctx.stroke(path,
                               with: .color(.black.opacity(0.05 + 0.08 * Double(rnd()))),
                               lineWidth: 0.8 + rnd() * 1.2)
                }
            }
            // the lamp's pool of light, slightly left of center
            RadialGradient(colors: [Color(red: 0.32, green: 0.26, blue: 0.16).opacity(0.55),
                                    .clear],
                           center: UnitPoint(x: 0.42, y: 0.32),
                           startRadius: 0, endRadius: 700)
            // room vignette
            RadialGradient(colors: [.clear, .clear, .black.opacity(0.45)],
                           center: .center, startRadius: 0, endRadius: 1100)
        }
        .ignoresSafeArea()
    }
}
