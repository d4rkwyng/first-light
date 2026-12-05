import SwiftUI

// The monitor on the bench: the tube, its switch-off collapse, and the Sanyo
// cabinet with working knobs. Shared by the Mac app and the iOS app: pure
// SwiftUI, no AppKit or UIKit.

/// The tube: keeps identical layout in every state — the picture, the
/// off-glass, and state messages are all overlays on one fixed frame.
struct TubeView: View {
    let controller: MachineController

    var body: some View {
        let message: String? = {
            if !controller.monitorOn { return "" }
            if !controller.connected.contains(.display) { return "NO MONITOR CONNECTED" }
            if !controller.powered { return "NO POWER" }
            if !controller.placed.contains(.video) { return "NO VIDEO SIGNAL" }
            return nil
        }()
        TerminalView(controller: controller)
            .opacity(message == nil ? 1 : 0)
            .overlay {
                if let message {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(red: 0.04, green: 0.05, blue: 0.04))
                        Text(message)
                            .font(.system(size: 11, weight: .semibold,
                                          design: .monospaced))
                            .foregroundStyle(.white.opacity(0.25))
                    }
                    .padding(8)
                }
            }
            .overlay { CollapseFlash(controller: controller) }
            .overlay(alignment: .topLeading) {
                if controller.turboFactor > 1 {
                    Text("TURBO ×\(controller.turboFactor)")
                        .font(.system(size: 8, weight: .heavy,
                                      design: .monospaced))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.black.opacity(0.6)))
                        .padding(10)
                }
            }
            .onTapGesture(count: 2) {
                controller.fullScreenDisplay.toggle()
            }
    }
}

/// The CRT switch-off: picture collapses to a bright line, then a dot.
struct CollapseFlash: View {
    let controller: MachineController

