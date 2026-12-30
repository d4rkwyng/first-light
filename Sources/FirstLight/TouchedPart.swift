import SwiftUI

/// The part a tap picked out on a touch screen. It stays marked, and its text
/// stays in the info strip, until another tap or until something is pulled or
/// seated. The Mac never sets one: there the pointer rests on the part.
struct TouchedPart: Equatable {
    let info: String
    /// What to ring, in the board's 1000 x 582 design space.
    let rects: [CGRect]
    /// Matches a part on the shelf (`Peripheral.rawValue` or `ChipGroup.payload`).
    var payload: String?

    @MainActor static func chip(_ chip: Chip, _ controller: MachineController) -> TouchedPart {
        let present = chip.group.map { controller.placed.contains($0) } ?? true
        return TouchedPart(info: BoardView.info(for: chip, present: present, controller),
                           rects: [chip.frame], payload: chip.group?.payload)
    }

    static func port(_ port: Port) -> TouchedPart {
        TouchedPart(info: port.id.blurb, rects: [port.frame], payload: port.id.rawValue)
    }

    @MainActor static func emptyZone(_ group: ChipGroup) -> TouchedPart {
        TouchedPart(info: "Empty: \(group.name). \(group.blurb)",
                    rects: [BoardView.zone(for: group)], payload: group.payload)
    }

    /// The part closest to `point`, for taps that land beside one: on a phone
    /// a chip is narrower than a fingertip. Nil if nothing is `within` reach.
    @MainActor static func nearest(to point: CGPoint, within: CGFloat, _ controller: MachineController) -> TouchedPart? {
        func distance(_ r: CGRect) -> CGFloat {
            hypot(max(r.minX - point.x, 0, point.x - r.maxX), max(r.minY - point.y, 0, point.y - r.maxY))
        }
        var best: (distance: CGFloat, part: () -> TouchedPart)?
        func consider(_ rect: CGRect, _ part: @escaping () -> TouchedPart) {
            let d = distance(rect)
            if d <= within, d < best?.distance ?? .infinity { best = (d, part) }
        }
        for item in BoardPassives.items {
            consider(item.rect) { TouchedPart(info: BoardView.passiveBlurb(item.kind), rects: [item.rect]) }
        }
        for chip in BoardView.chips where chip.id != "clock6800" || controller.populate6800 {
            consider(chip.frame) { .chip(chip, controller) }
        }
        for port in BoardView.ports { consider(port.frame) { .port(port) } }
        return best?.part()
    }
}

/// Rings around the touched part, drawn over the board in screen points, so
/// they are as easy to see on a small or a zoomed-out board as on a big one.
struct TouchedPartMarks: View {
    let part: TouchedPart?
    /// The size the board is drawn at.
    let board: CGSize

    static let color = Color(red: 0.25, green: 0.95, blue: 1)
    private static let minSide: CGFloat = 16

    /// `rect` on a board drawn at `board`, with room for the ring around it.
    static func ring(_ rect: CGRect, board: CGSize) -> CGRect {
        let sx = board.width / BoardView.designSize.width, sy = board.height / BoardView.designSize.height
        let w = max(rect.width * sx + 8, minSide), h = max(rect.height * sy + 8, minSide)
        return CGRect(x: rect.midX * sx - w / 2, y: rect.midY * sy - h / 2, width: w, height: h)
    }

    var body: some View {
        ZStack {
            if let part {
                ForEach(Array(part.rects.enumerated()), id: \.offset) { _, rect in
                    let ring = Self.ring(rect, board: board)
                    let shape = RoundedRectangle(cornerRadius: 4)
                    // no fill: the part inside must stay readable
                    shape.stroke(Color.black.opacity(0.7), lineWidth: 5)
                        .overlay(shape.stroke(Self.color, lineWidth: 2.5)
                            .shadow(color: Self.color.opacity(0.8), radius: 4))
                        .frame(width: ring.width, height: ring.height)
                        .position(x: ring.midX, y: ring.midY)
                }
            }
        }
        .frame(width: board.width, height: board.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
