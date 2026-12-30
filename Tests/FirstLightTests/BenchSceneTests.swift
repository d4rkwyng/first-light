import Testing
import SwiftUI
import AppKit
@testable import FirstLight

/// The bench scene views shared with iOS (Workbench.swift, MonitorView.swift).
@MainActor
@Suite(.serialized)
struct BenchSceneTests {

    @Test func phonePortraitGetsTheBottomStrip() {
        // iPhone 17 portrait: about 377 pt of width for the monitor
        let fit = MonitorFit.best(in: CGSize(width: 377, height: 560))
        #expect(fit.panel == .bottom)
        #expect(fit.size.width <= 377 + 0.5)
        #expect(fit.size.height <= 560 + 0.5)
    }

    @Test func iPadGetsTheMacSideColumn() {
        let fit = MonitorFit.best(in: CGSize(width: 800, height: 700))
        #expect(fit.panel == .side)
        #expect(fit.size.height >= MonitorFit.sideMinHeight)
    }

    @Test func shortBoxNeverGetsASqueezedSideColumn() {
        // a phone on its side: wide enough, too short for the knob column
        let fit = MonitorFit.best(in: CGSize(width: 700, height: 300))
        #expect(fit.panel == .bottom)
        #expect(fit.size.height <= 300 + 0.5)
    }

    @Test func fittedHeightIsLinearInWidth() {
        for panel in [MonitorPanel.side, .bottom] {
            let a = MonitorFit.size(panel, in: CGSize(width: 400, height: 10_000))
            let b = MonitorFit.size(panel, in: CGSize(width: 800, height: 10_000))
            #expect(abs((b.height - a.height) - 400 / MonitorFit.pictureAspect) < 0.01)
        }
    }

    /// A slightly turned V-HOLD keeps the picture where it is, so the last
    /// line stays readable; only far off center does it roll, each way.
    @Test func vHoldHoldsThePictureUntilItRolls() {
        for hold in [0, 0.1, -0.28, 0.28, 0.55, -0.55] {
            for frame in [0, 15, 59] { #expect(TerminalView.roll(vHold: hold, frame: frame) == 0) }
        }
        #expect(TerminalView.roll(vHold: 0.6, frame: 15) == 0.25)
        #expect(TerminalView.roll(vHold: -1, frame: 30) == -0.5)
    }

    /// Renders the Mac monitor and workbench offscreen. With FL_RENDER_DIR set,
    /// writes the PNGs there so two builds can be compared pixel for pixel.
    @Test func macSceneRenders() throws {
        let controller = MachineController()
        let dir = ProcessInfo.processInfo.environment["FL_RENDER_DIR"]
        func render<V: View>(_ name: String, _ view: V, _ size: CGSize) throws {
            let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
            renderer.scale = 2
            let image = try #require(renderer.cgImage, "\(name) did not render")
            #expect(image.width == Int(size.width * 2))
            if let dir {
                let rep = NSBitmapImageRep(cgImage: image)
                let png = try #require(rep.representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
            }
        }
        try render("workbench", WorkbenchBackground(), CGSize(width: 1280, height: 640))
        try render("monitor-bare", MonitorView(controller: controller), CGSize(width: 760, height: 585))
        controller.connectEverything()
        try render("monitor-connected", MonitorView(controller: controller), CGSize(width: 760, height: 585))
        controller.crtBrightness = 0.6; controller.crtContrast = -0.4; controller.vHold = 0.3
        try render("monitor-knobs", MonitorView(controller: controller), CGSize(width: 760, height: 585))
        controller.monitorOn = false
        try render("monitor-off", MonitorView(controller: controller), CGSize(width: 760, height: 585))
        try render("tube-off", TubeView(controller: controller), CGSize(width: 600, height: 470))
    }
}
