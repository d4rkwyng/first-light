import SwiftUI

/// One thing that can come off the bench: a peripheral's plug, or a set of
/// socketed chips. The Mac's shelf lists the same parts.
enum BenchPart: Hashable {
    case plug(Peripheral)
    case chips(ChipGroup)

    /// Everything on the iOS shelf. The cassette card is left out: its art is
    /// not shipped on iOS, so its slot stays empty (see BoardView).
    static let all: [BenchPart] =
        Peripheral.allCases.filter { $0 != .aciCard }.map(BenchPart.plug)
        + ChipGroup.allCases.map(BenchPart.chips)

    var name: String {
        switch self { case .plug(let p): p.name; case .chips(let g): g.name }
    }
    var symbol: String {
        switch self { case .plug(let p): p.symbol; case .chips(let g): g.symbol }
    }
    var blurb: String {
        switch self { case .plug(let p): p.blurb; case .chips(let g): g.blurb }
    }
    /// The string BoardView matches its drop targets against.
    var payload: String {
        switch self { case .plug(let p): p.rawValue; case .chips(let g): g.payload }
    }
    var id: String {
        switch self { case .plug(let p): "shelf-\(p.rawValue)"; case .chips(let g): "shelf-\(g.rawValue)" }
    }

    /// Where it goes, in the board's 1000 x 582 design space.
    @MainActor var zone: CGRect {
        switch self {
        case .plug(let p): BoardView.ports.first { $0.id == p }?.frame ?? .zero
        case .chips(let g): BoardView.zone(for: g)
        }
    }

    /// What to ring on the board when it is tapped on the shelf: every chip of
    /// a set that is in, else the outline it goes back to.
    @MainActor func rects(_ c: MachineController) -> [CGRect] {
        if case .chips(let g) = self, isIn(c) { return BoardView.chips.filter { $0.group == g }.map(\.frame) }
        return [zone]
    }

    @MainActor func isIn(_ c: MachineController) -> Bool {
        switch self { case .plug(let p): c.connected.contains(p); case .chips(let g): c.placed.contains(g) }
    }
    @MainActor func putIn(_ c: MachineController) {
        switch self { case .plug(let p): c.connect(p); case .chips(let g): c.place(g) }
    }
    @MainActor func takeOut(_ c: MachineController) {
        switch self { case .plug(let p): c.disconnect(p); case .chips(let g): c.unplace(g) }
    }
}

/// A part on its way from the shelf to the board, under a finger. Points are in
/// global coordinates; the board reports its own on-screen rect (zoom and pan
/// included), so a drop is judged against what the user sees.
@MainActor @Observable
final class PartDrag {
    private(set) var part: BenchPart?
    private(set) var location: CGPoint = .zero
    /// The board's 1000 x 582 design area on screen, nil until a board has shown.
    /// (The shelf is only ever on screen together with a board.)
    @ObservationIgnored var boardFrame: CGRect?

    /// The payload of the part being held over its own spot, else nil.
    private(set) var target: String?

    func move(_ part: BenchPart, to point: CGPoint) {
        self.part = part
        location = point
        let hit = Self.hits(part.zone, at: point, board: boardFrame) ? part.payload : nil
        if hit != target { target = hit }
    }

    /// Let go: seat the part if it is over its spot. True when it was seated.
    @discardableResult
    func drop(_ controller: MachineController) -> Bool {
        defer { cancel() }
        guard let part, target != nil else { return false }
        part.putIn(controller)
        return true
    }

    func cancel() { part = nil; target = nil }

    /// Whether `point` is on `zone` of a board drawn at `board`. Small sockets
    /// on a small board get at least a finger's worth of room (22 pt each way).
    static func hits(_ zone: CGRect, at point: CGPoint, board: CGRect?) -> Bool {
        guard let board, board.width > 0, board.height > 0 else { return false }
        let sx = board.width / BoardView.designSize.width
        let sy = board.height / BoardView.designSize.height
        let onScreen = CGRect(x: board.minX + zone.minX * sx, y: board.minY + zone.minY * sy,
                              width: zone.width * sx, height: zone.height * sy)
        return onScreen.insetBy(dx: min(0, onScreen.width / 2 - 22) - 12,
                                dy: min(0, onScreen.height / 2 - 22) - 12).contains(point)
    }
}

