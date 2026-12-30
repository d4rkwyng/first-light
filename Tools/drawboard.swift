// Draws the iPhone and iPad board artwork (ios/BoardArt/*.png): First Light's
// own drawing, with no fabrication file or photograph as input. The parts
// stand where the app draws them (BoardPassives and the table below); the
// traces, pours and lettering are laid out by this program.
//
//   swiftc -parse-as-library -o /tmp/drawboard Tools/drawboard.swift Sources/FirstLight/BoardPassives.swift
//   /tmp/drawboard ios/BoardArt
//
// Same input, same picture: the routing uses a fixed seed.
import AppKit

private typealias P = CGPoint

/// Small deterministic generator (SplitMix64).
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A socketed part: where it stands and what is printed next to it.
private struct Part {
    let name: String
    let rect: CGRect
    var vertical: Bool { rect.height > rect.width }
    var pinsPerSide: Int { Int(((vertical ? rect.height : rect.width) / 6.4 + (vertical ? 1.5 : -0.5)).rounded()) }

    /// Pin centers: the left (or top) side, then the right (or bottom) side.
    var pins: [[P]] {
        let n = pinsPerSide, span = CGFloat(n - 1) * 6.4
        return [-1, 1].map { side in
            (0..<n).map { i in
                let along = CGFloat(i) * 6.4 - span / 2
                return vertical ? P(x: rect.midX + side * 9.6, y: rect.midY + along)
                                : P(x: rect.midX + along, y: rect.midY + side * (rect.height / 2 + 3.2))
            }
        }
    }
}

private struct Row { let letter: String; let y: CGFloat; let parts: [Part] }

private func col(_ n: Double) -> CGFloat { CGFloat(51.2 * n - 12.5) }

private func dips(_ y: CGFloat, _ list: [(Double, String, CGFloat)]) -> [Part] {
    list.map { n, name, h in Part(name: name, rect: CGRect(x: col(n) - 6.4, y: y - h / 2, width: 12.8, height: h)) }
}

private let tall: CGFloat = 41.6, short: CGFloat = 35.2

private let rows: [Row] = [
    Row(letter: "D", y: 128, parts: dips(128, [
        (1, "74166", tall), (6, "74160", tall), (7, "74161", tall), (8, "74161", tall), (9, "74161", tall),
        (10, "7400", short), (11, "74161", tall), (12, "7404", short), (15, "74123", tall)])
        + [Part(name: "2513", rect: CGRect(x: 75.5, y: 112, width: 80, height: 32))]
        + [4, 5, 14].flatMap { n in
            [115.2, 140.8].map { Part(name: $0 > 120 ? "2504" : "", rect: CGRect(x: col(n) - 6.4, y: $0 - 8, width: 12.8, height: 16)) }
        }),
    Row(letter: "C", y: 244, parts: dips(244, [
        (1, "7404", short), (3, "2519", tall), (4, "74157", tall), (5, "7427", short), (6, "7410", short),
        (7, "74174", tall), (8, "7450", short), (9, "7432", short), (10, "7402", short), (12, "7408", short),
        (13, "74175", tall), (14, "74157", tall), (15, "7400", short)])
        + [230.4, 256].map { Part(name: $0 > 240 ? "2504" : "", rect: CGRect(x: col(11) - 6.4, y: $0 - 8, width: 12.8, height: 16)) }),
    Row(letter: "B", y: 365, parts: dips(365, [
        (1, "7400", short), (2, "7410", short), (3, "74123", tall), (4, "KEYBOARD", tall), (5, "74S257", tall),
        (6, "74S257", tall), (7, "74S257", tall), (8, "74S257", tall)]
        + (0..<8).map { (Double(11 + $0), "X\(7 - $0)", tall) })
        + [Part(name: "74154", rect: CGRect(x: 433.9, y: 348.8, width: 80, height: 32))]),
    Row(letter: "A", y: 499.3, parts: dips(499.3, [
        (1, "3601", tall), (2, "3601", tall), (9, "8T97", tall), (10, "8T97", tall)]
        + (0..<8).map { (Double(11 + $0), "W\(7 - $0)", tall) })
        + [Part(name: "6820 PIA", rect: CGRect(x: 126.7, y: 483.3, width: 131.2, height: 32)),
           Part(name: "6502 PROCESSOR", rect: CGRect(x: 280.3, y: 483.3, width: 131.2, height: 32))]),
]