    var body: some View {
        if let off = controller.monitorOffFrame,
           controller.frame - off < 28 {
            let t = Double(controller.frame - off) / 28
            Canvas { ctx, size in
                let width = size.width * (1 - t * 0.92)
                let line = CGRect(x: (size.width - width) / 2,
                                  y: size.height / 2 - 1.2,
                                  width: width, height: 2.4)
                ctx.fill(Path(roundedRect: line, cornerRadius: 1.2),
                         with: .color(.white.opacity(0.95 * (1 - t * 0.6))))
                if t > 0.7 {
                    let r = 3.0 * (1 - t)
                    ctx.fill(Path(ellipseIn: CGRect(x: size.width/2 - r,
                                                    y: size.height/2 - r,
                                                    width: r*2, height: r*2)),
                             with: .color(.white.opacity(1 - t)))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Where the Sanyo's front-panel controls sit.
enum MonitorPanel: Equatable, Sendable {
    /// The Mac layout: a 66 pt column of knobs right of the tube.
    case side
    /// A compact strip of knobs under the tube, for narrow windows (a phone
    /// in portrait), where a side column would eat a fifth of the tube.
    case bottom
}

/// The detached screen, dressed as the era's monitor of choice — a
/// Sanyo VM-4209: dark steel cabinet, molded face around the tube, and
/// front-panel knobs that actually work.
///
/// `MonitorView(controller:)` is the Mac's monitor, drawn exactly as before.
/// iOS also passes a `panel` (see `MonitorView.fit`) and a `tubeDecoration`,
/// a modifier applied to the tube alone (its hardware-key capture layer).
struct MonitorView<TubeDecoration: ViewModifier>: View {
    @Bindable var controller: MachineController
    var panel: MonitorPanel = .side
    var tubeDecoration: TubeDecoration

    init(controller: MachineController, panel: MonitorPanel = .side,
         tubeDecoration: TubeDecoration) {
        self.controller = controller
        self.panel = panel
        self.tubeDecoration = tubeDecoration
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color(red: 0.25, green: 0.25, blue: 0.26),
                                              Color(red: 0.12, green: 0.12, blue: 0.13)],
                                     startPoint: .top, endPoint: .bottom))
            switch panel {
            case .side:
                HStack(spacing: 10) {
                    face(inset: 14)
                    sideColumn
                        .frame(width: 66)
                }
                .padding(14)
            case .bottom:
                VStack(spacing: Self.bottomSpacing) {
                    face(inset: Self.bottomInset)
                    bottomStrip
                        .frame(height: Self.bottomStripHeight)
                }
                .padding(Self.bottomPadding)
            }
        }
    }

    /// Molded face: recessed panel around the tube
    private func face(inset: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(red: 0.07, green: 0.07, blue: 0.08))
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(white: 0.30), lineWidth: 1.5)
            TubeView(controller: controller)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .modifier(tubeDecoration)
                .padding(inset)
        }
    }

    /// The Mac's knob column, right of the tube.
    private var sideColumn: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 8)
            KnobView(label: "BRIGHT", value: $controller.crtBrightness)
            KnobView(label: "CONTR", value: $controller.crtContrast)
            KnobView(label: "V-HOLD", value: $controller.vHold)
            Spacer(minLength: 4)
            powerSwitch
            powerLED
            Text("SANYO")
                .font(.system(size: 10, weight: .bold))
                .kerning(2)
                .foregroundStyle(.white.opacity(0.5))
            Text("VM-4209")
                .font(.system(size: 7, design: .monospaced))
                .foregroundStyle(.white.opacity(0.35))
                .padding(.bottom, 10)
        }
    }

    /// The same controls as one strip under the tube: badge left, knobs,
    /// switch and LED right. When the monitor is too narrow for all of it
    /// (a phone with the tour card up), the badge goes and the spacing
    /// tightens, rather than the badge wrapping or the knob labels
    /// truncating. iOS only: the Mac always uses the side column.
    private var bottomStrip: some View {
        ViewThatFits(in: .horizontal) {
            bottomStripRow(badge: true, spacing: 14)
            bottomStripRow(badge: false, spacing: 8)
        }
    }

    private func bottomStripRow(badge: Bool, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            if badge {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SANYO")
                        .font(.system(size: 10, weight: .bold))
                        .kerning(2)
                        .foregroundStyle(.white.opacity(0.5))
                    Text("VM-4209")
                        .font(.system(size: 7, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .fixedSize()
                .padding(.leading, 8)
            }
            Spacer(minLength: 0)
            KnobView(label: "BRIGHT", value: $controller.crtBrightness)
            KnobView(label: "CONTR", value: $controller.crtContrast)
            KnobView(label: "V-HOLD", value: $controller.vHold)
            powerSwitch
            powerLED
                .padding(.trailing, 8)
        }
    }

    private var powerSwitch: some View {
        Button {
            controller.monitorOn.toggle()
            controller.sound.connectorSnap()
        } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(white: 0.2))
                .frame(width: 18, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .fill(controller.monitorOn
                              ? Color(white: 0.65) : Color(white: 0.35))
                        .frame(width: 12, height: 10)
                        .offset(y: controller.monitorOn ? -6 : 6)
                )
        }
        .buttonStyle(.plain)
        .help("Monitor power")
    }

    private var powerLED: some View {
        Circle()
            .fill(controller.monitorOn && controller.connected.contains(.display)
                  ? Color.red : Color(white: 0.2))
            .frame(width: 7, height: 7)
            .shadow(color: .red.opacity(
                controller.monitorOn && controller.connected.contains(.display)
                ? 0.8 : 0), radius: 4)
    }

    // Bottom-strip metrics (the side layout keeps the Mac's literals above).
    private static var bottomPadding: CGFloat { MonitorFit.bottomPadding }
    private static var bottomInset: CGFloat { MonitorFit.bottomInset }
    private static var bottomSpacing: CGFloat { MonitorFit.bottomSpacing }
    private static var bottomStripHeight: CGFloat { MonitorFit.bottomStripHeight }
}

extension MonitorView where TubeDecoration == EmptyModifier {
    /// The Mac monitor: side knob column, undecorated tube.
    init(controller: MachineController, panel: MonitorPanel = .side) {
        self.init(controller: controller, panel: panel, tubeDecoration: EmptyModifier())
    }
}

/// The largest monitor of each layout that fits a box, for windows that size
/// the monitor themselves (iOS). The tube is TerminalView's 280:216 picture
/// plus its 8 pt padding; everything else is fixed chrome, so height is
/// linear in width: h = (w - chromeW) / aspect + chromeH.
enum MonitorFit {
    static let pictureAspect: CGFloat = 40.0 * 7.0 / (24.0 * 9.0)
    /// The side knob column needs this much height to lay out without
    /// squeezing (three knobs, the switch, LED and badge).
    static let sideMinHeight: CGFloat = 350
    // The bottom strip layout's padding, face inset, spacing and strip height.
    static let bottomPadding: CGFloat = 10
    static let bottomInset: CGFloat = 10
    static let bottomSpacing: CGFloat = 6
    static let bottomStripHeight: CGFloat = 50

