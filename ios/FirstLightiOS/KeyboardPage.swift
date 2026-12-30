import SwiftUI

/// The keyboard page of the pager: the Mac app's own `KeyboardView` (shared
/// source: same caps, legends, colors, phenolic board and layout), fitted to the
/// page by `KeyboardMetrics.fit`.
///
/// Why a fit and not a plain scale: the Mac layout has 12 to 13 caps in a row,
/// so a phone in portrait (about 377 pt of width) cannot give each cap the
/// 36 pt a touch target wants. The widest row's pitch is at most 29 pt even with
/// no gaps. So the keyboard scales to the page width (caps about 22 pt wide
/// on a 393 pt phone), the caps grow taller than the Mac's (up to 3x the
/// width scale, 64 pt at most; the root view gives the keyboard all the height
/// the tube doesn't need) to keep the touch target tall, and legends never
/// drop below 1.2x so they stay readable. On an iPad, or a phone on its side,
/// the same fit gives bigger caps. The keyboard sits at the top of its page, so
/// the screen above it meets it without a dead band.
///
/// The Mac's ribbon-header stub on the board's left edge is left off (it read as a
/// dark tab on a phone). RESET and CLR need a half-second hold here, so a stray
/// touch can't wipe the machine; VoiceOver's default activation does it directly.
///
/// Touch input is the Mac's: each cap's action calls `MachineController.typeKey`
/// through `KeyboardView.send`, with SHIFT and CTRL latching for one key. A tap
/// shows the Mac's click (cap travel, shading), then its flash; a light haptic fires
/// on touch-down. Each cap is a VoiceOver button named for its key, with
/// the identifier `key-<name>` (for example `key-Return`, `key-Period`).
struct KeyboardPage: View {
    let controller: MachineController

    var body: some View {
        GeometryReader { geo in
            KeyboardView(controller: controller,
                         metrics: .fit(in: geo.size))
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Apple-1 keyboard")
        .accessibilityIdentifier("apple1-keyboard")
    }
}