/// A band of the board that carries horizontal traces. `bends`: every trace in
/// the band steps up or down together at these places, at 45 degrees.
private struct Channel {
    let x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>
    var bends: [(x: CGFloat, dy: CGFloat)] = []
    var taken: [Int: [ClosedRange<CGFloat>]] = [:]
    static let pitch: CGFloat = 3.3
    var tracks: Int { Int((y.upperBound - y.lowerBound) / Self.pitch) + 1 }

    init(_ x: ClosedRange<CGFloat>, _ y: ClosedRange<CGFloat>, _ bends: [(x: CGFloat, dy: CGFloat)] = []) {
        self.x = x; self.y = y; self.bends = bends
    }

    func height(_ track: Int, at x: CGFloat) -> CGFloat {
        var y = self.y.lowerBound + CGFloat(track) * Self.pitch
        for b in bends { y += min(max(x - b.x, 0), abs(b.dy)) * (b.dy < 0 ? -1 : 1) }
        return y
    }

    func path(_ track: Int, _ from: CGFloat, _ to: CGFloat) -> [P] {
        let stops = bends.flatMap { [$0.x, $0.x + abs($0.dy)] }.filter { $0 > from && $0 < to }.sorted()
        return ([from] + stops + [to]).map { P(x: $0, y: height(track, at: $0)) }
    }

    mutating func claim(_ span: ClosedRange<CGFloat>, order: [Int]) -> Int? {
        let wide = span.lowerBound - 4 ... span.upperBound + 4
        guard let t = order.first(where: { !(taken[$0] ?? []).contains { $0.overlaps(wide) } }) else { return nil }
        taken[t, default: []].append(span)
        return t
    }
}

private struct Trace { let points: [P]; let width: CGFloat }

private struct Art {
    var top: [Trace] = [], bottom: [Trace] = [], power: [Trace] = []
    var gold: [Trace] = [], vias: [P] = [], pads: [(P, CGFloat)] = []
    var rng = Seeded(state: 1976)