    /// (chromeW, chromeH) for a layout.
    static func chrome(_ panel: MonitorPanel) -> (w: CGFloat, h: CGFloat) {
        switch panel {
        case .side:
            // 14 padding x2, 10 spacing, 66 column, 14 face inset x2, 8 tube padding x2
            return (28 + 10 + 66 + 28 + 16, 28 + 28 + 16)
        case .bottom:
            return (2 * bottomPadding + 2 * bottomInset + 16,
                    2 * bottomPadding + 2 * bottomInset + 16 + bottomSpacing + bottomStripHeight)
        }
    }

    static func size(_ panel: MonitorPanel, in box: CGSize) -> CGSize {
        let c = chrome(panel)
        let w = max(0, min(box.width, (box.height - c.h) * pictureAspect + c.w))
        return CGSize(width: w, height: max(0, (w - c.w) / pictureAspect + c.h))
    }

    /// The layout for `box`, and its size: the Mac's side column when it has
    /// the height it needs and costs the picture no more than a fifth of its
    /// width (an iPad), else the bottom strip (a phone).
    static func best(in box: CGSize) -> (panel: MonitorPanel, size: CGSize) {
        let side = size(.side, in: box), bottom = size(.bottom, in: box)
        let sidePicture = side.width - chrome(.side).w
        let bottomPicture = bottom.width - chrome(.bottom).w
        if side.height >= sideMinHeight && sidePicture >= 0.8 * bottomPicture {
            return (.side, side)
        }
        return (.bottom, bottom)
    }
}


/// The monitor's front-panel controls — knobs plus the power switch.
/// Shared by the attached CRT panel (compact) and the Monitor window.
struct MonitorControls: View {
    @Bindable var controller: MachineController
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 16 : 12) {
            KnobView(label: "BRIGHT", value: $controller.crtBrightness)
            KnobView(label: "CONTR", value: $controller.crtContrast)
            KnobView(label: "V-HOLD", value: $controller.vHold)
            VStack(spacing: 4) {
                Button {
                    controller.monitorOn.toggle()
                    controller.sound.connectorSnap()
                } label: {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(white: 0.2))
                        .frame(width: 18, height: 26)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2)
                                .fill(controller.monitorOn
                                      ? Color(white: 0.65) : Color(white: 0.35))
                                .frame(width: 12, height: 10)
                                .offset(y: controller.monitorOn ? -6 : 6)
                        )
                }
                .buttonStyle(.plain)
                .help("Monitor power")
                Text("POWER")
                    .font(.system(size: 7, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Circle()
                .fill(monitorLit ? Color.red : Color(white: 0.2))
                .frame(width: 7, height: 7)
                .shadow(color: .red.opacity(monitorLit ? 0.8 : 0), radius: 4)
        }
        .scaleEffect(compact ? 0.85 : 1)
    }

    private var monitorLit: Bool {
        controller.monitorOn && controller.connected.contains(.display)
    }
}

/// A front-panel knob: drag up/down to turn it.
struct KnobView: View {
    let label: String
    @Binding var value: Double
    @ViewState private var dragBase: Double?

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.38),
                                                  Color(white: 0.14)],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                Circle()
                    .strokeBorder(Color(white: 0.45), lineWidth: 1)
                Rectangle()
                    .fill(Color(white: 0.8))
                    .frame(width: 2.4, height: 10)
                    .offset(y: -8)
                    .rotationEffect(.degrees(value * 135))
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { drag in
                        let base = dragBase ?? value
                        dragBase = base
                        value = max(-1, min(1, base - Double(drag.translation.height) / 70))
                    }
                    .onEnded { _ in dragBase = nil }
            )
            .onTapGesture(count: 2) { value = 0 } // snap back to center
            Text(label)
                .font(.system(size: 7, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
        }
        .help("Drag to turn; double-click to center")
        .accessibilityLabel("\(label) monitor knob")
        .accessibilityValue(String(format: "%.0f%%", (value + 1) * 50))
    }
}
