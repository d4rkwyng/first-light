import Testing
import SwiftUI
import AppKit
@testable import FirstLight

/// The keyboard is shared with iOS, which sizes it with `KeyboardMetrics`.
/// These pin the Mac's design size (so the iOS fit math starts from the real
/// number) and the fit's rules for a phone and a tablet.
@MainActor
@Suite(.serialized)
struct KeyboardMetricsTests {

    @Test func macMetricsAreTheDesignSize() {
        #expect(KeyboardMetrics.mac == KeyboardMetrics(x: 1, y: 1, text: 1))
        #expect(KeyboardMetrics.mac.gap == CGSize(width: 5, height: 5))
    }

    /// `designSize` is what the Mac keyboard really lays out to.
    @Test func designSizeMatchesTheRenderedKeyboard() throws {
        let c = MachineController()
        c.sound.enabled = false
        let r = ImageRenderer(content: KeyboardView(controller: c))
        r.scale = 1
        let image = try #require(r.nsImage)
        #expect(abs(image.size.width - KeyboardMetrics.designSize.width) < 1,
                "rendered \(image.size)")
        #expect(abs(image.size.height - KeyboardMetrics.designSize.height) < 1,
                "rendered \(image.size)")
    }

    @Test func phonePortraitScalesToWidthAndStretchesTall() {
        // iPhone 17 portrait: 393 pt minus 2 x 8 pt of padding
        let m = KeyboardMetrics.fit(in: CGSize(width: 377, height: 340))
        #expect(abs(m.x - 377.0 / 539.0) < 1e-9)
        // the 12-cap SHIFT row (the widest) fits the width exactly
        #expect(abs(539 * m.x - 377) < 1e-6)
        let capWidth = 32 * m.x, capHeight = 28 * m.y
        #expect(capWidth > 21 && capWidth < 23)
        #expect(capHeight >= capWidth * 1.5, "caps are taller than wide so the touch target stays tall")
        #expect(capHeight <= 64 + 1e-9)
        #expect(m.text >= 1.2, "legends stay readable")
        #expect(KeyboardMetrics.designSize.height * m.y <= 340)
    }

    @Test func heightLimitsTheFit() {
        let m = KeyboardMetrics.fit(in: CGSize(width: 800, height: 150))
        #expect(KeyboardMetrics.designSize.height * m.y <= 150 + 1e-9)
    }

    @Test func tabletGetsBiggerCapsThanTheMac() {
        let m = KeyboardMetrics.fit(in: CGSize(width: 728, height: 380))
        #expect(m.x > 1.3)
        #expect(m.text >= m.x)
        #expect(28 * m.y <= 64 + 1e-9)
    }

    @Test func aPhoneFitDropsTheRibbonStubAndTheMacKeepsIt() {
        #expect(KeyboardMetrics.fit(in: CGSize(width: 377, height: 340)).ribbonStub == false)
        #expect(KeyboardMetrics.mac.ribbonStub)
    }

    @Test func aTallPhonePageGetsTallCaps() {
        // iPhone 17 portrait with the leftover height given to the keyboard
        let m = KeyboardMetrics.fit(in: CGSize(width: 377, height: 420))
        #expect(28 * m.y > 55, "caps \(28 * m.y) pt tall")
        #expect(28 * m.y <= 64 + 1e-9)
        #expect(KeyboardMetrics.designSize.height * m.y <= 420)
    }
}