    mutating func route() {
        var channels = [
            Channel(24...770, 74...95, [(150, -4), (400, 4), (640, -3)]),                 // above D
            Channel(24...790, 170...207, [(210, 4), (455, -6), (690, 3)]),                 // D to C
            Channel(168...790, 284...297, [(330, 3), (610, -3)]),                          // C to B, the whole width
            Channel(168...408, 304...329, [(250, -2)]),                                    //   left of the jumper field
            Channel(545...912, 301...328, [(700, 3)]),                                     //   right of it
            Channel(24...950, 406...461, [(265, 6), (520, -6)]),                           // B to A
            Channel(24...912, 541...554, [(300, 3), (620, -3)]),                           // below A
        ]
        edgeConnector(&channels[5])
        memoryArrays()

        // Every pin leaves its part through the gap beside it, on the back of
        // the board, and meets a horizontal trace on the front.
        var ends: [[(x: CGFloat, from: P, lane: P)]] = Array(repeating: [], count: channels.count)
        for (r, row) in rows.enumerated() {
            let above = [[0], [1], [2, 3, 4], [5]][r], below = [[1], [2], [5], [6]][r]
            for part in row.parts {
                let isRAM = part.name.count == 2
                for (s, side) in part.pins.enumerated() {
                    for (i, pin) in side.enumerated() {
                        let n = side.count
                        // corner pins feed the power rails
                        if part.vertical, (s == 0 && i == n - 1) || (s == 1 && i == 0) { continue }
                        if isRAM && !(col(11) - 8 > part.rect.minX && s == 0) { continue }
                        let up = part.vertical ? i < n / 2 : s == 0
                        let lane: P
                        if part.vertical {
                            let depth = CGFloat(up ? i : n - 1 - i)
                            let dir: CGFloat = s == 0 ? -1 : 1
                            let dx = dir * (4.2 + depth * 3.1)
                            lane = P(x: pin.x + dx, y: pin.y + (up ? -1 : 1) * abs(dx))
                        } else { lane = pin }
                        for c in (up ? above : below) where channels[c].x.contains(lane.x) {
                            ends[c].append((lane.x, pin, lane))
                            break
                        }
                    }
                }
            }
        }
        for c in channels.indices {
            var open = ends[c].sorted { $0.x < $1.x }
            while open.count > 1 {
                let a = open.removeFirst()
                // mostly short hops, now and then a long run across the board
                let reach: CGFloat = Double.random(in: 0...1, using: &rng) < 0.3 ? 520 : 150
                let near = open.indices.filter { open[$0].x - a.x > 14 && open[$0].x - a.x < reach }
                guard let pick = near.randomElement(using: &rng) else { continue }
                let b = open[pick]
                let mid = channels[c].tracks / 2
                let order = (0..<channels[c].tracks).sorted { abs($0 - mid) < abs($1 - mid) }
                guard let t = channels[c].claim(a.x...b.x, order: order) else { continue }
                open.remove(at: pick)
                top.append(Trace(points: channels[c].path(t, a.x, b.x), width: 1.5))
                for e in [a, b] {
                    let meet = P(x: e.x, y: channels[c].height(t, at: e.x))
                    bottom.append(Trace(points: [e.from, e.lane, meet], width: 1.4))
                    vias.append(meet)
                }
            }
            // spare tracks carry the long lines of the bus
            for t in 0..<channels[c].tracks {
                let x = channels[c].x
                var from = x.lowerBound + CGFloat.random(in: 0...60, using: &rng)
                while from < x.upperBound - 60 {
                    let to = min(from + CGFloat.random(in: 60...260, using: &rng), x.upperBound)
                    if channels[c].claim(from...to, order: [t]) != nil {
                        top.append(Trace(points: channels[c].path(t, from, to), width: 1.5))
                        vias += [from, to].map { P(x: $0, y: channels[c].height(t, at: $0)) }
                    }
                    from = to + CGFloat.random(in: 12...50, using: &rng)
                }
            }
        }
    }

    /// The memory chips share their address lines: straight across, pin to pin.
    mutating func memoryArrays() {
        for row in rows.suffix(2) {
            let ram = row.parts.filter { $0.name.count == 2 }
            for (a, b) in zip(ram, ram.dropFirst()) {
                for (i, (p, q)) in zip(a.pins[1], b.pins[0]).enumerated() where i > 0 && i < 7 {
                    let dip: CGFloat = i < 4 ? 2.2 : -2.2
                    top.append(Trace(points: [p, P(x: p.x + 7, y: p.y), P(x: p.x + 9.2, y: p.y + dip),
                                              P(x: q.x - 9.2, y: q.y + dip), P(x: q.x - 7, y: q.y), q], width: 1.4))
                }
            }
        }
    }

    /// 22 gold fingers on the right edge, fanned into the wide bus.
    mutating func edgeConnector(_ bus: inout Channel) {
        for k in 0..<22 {
            let y = 319.6 + CGFloat(k) * 10
            gold.append(Trace(points: [P(x: 979, y: y), P(x: 991, y: y)], width: 6.6))
            pads += [(P(x: 957.4, y: y + 5), 2.6), (P(x: 966.4, y: y + 5), 2.6)]
            let down = k < 11
            let order = down ? k : 21 - k
            let t = down ? order : bus.tracks - 1 - order
            guard t >= 0, t < bus.tracks else { continue }
            let lane = 922 + CGFloat(order) * 2.9
            let start = CGFloat.random(in: 560...840, using: &rng)
            guard bus.claim(start...lane, order: [t]) == t else { continue }
            let run = bus.path(t, start, lane - 3)
            let ty = run.last!.y
            gold.append(Trace(points: [P(x: 979, y: y), P(x: 971, y: y)], width: 1.8))
            top.append(Trace(points: run + [P(x: lane, y: ty + (down ? -3 : 3)),
                                            P(x: lane, y: y + (down ? 3 : -3)), P(x: lane + 3, y: y), P(x: 971, y: y)], width: 1.5))
            vias.append(run[0])
        }
    }

