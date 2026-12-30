import SwiftUI
#if DEBUG
import os
import QuartzCore
#endif

/// The board: the Mac app's own `BoardView` (shared source, not a copy), with
/// the parts shelf beside it and a line of text under it. The design space is
/// 1000 x 582 points, aspect-fit. Pinch to zoom (1x to 4x); once zoomed, drag
/// the bare board to pan.
///
/// The button at the end of the shelf gives the board the whole window
/// (`full`). There an upright window starts zoomed until the board fills it,
/// because the wide board would otherwise be a strip across the middle.
///
/// It works as on the Mac: drag a chip off its socket or a plug off its
/// connector to pull it, drag it back from the shelf to seat it, or double-tap
/// to do either. A tap rings a part and says what it is, where the Mac uses the
/// pointer.
struct BoardPageHost: View {
    let controller: MachineController
    let drag: PartDrag
    var full = false
    let toggleFull: () -> Void

    /// nil until the first pinch: the starting zoom, which follows the window.
    @ViewState private var zoom: CGFloat?
    @ViewState private var pinch: CGFloat = 1
    @ViewState private var pan: CGSize = .zero
    /// The board's viewport on screen, for judging shelf drops.
    @ViewState private var frame: CGRect = .zero
    @GestureState private var panning: CGSize = .zero

    private static let minZoom: CGFloat = 1
    private static let maxZoom: CGFloat = 4
    private static let infoHeight: CGFloat = 46
    /// How far beside a part a tap still counts, in points on screen.
    private static let reach: CGFloat = 14

    /// The board's size in `box` with the shelf along `axis`.
    private static func boardSize(in box: CGSize, shelf axis: Axis) -> CGSize {
        let w = box.width - (axis == .vertical ? PartsShelf.thickness + 6 : 0)
        let h = box.height - (axis == .horizontal ? PartsShelf.thickness + 6 : 0)
        let d = BoardView.designSize
        let fit = max(0, min(w / d.width, h / d.height))
        return CGSize(width: d.width * fit, height: d.height * fit)
    }

