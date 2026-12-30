import SwiftUI
import UIKit

/// What the foldable hinge is doing, and where it is on screen.
///
/// Everything here is guarded by `#available(iOS 27.1, *)`: below that, or on a
/// device with no hinge, `posture` stays `.unavailable`, `hinge` stays nil, and
/// the root view lays out exactly as it did before.
///
/// APIs used (all iOS 27.1+, UIKit):
///   - `UIHingeInteraction` / `UIHinge` (`status`: closed, partiallyOpen,
///     fullyOpen; `angle`): the posture, pushed to us as it changes.
///   - `UIView.reservedRegions(kind:options:)`, `UIView.ReservedRegion` (`frame`,
///     `margins`, `isActive`) for `.division` and `.occlusion` kinds: the band
///     the hinge occupies. Its `frame` already includes the margins reserved
///     for interactive content, so nothing interactive may touch it.
@MainActor @Observable
final class FoldState {
    enum Posture: String {
        /// iOS < 27.1, or no hinge reported (a normal phone or tablet).
        case unavailable
        case closed, partiallyOpen, fullyOpen, unknown
    }
    var posture: Posture = .unavailable
    /// Hinge angle in radians, when the system reports one.
    var angle: Double = 0
    /// Active `.division` reserved regions (the hinge) in window coordinates.
    var divisions: [CGRect] = []
    /// Active `.occlusion` reserved regions (sensor cut-outs) in window coordinates.
    var occlusions: [CGRect] = []
    /// The probe's own bounds in window coordinates (a debug aid).
    var probeFrame: CGRect = .zero
    /// The window's safe-area insets as the system reports them (a debug aid).
    var windowInsets: UIEdgeInsets = .zero

    #if DEBUG
    /// Test hook (`--fake-fold tabletop|flat`, Debug builds only): pretends the
    /// posture and a hinge band across the middle of the window, so the layout
    /// can be exercised where the simulator cannot be folded. The real hinge
    /// API is ignored while this is set.
    var fake: Posture? = {
        guard let i = CommandLine.arguments.firstIndex(of: "--fake-fold"),
              i + 1 < CommandLine.arguments.count else { return nil }
        switch CommandLine.arguments[i + 1] {
        case "tabletop": return .partiallyOpen
        case "flat": return .fullyOpen
        default: return nil
        }
    }()
    #endif

    /// The hinge band to keep clear, in the coordinate space of `container`
    /// (a rect given in window coordinates), if the layout should split around
    /// one: half-open (tabletop), or flat with an active division region. The
    /// band is the union of the active `.division` regions, clipped to the
    /// container. (Occlusion regions are sensor cut-outs, not the hinge.)
    func hingeBand(in container: CGRect) -> CGRect? {
        var regions = divisions, posture = self.posture
        #if DEBUG
        if let fake {
            posture = fake
            let h: CGFloat = 56   // a plausible crease height
            regions = [CGRect(x: container.minX, y: container.midY - h / 2, width: container.width, height: h)]
        }
        #endif
        guard posture == .partiallyOpen || posture == .fullyOpen, let first = regions.first else { return nil }
        let union = regions.dropFirst().reduce(first) { $0.union($1) }
        let band = union.intersection(container)
        guard !band.isNull, !band.isEmpty else { return nil }
        return band.offsetBy(dx: -container.minX, dy: -container.minY)
    }

    func update(posture newPosture: Posture?, angle newAngle: Double?, divisions newDiv: [CGRect], occlusions newOcc: [CGRect], probeFrame frame: CGRect, windowInsets insets: UIEdgeInsets = .zero) {
        var keepPosture = false
        #if DEBUG
        keepPosture = fake != nil   // the fake owns posture and band; the rest stays real
        #endif
        if !keepPosture {
            if let newPosture, newPosture != posture { posture = newPosture }
            if let newAngle, abs(newAngle - angle) > 0.001 { angle = newAngle }
            if newDiv != divisions { divisions = newDiv }
        }
        if newOcc != occlusions { occlusions = newOcc }
        if frame != probeFrame { probeFrame = frame }
        if insets != windowInsets { windowInsets = insets }
    }
}

/// A full-window, invisible view that hosts the hinge interaction and queries
/// the reserved regions in its own (window-sized) coordinate space.
struct FoldProbe: UIViewRepresentable {
    let state: FoldState

    func makeUIView(context: Context) -> FoldProbeView {
        let v = FoldProbeView()
        v.state = state
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        return v
    }
    func updateUIView(_ uiView: FoldProbeView, context: Context) { uiView.state = state }
}

final class FoldProbeView: UIView {
    var state: FoldState?
    private var posture: FoldState.Posture?
    private var angle: Double?
    private var installed = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        installHingeInteraction()
        refresh()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        refresh()
    }

    private func installHingeInteraction() {
        guard !installed else { return }
        guard #available(iOS 27.1, *) else { return }
        installed = true
        addInteraction(UIHingeInteraction { [weak self] _, update in
            guard let self else { return }
            if let hinge = update.hinge {
                self.angle = Double(hinge.angle)
                switch hinge.status {
                case .closed: self.posture = .closed
                case .partiallyOpen: self.posture = .partiallyOpen
                case .fullyOpen: self.posture = .fullyOpen
                default: self.posture = .unknown
                }
            } else {
                // nil: this view's hierarchy gets no hinge updates (no fold).
                self.posture = .unavailable
                self.angle = 0
            }
            self.refresh()
        })
    }

    /// Active reserved regions of one kind, in window coordinates.
    @available(iOS 27.1, *)
    private func activeRegions(_ kind: UIView.ReservedRegion.Kind) -> [CGRect] {
        guard window != nil else { return [] }
        return reservedRegions(kind: kind).filter { $0.isActive && !$0.frame.isEmpty }
            .map { convert($0.frame, to: nil) }
    }

    private func refresh() {
        guard let state else { return }
        var division: [CGRect] = [], occlusion: [CGRect] = []
        if #available(iOS 27.1, *) {
            division = activeRegions(.division)
            occlusion = activeRegions(.occlusion)
        }
        let frame = window != nil ? convert(bounds, to: nil) : .zero
        let posture = self.posture, angle = self.angle, insets = window?.safeAreaInsets ?? .zero
        // never mutate observable state in the middle of a SwiftUI update pass
        DispatchQueue.main.async {
            state.update(posture: posture, angle: angle, divisions: division, occlusions: occlusion, probeFrame: frame, windowInsets: insets)
        }
    }
}