    /// Supply rails along every row, with a drop to each part's corner pins,
    /// and the heavy traces of the supply corner.
    mutating func rails() {
        func wide(_ pts: [(CGFloat, CGFloat)], _ w: CGFloat) {
            power.append(Trace(points: pts.map { P(x: $0.0, y: $0.1) }, width: w))
        }
        for row in rows {
            let half: CGFloat = 29.5
            let right: CGFloat = row.letter == "D" || row.letter == "C" ? 786 : 917
            wide([(14, row.y - half), (right, row.y - half)], 3.6)
            wide([(24, row.y + half), (right - 8, row.y + half)], 3.6)
            for part in row.parts where part.vertical {
                let p = part.pins
                wide([(p[1][0].x, p[1][0].y), (p[1][0].x, row.y - half)], 2)
                wide([(p[0].last!.x, p[0].last!.y), (p[0].last!.x, row.y + half)], 2)
            }
        }
        for (y, x) in [(98.5, 786), (214.5, 786), (335.5, 796)] as [(CGFloat, CGFloat)] {
            wide([(x - 2, y), (x + 8, y)], 4)
        }
        wide([(794, 66), (794, 335)], 5.5)                                  // the +5 V spine
        wide([(794, 335), (806, 335), (816, 325)], 4)
        wide([(985, 186.4), (962, 186.4), (944, 168.4), (944, 158)], 5)     // transformer leads
        wide([(985, 196.6), (956, 196.6), (922, 162.6), (922, 158)], 5)
        wide([(985, 206.8), (950, 206.8), (946, 233.6)], 5)
        wide([(985, 217), (962, 217), (962, 312), (944, 312), (944, 298)], 5)
        wide([(985, 227.2), (962, 227.2)], 5)
        wide([(985, 237.4), (972, 237.4), (962, 227.4)], 5)
        wide([(806, 233.6), (802, 233.6), (794, 225.6)], 4.5)
        wide([(803, 297.6), (794, 288.6)], 4.5)
        for (i, y) in [57.5, 95.5, 129.5].enumerated() as EnumeratedSequence<[CGFloat]> {
            wide([(832, y), (812 - CGFloat(i) * 3, y), (802, y + 10), (794, y + 10)], 3.6)
        }
        for k in 0..<6 { pads.append((P(x: 985, y: 186.4 + CGFloat(k) * 10.2), 4.2)) }
        for (x, y) in [(627.5, 48), (800.3, 48), (806.7, 233.6), (947.5, 233.6), (803.5, 297.6), (944.3, 297.6)] as [(CGFloat, CGFloat)] {
            pads.append((P(x: x, y: y), 6))
        }
    }

    mutating func holes() {
        for row in rows { for part in row.parts { for p in part.pins.flatMap({ $0 }) { pads.append((p, 2.7)) } } }
        // the free grid for a builder's own circuits
        for x in 0..<42 { for y in 0..<4 { pads.append((P(x: 272 + CGFloat(x) * 8, y: 24 + CGFloat(y) * 12), 2.1)) } }
        // video plug
        for i in 0..<4 { pads.append((P(x: 50 + CGFloat(i) * 11.4, y: 37), 3.6)) }
        // address jumpers: seven posts over the sixteen block holes
        for x in [426, 432.4, 461, 470.6, 480.2, 515.4, 521.8] as [CGFloat] { pads.append((P(x: x, y: 316), 2.3)) }
        for i in 0..<16 {
            pads.append((P(x: 426 + CGFloat(i) * 6.4, y: 329), 2.3))
            bottom.append(Trace(points: [P(x: 426 + CGFloat(i) * 6.4, y: 329), P(x: 426 + CGFloat(i) * 6.4, y: 345.6)], width: 1.4))
        }
        for r in passives {
            for p in leads(r) {
                pads.append((p, 2.1))
            }
            // the end nearer a rail is tied to it
            guard let row = rows.min(by: { abs($0.y - r.midY) < abs($1.y - r.midY) }), abs(row.y - r.midY) < 60 else { continue }
            let up = r.midY < row.y, end = leads(r).min { up ? $0.y < $1.y : $0.y > $1.y }!
            bottom.append(Trace(points: [end, P(x: end.x, y: row.y + (up ? -29.5 : 29.5))], width: 1.4))
        }
    }
}