    var body: some View {
        GeometryReader { geo in
            // the text goes when the page is too short to spare it
            let showInfo = geo.size.height >= 220
            let box = CGSize(width: geo.size.width,
                             height: geo.size.height - (showInfo ? Self.infoHeight + 6 : 0))
            // the shelf goes on whichever side leaves the bigger board
            let side = Self.boardSize(in: box, shelf: .vertical), top = Self.boardSize(in: box, shelf: .horizontal)
            let axis: Axis = side.width >= top.width ? .vertical : .horizontal
            let size = axis == .vertical ? side : top
            // the board keeps to its own shape, except in the whole window,
            // where a zoomed board may use all the room beside the shelf
            let view = full ? CGSize(width: max(0, box.width - (axis == .vertical ? PartsShelf.thickness + 6 : 0)),
                                     height: max(0, box.height - (axis == .horizontal ? PartsShelf.thickness + 6 : 0)))
                            : size
            let layout = axis == .vertical ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 6))
            VStack(spacing: 6) {
                layout {
                    PartsShelf(controller: controller, drag: drag, axis: axis,
                               length: axis == .vertical ? view.height : view.width, full: full, toggleFull: toggleFull)
                        .frame(width: axis == .horizontal ? view.width : nil,
                               height: axis == .vertical ? view.height : nil)
                    board(size, in: view)
                }
                if showInfo {
                    info.frame(width: geo.size.width, height: Self.infoHeight)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        #if DEBUG
        .onAppear { BoardPerf.appeared() }
        .onDisappear { BoardPerf.disappeared() }
        #endif
        // boardFrame stays: folding swaps one board for another, and the old one
        // goes away after the new one has reported where it is
        .onDisappear { drag.cancel(); controller.clearTouch(); controller.hoverInfo = nil }
    }

    /// Where the whole board is drawn on screen: `size` in the middle of the
    /// viewport `frame`, scaled about the center and panned. (Scale effects do
    /// not change layout, so this cannot be measured.)
    private static func shown(_ frame: CGRect, size: CGSize, zoom z: CGFloat, pan: CGSize) -> CGRect {
        CGRect(x: frame.midX - size.width * z / 2 + pan.width, y: frame.midY - size.height * z / 2 + pan.height,
               width: size.width * z, height: size.height * z)
    }

    /// The zoom before any pinch: 1, or in an upright whole window, enough for
    /// the board to fill it.
    private static func startZoom(_ size: CGSize, in view: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0, view.height > view.width else { return 1 }
        return min(max(1, view.height / size.height), maxZoom)
    }

    /// `pan`, kept from pulling the board's edge inside the viewport.
    private static func clamped(_ pan: CGSize, _ size: CGSize, zoom z: CGFloat, in view: CGSize) -> CGSize {
        let x = max(0, (size.width * z - view.width) / 2), y = max(0, (size.height * z - view.height) / 2)
        return CGSize(width: min(max(pan.width, -x), x), height: min(max(pan.height, -y), y))
    }

    private func board(_ size: CGSize, in view: CGSize) -> some View {
        let design = BoardView.designSize
        let base = zoom ?? (full ? Self.startZoom(size, in: view) : 1)
        let z = min(max(base * pinch, Self.minZoom), Self.maxZoom)
        let zoomed = z > 1.001
        let offset = Self.clamped(CGSize(width: pan.width + panning.width, height: pan.height + panning.height),
                                  size, zoom: z, in: view)
        return BoardView(controller: controller, touchTarget: drag.target)
            .frame(width: design.width, height: design.height)
            .scaleEffect(size.width / design.width)
            .frame(width: size.width, height: size.height)
            .scaleEffect(z, anchor: .center)
            .offset(offset)
            .overlay {
                TouchedPartMarks(part: controller.touched, board: CGSize(width: size.width * z, height: size.height * z))
                    .offset(offset)
            }
            .frame(width: view.width, height: view.height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onChange(of: Self.shown(frame, size: size, zoom: z, pan: offset), initial: true) { _, new in drag.boardFrame = new }
            // carrying a part whose spot is out of view: bring the spot in
            .onChange(of: drag.part) { _, part in
                guard zoomed, let zone = part?.zone else { return }
                let spot = CGPoint(x: (zone.midX / design.width - 0.5) * size.width * z,
                                   y: (zone.midY / design.height - 0.5) * size.height * z)
                let margin: CGFloat = 40
                if abs(spot.x + offset.width) > view.width / 2 - margin || abs(spot.y + offset.height) > view.height / 2 - margin {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        pan = Self.clamped(CGSize(width: -spot.x, height: -spot.y), size, zoom: z, in: view)
                    }
                }
            }
            // at 1x nothing is clipped, so a lifted chip can leave the board
            .clipShape(Rectangle().inset(by: zoomed ? 0 : -200))
            .contentShape(Rectangle())
            // a tap beside a part means that part; on bare board it clears the mark
            .onTapGesture { point in
                let scale = size.width * z / design.width
                guard scale > 0 else { return }
                let spot = CGPoint(x: (point.x - view.width / 2 - offset.width) / scale + design.width / 2,
                                   y: (point.y - view.height / 2 - offset.height) / scale + design.height / 2)
                if let part = TouchedPart.nearest(to: spot, within: Self.reach / scale, controller) {
                    controller.touch(part)
                } else {
                    controller.clearTouch()
                }
            }
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { pinch = $0.magnification }
                    .onEnded { value in
                        let end = min(max(base * value.magnification, Self.minZoom), Self.maxZoom)
                        zoom = end <= 1.001 ? 1 : end
                        pinch = 1
                        pan = Self.clamped(pan, size, zoom: end, in: view)
                    })
            // plain priority: a drag that starts on a chip or a plug is theirs
            .gesture(
                DragGesture()
                    .updating($panning) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        pan = Self.clamped(CGSize(width: pan.width + value.translation.width,
                                                  height: pan.height + value.translation.height),
                                           size, zoom: z, in: view)
                    },
                including: zoomed ? .all : .subviews)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("apple1-board")
            .accessibilityLabel(label)
    }

    /// The Mac's info bar, in one short strip: what was tapped, else what is
    /// missing, else how to use the board.
    private var info: some View {
        let out = BenchPart.all.filter { !$0.isIn(controller) }.map(\.name)
        let text = controller.hoverInfo
            ?? (out.isEmpty
                ? (full ? "Tap a part to see what it does. Drag a chip or a plug to pull it. Pinch to zoom; drag bare board to move it."
                        : "Tap a part to see what it does. Drag a chip or a plug off the board to pull it.")
                : "On the shelf: \(out.joined(separator: ", ")). Drag each one back to its outline, or double-tap it.")
        return ScrollView {
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.35)))
        .accessibilityIdentifier("board-info")
    }

    /// The board is one VoiceOver element: its chips and plugs have no
    /// individual accessibility (the shelf's parts do), so say what is on it and whether it is live.
    private var label: String {
        "Apple-1 board: 6502 CPU, 6820 PIA, Woz Monitor ROM, RAM, video section, keyboard socket and power supply. "
            + (controller.powered ? "Powered." : "Unpowered.")
    }
}

#if DEBUG
/// Debug-only timing of the board. It is built when it first shows, so the
/// in-app number is: `onAppear` to the next display refresh,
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