/// The Mac's icon shelf for touch. Green is in the machine, orange is out.
/// Drag a part that is out onto its spot on the board; double-tap any part to
/// put it in or take it out; tap it to read what it is. The button at the end
/// gives the board the whole window, and gives it back.
struct PartsShelf: View {
    let controller: MachineController
    let drag: PartDrag
    let axis: Axis
    /// How long it is drawn, along `axis`.
    let length: CGFloat
    let full: Bool
    let toggleFull: () -> Void

    static let thickness: CGFloat = 44

    /// The whole-window button: a row like the others, but never too thin for a finger.
    private var buttonLength: CGFloat { max(32, length / CGFloat(BenchPart.all.count + 1)) }

    /// Icons shrink on a small phone, so the rows never outgrow the board.
    private var iconSize: CGFloat {
        let row = (length - buttonLength) / CGFloat(BenchPart.all.count)
        return min(17, max(8, row * 0.72))
    }

    var body: some View {
        let layout = axis == .vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(BenchPart.all, id: \.self) { part in item(part) }
            Button(action: toggleFull) {
                Image(systemName: full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.14)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: axis == .horizontal ? buttonLength : nil,
                   height: axis == .vertical ? buttonLength : nil)
            .accessibilityLabel(full ? "Back to the bench" : "Board on the whole screen")
            .accessibilityIdentifier("board-full")
        }
        .frame(width: axis == .vertical ? Self.thickness : nil,
               height: axis == .horizontal ? Self.thickness : nil)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Parts shelf")
        .accessibilityIdentifier("parts-shelf")
    }

    private func item(_ part: BenchPart) -> some View {
        let isIn = part.isIn(controller)
        let held = drag.part == part
        let touched = controller.touched?.payload == part.payload
        return Image(systemName: part.symbol)
            .font(.system(size: iconSize))
            .foregroundStyle(isIn ? Color.green.opacity(0.65) : .orange)
            .opacity(held ? 0.25 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if touched {
                    RoundedRectangle(cornerRadius: 6).fill(TouchedPartMarks.color.opacity(0.22))
                        .strokeBorder(TouchedPartMarks.color, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { toggle(part) }
            .onTapGesture {
                controller.touch(TouchedPart(info: "\(part.name) (\(isIn ? "in" : "on the shelf")). \(part.blurb)",
                                             rects: part.rects(controller), payload: part.payload))
            }
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { value in
                        guard !part.isIn(controller) else { return }
                        if drag.part == nil { controller.sound.chipPick() }
                        drag.move(part, to: value.location)
                    }
                    .onEnded { _ in drag.drop(controller) })
            .accessibilityElement()
            .accessibilityLabel("\(part.name), \(isIn ? "in the machine" : "on the shelf")")
            .accessibilityHint(isIn ? "Takes it out" : "Puts it in")
            .accessibilityAddTraits(touched ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { toggle(part) }
            .accessibilityIdentifier(part.id)
    }

    private func toggle(_ part: BenchPart) {
        if part.isIn(controller) { part.takeOut(controller) } else { part.putIn(controller) }
    }
}

/// The part under the finger, drawn above everything and lifted clear of the
/// fingertip.
struct PartDragGhost: View {
    let drag: PartDrag

    var body: some View {
        GeometryReader { geo in
            if let part = drag.part {
                let origin = geo.frame(in: .global).origin
                Label(part.name, systemImage: part.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(drag.target != nil ? Color.yellow : .orange))
                    .shadow(color: .black.opacity(0.5), radius: 8, y: 6)
                    .fixedSize()
                    .position(x: drag.location.x - origin.x, y: drag.location.y - origin.y - 34)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