/// Discrete parts that are not standing in a socket (the passives table lists
/// some socket outlines too).
private let passives: [CGRect] = BoardPassives.items.map(\.rect).filter { r in
    !rows.flatMap(\.parts).contains { $0.rect.insetBy(dx: -3, dy: -3).intersects(r) }
}

/// Parts of the optional 6800 circuit, as BoardView draws them.
private let option6800: [CGRect] =
    [(104.3, 31), (206.7, 31), (129.9, 55.4), (181.1, 55.7), (232.3, 55.7)].map { CGRect(x: $0.0, y: $0.1, width: 22.4, height: 11.5) }
    + [131.7, 182.9, 234.1].map { CGRect(x: $0, y: 48.4, width: 18.9, height: 5.5) }

private func leads(_ r: CGRect) -> [P] {
    r.width >= r.height ? [P(x: r.minX, y: r.midY), P(x: r.maxX, y: r.midY)]
                        : [P(x: r.midX, y: r.minY), P(x: r.midX, y: r.maxY)]
}

// MARK: Drawing

private func color(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
}

private func picture(_ url: URL, _ draw: (CGContext) -> Void) throws {
    let w = 2400, h = 1395, space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: CGFloat(w) / 1000, y: -CGFloat(h) / 582)
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    draw(ctx)
    let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    try png.write(to: url)
}

private func stroke(_ ctx: CGContext, _ traces: [Trace], _ c: NSColor, extra: CGFloat = 0) {
    ctx.setStrokeColor(c.cgColor)
    for t in traces { ctx.setLineWidth(t.width + extra); ctx.addLines(between: t.points); ctx.strokePath() }
}

private func dot(_ ctx: CGContext, _ p: P, _ d: CGFloat, _ c: NSColor) {
    ctx.setFillColor(c.cgColor)
    ctx.fillEllipse(in: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d))
}

private func text(_ s: String, _ at: P, _ size: CGFloat, _ c: NSColor, center: Bool = true, turned: Bool = false) {
    let font = NSFont(name: "Menlo-Bold", size: size)!
    let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: c])
    let box = str.size()
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.saveGState()
    ctx.translateBy(x: at.x, y: at.y)
    if turned { ctx.rotate(by: -.pi / 2) }
    str.draw(at: P(x: center ? -box.width / 2 : 0, y: -box.height / 2))
    ctx.restoreGState()
}

/// The supply corner's pour under the heat sink plate, and a ground band
/// around the board.
private func pours(_ ctx: CGContext, _ c: NSColor) {
    ctx.setFillColor(c.cgColor)
    ctx.fill(CGRect(x: 6, y: 6, width: 8, height: 570))
    ctx.fill(CGRect(x: 6, y: 6, width: 986, height: 6))
    ctx.fill(CGRect(x: 6, y: 570, width: 962, height: 6))
    let corner = CGMutablePath()
    corner.addLines(between: [P(x: 850, y: 6), P(x: 992, y: 6), P(x: 992, y: 172), P(x: 976, y: 172), P(x: 966, y: 146), P(x: 850, y: 146)])
    corner.closeSubpath()
    ctx.addPath(corner); ctx.fillPath()
}

@main
private struct DrawBoard {
    static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "ios/BoardArt", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var art = Art()
        art.route(); art.rails(); art.holes()

