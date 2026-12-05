import SwiftUI
#if DEBUG
import os
import QuartzCore
#endif

/// The board page of the pager: the Mac app's own `BoardView` (shared source,
/// not a copy), scaled to fit the page. The design space is 1000 x 582 points;
/// the board is aspect-fit and top-aligned so it sits right under the screen.
/// Pinch to zoom (1x to 4x); once zoomed, drag to pan. Zooming back out to 1x
/// restores the swipe between pages.
///
/// The board stays live: chips glow with bus activity and the power net lights
/// with the supply, both read from the same `MachineController` the screen uses.
/// Touch has no hover, and lifting chips or pulling plugs by dragging is
/// macOS-only (it would fight the swipe); on touch, double-tap a chip or a
/// plug does the same job.
struct BoardPageHost: View {
    let controller: MachineController

    @ViewState private var zoom: CGFloat = 1
    @ViewState private var pinch: CGFloat = 1
    @ViewState private var pan: CGSize = .zero
    @GestureState private var drag: CGSize = .zero

    private static let minZoom: CGFloat = 1
    private static let maxZoom: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let design = BoardView.designSize
            let fit = min(geo.size.width / design.width, geo.size.height / design.height)
            let z = min(max(zoom * pinch, Self.minZoom), Self.maxZoom)
            BoardView(controller: controller)
                .frame(width: design.width, height: design.height)
                .scaleEffect(fit)
                .frame(width: design.width * fit, height: design.height * fit)
                .scaleEffect(z, anchor: .center)
                .offset(x: (pan.width + drag.width) * (z > 1 ? 1 : 0),
                        y: (pan.height + drag.height) * (z > 1 ? 1 : 0))
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { pinch = $0.magnification }
                        .onEnded { value in
                            zoom = min(max(zoom * value.magnification, Self.minZoom), Self.maxZoom)
                            pinch = 1
                            if zoom <= 1.001 { zoom = 1; pan = .zero }
                        })
                .highPriorityGesture(
                    DragGesture()
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            pan.width += value.translation.width
                            pan.height += value.translation.height
                        },
                    including: zoom > 1.001 ? .all : .none)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("apple1-board")
        .accessibilityLabel(label)
        #if DEBUG
        .onAppear { BoardPerf.appeared() }
        .onDisappear { BoardPerf.disappeared() }
        #endif
    }

    /// The board is one VoiceOver element: its chips and plugs have no
    /// individual accessibility, so say what is on it and whether it is live.
    private var label: String {
        "Apple-1 board: 6502 CPU, 6820 PIA, Woz Monitor ROM, RAM, video section, keyboard socket and power supply. "
            + (controller.powered ? "Powered." : "Unpowered.")
    }
}

#if DEBUG
/// Debug-only timing of the board page. SwiftUI's page-style TabView builds the
/// board page when the pager appears and calls `onAppear` when a swipe starts
/// toward it, so the in-app number is: `onAppear` to the next display refresh,
/// which arrives late if the main thread is busy building and drawing the board.
/// Also times a load plus forced decode of the three board layers. Logged as
/// `FLPERF ...` to the unified log (subsystem app.firstlight.ios) and emitted as
/// signposts for Instruments. Not compiled into Release builds.
@MainActor
enum BoardPerf {
    private static let log = Logger(subsystem: "app.firstlight.ios", category: "perf")
    private static let signposter = OSSignposter(subsystem: "app.firstlight.ios", category: "perf")
    private static var visits = 0
    private static var link: DisplayLinkTarget?

    static func pageSelected(_ page: Int) { log.notice("FLPERF page selected \(page, privacy: .public)") }
    static func disappeared() { log.notice("FLPERF board onDisappear") }

    static func appeared() {
        let start = CACurrentMediaTime()
        visits += 1
        let visit = visits == 1 ? "cold" : "warm"
        let state = signposter.beginInterval("board-first-frame")
        link = DisplayLinkTarget { frame in
            let ms = (frame - start) * 1000
            log.notice("FLPERF \(visit, privacy: .public) appear-to-first-frame ms=\(String(format: "%.1f", ms), privacy: .public)")
            signposter.endInterval("board-first-frame", state)
            link = nil
        }
        if visits == 1 { logDecode() }
    }

    private static func logDecode() {
        for name in ["board-copper", "board-silk", "board-power"] {
            guard let url = FirstLightResources.bundle.firstLightURL(forResource: name, withExtension: "png", subdirectory: "Resources") else { continue }
            let t0 = CACurrentMediaTime()
            let image = UIImage(contentsOfFile: url.path)
            let t1 = CACurrentMediaTime()
            _ = image?.preparingForDisplay()
            let t2 = CACurrentMediaTime()
            log.notice("FLPERF load \(name, privacy: .public) ms=\(String(format: "%.1f", (t1 - t0) * 1000), privacy: .public) decode ms=\(String(format: "%.1f", (t2 - t1) * 1000), privacy: .public)")
        }
    }

    private final class DisplayLinkTarget: NSObject {
        private var displayLink: CADisplayLink?
        private let fire: (CFTimeInterval) -> Void
        init(_ fire: @escaping (CFTimeInterval) -> Void) {
            self.fire = fire
            super.init()
            displayLink = CADisplayLink(target: self, selector: #selector(tick(_:)))
            displayLink?.add(to: .main, forMode: .common)
        }
        @objc private func tick(_ l: CADisplayLink) {
            l.invalidate()
            displayLink = nil
            fire(l.timestamp)
        }
    }
}
#endif