        let front = color(92, 124, 98), back = color(60, 87, 66), pad = color(166, 180, 166), hole = color(22, 33, 26)
        try picture(out.appendingPathComponent("board-copper.png")) { ctx in
            stroke(ctx, art.bottom, back)
            pours(ctx, front)
            stroke(ctx, art.power, front)
            stroke(ctx, art.top, front)
            stroke(ctx, art.gold, color(200, 160, 72))
            for v in art.vias { dot(ctx, v, 3.3, pad); dot(ctx, v, 1.4, hole) }
            for (p, r) in art.pads { dot(ctx, p, r * 2 - (r > 3 ? 0.6 : 0.8), pad); dot(ctx, p, r > 3 ? r * 0.8 : 2, hole) }
            for p in [P(x: 22, y: 22), P(x: 22, y: 560), P(x: 938, y: 560), P(x: 553.6, y: 322)] { dot(ctx, p, 9, hole) }
        }
        try picture(out.appendingPathComponent("board-power.png")) { stroke($0, art.power, color(232, 196, 116)) }
        try picture(out.appendingPathComponent("board-silk.png")) { ctx in
            let ink = color(255, 255, 255, 0.82), faint = color(255, 255, 255, 0.4)
            ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(0.7)
            for row in rows {
                text(row.letter, P(x: 64.5, y: row.y), 12, faint)
                for part in row.parts {
                    ctx.stroke(part.rect)
                    let notch = part.vertical ? P(x: part.rect.midX, y: part.rect.minY) : P(x: part.rect.minX, y: part.rect.midY)
                    ctx.addArc(center: notch, radius: 2, startAngle: part.vertical ? 0 : -.pi / 2,
                               endAngle: part.vertical ? .pi : .pi / 2, clockwise: false)
                    ctx.strokePath()
                    text(part.name, P(x: part.rect.midX, y: row.y + 35.6), part.name.count > 7 ? 4.6 : 5.6, ink)
                }
            }
            for r in passives + option6800 { ctx.setLineWidth(0.6); ctx.stroke(r.insetBy(dx: r.width > r.height ? 2.5 : 0, dy: r.width > r.height ? 0 : 2.5)) }
            for n in 1...18 { text("\(n)", P(x: col(Double(n)), y: 562), 8, faint) }
            text("6800 ONLY", P(x: 180, y: 23), 5.6, ink)
            ctx.setLineDash(phase: 0, lengths: [3, 2.4]); ctx.stroke(CGRect(x: 100, y: 27, width: 160, height: 42)); ctx.setLineDash(phase: 0, lengths: [])
            text("VIDEO", P(x: 67, y: 24), 5.6, ink)
            text("POWER", P(x: 968, y: 176), 5.6, ink)
            text("EXPANSION", P(x: 946.5, y: 425), 5.6, ink, turned: true)
            for (s, x) in zip(["Y", "Z", "R", "S", "T", "W", "X"], [426, 432.4, 461, 470.6, 480.2, 515.4, 521.8] as [CGFloat]) { text(s, P(x: x, y: 309.5), 5, ink) }
            for (i, s) in "FEDCBA9876543210".enumerated() { text(String(s), P(x: 426 + CGFloat(i) * 6.4, y: 335.5), 4.6, ink) }
            // the name, with a sun coming up beside it
            let sun = P(x: 41, y: 312)
            ctx.setLineWidth(1.4)
            ctx.addArc(center: sun, radius: 7, startAngle: .pi, endAngle: 0, clockwise: false); ctx.strokePath()
            for a in stride(from: CGFloat.pi, through: 2 * .pi, by: .pi / 6) {
                ctx.move(to: P(x: sun.x + cos(a) * 9.6, y: sun.y + sin(a) * 9.6))
                ctx.addLine(to: P(x: sun.x + cos(a) * 13.5, y: sun.y + sin(a) * 13.5)); ctx.strokePath()
            }
            ctx.move(to: P(x: 26, y: 313.5)); ctx.addLine(to: P(x: 56, y: 313.5)); ctx.strokePath()
            text("FIRST LIGHT", P(x: 63, y: 303), 13, ink, center: false)
            text("a tribute to 1976", P(x: 63.5, y: 314), 6.4, ink, center: false)
        }
    }
}
