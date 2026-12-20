import SwiftUI
import UIKit

/// A panel over Now Playing that closes by pulling it down (0.14.3; Queue sheet and sleep timer).
///
/// All in UIKit, so nothing in SwiftUI re-lays out while the finger is down: a full-screen view with
/// a black scrim and the panel; the panel's SwiftUI content sits in a hosting controller and is moved
/// only by the panel view's transform. One UIPanGestureRecognizer drives it, measured in the
/// full-screen view (which never moves). The decisions (rubber band, scrim alpha, close or spring
/// back, when the list hands over) are `SheetDrag`'s pure functions.
///
/// Where a pull may start: anywhere outside a scroll view (handle, title, playing row, buttons, the
/// sleep timer's rows), up or down. On a scroll view only when it rests at its top and the finger
/// moves down; then the scroll view's own pan waits for ours to fail, so the two never run together.
/// `excluded` areas (the Queue's reorder handles) never start it.
struct DragSheet: UIViewControllerRepresentable {
    /// "Queue" / "Sleep timer", for the debug log.
    let name: String
    /// The panel's resting frame in Now Playing's canvas.
    let frame: CGRect
    /// Scrim alpha at rest (0...1).
    let scrim: Double
    /// Bump it to close with the animation (X button, a choice in the sleep timer).
    let closeRequest: Int
    /// Panel-space points where a pull must not start.
    let excluded: (CGPoint) -> Bool
    /// Called once the panel is fully off screen.
    let onClosed: () -> Void
    let content: AnyView
    /// 0.20.0 (Name & details): a new resting frame (the keyboard came up) slides there.
    var animatesFrame = false

    func makeUIViewController(context: Context) -> DragSheetController {
        DragSheetController(self)
    }

    func updateUIViewController(_ controller: DragSheetController, context: Context) {
        controller.update(self)
    }
}

@MainActor
final class DragSheetController: UIViewController, UIGestureRecognizerDelegate {
    private var rep: DragSheet
    private let scrimView = UIView()
    private let panel = UIView()
    private let hosting: UIHostingController<AnyView>
    private let pan = UIPanGestureRecognizer()
    private var animator: UIViewPropertyAnimator?
    private var opened = false
    private var closing = false
    private var lastCloseRequest: Int
    /// Panel offset when the finger went down (a pull can catch a moving panel).
    private var startOffset: CGFloat = 0

    init(_ rep: DragSheet) {
        self.rep = rep
        lastCloseRequest = rep.closeRequest
        hosting = UIHostingController(rootView: rep.content)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        scrimView.backgroundColor = .black
        scrimView.alpha = 0
        view.addSubview(scrimView)
        scrimView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(scrimTapped)))

        panel.backgroundColor = .clear
        view.addSubview(panel)
        hosting.view.backgroundColor = .clear
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.overrideUserInterfaceStyle = .dark
        addChild(hosting)
        panel.addSubview(hosting.view)
        hosting.didMove(toParent: self)

        pan.addTarget(self, action: #selector(handlePan(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        panel.addGestureRecognizer(pan)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrimView.frame = view.bounds
        if !closing { placePanel() }
        guard !opened, view.bounds.height > 0 else { return }
        opened = true
        // Open: from below the screen to rest, the scrim fading in.
        panel.transform = CGAffineTransform(translationX: 0, y: offscreenOffset)
        DispatchQueue.main.async { [weak self] in self?.animateOpen() }
    }

    func update(_ rep: DragSheet) {
        let oldFrame = self.rep.frame
        self.rep = rep
        hosting.rootView = rep.content
        // A choice in the sleep timer changes its height while it closes: keep the frame then.
        if isViewLoaded && !closing {
            if rep.animatesFrame && opened && oldFrame != rep.frame && !panelMoving {
                UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                    self.placePanel()
                    self.panel.layoutIfNeeded()
                }
            } else {
                placePanel()
            }
        }
        // A new scrim value from the debug screen, only while the panel rests.
        if opened && !panelMoving && !closing { scrimView.alpha = rep.scrim }
        if rep.closeRequest != lastCloseRequest {
            lastCloseRequest = rep.closeRequest
            close(velocity: 0)
        }
    }

    // MARK: Geometry

    private var height: CGFloat { rep.frame.height }
    private var offset: CGFloat { panel.transform.ty }
    /// From rest to fully below the screen.
    private var offscreenOffset: CGFloat { max(view.bounds.height - rep.frame.minY, height) }
    private var panelMoving: Bool { animator?.isRunning == true || pan.state == .began || pan.state == .changed }

    /// Rest frame via bounds and center, so a transform in flight is kept.
    private func placePanel() {
        let size = rep.frame.size
        if panel.bounds.size != size { panel.bounds = CGRect(origin: .zero, size: size) }
        let center = CGPoint(x: rep.frame.midX, y: rep.frame.midY)
        if panel.center != center { panel.center = center }
        if hosting.view.frame != panel.bounds { hosting.view.frame = panel.bounds }
    }

    private func setOffset(_ y: CGFloat) {
        panel.transform = CGAffineTransform(translationX: 0, y: y)
        scrimView.alpha = SheetDrag.scrimAlpha(configured: rep.scrim, offset: y, height: height)
    }

    // MARK: Animations

    private func animateOpen() {
        let a = UIViewPropertyAnimator(duration: SheetDrag.openDuration, dampingRatio: SheetDrag.springDamping) {
            self.panel.transform = .identity
            self.scrimView.alpha = self.rep.scrim
        }
        run(a)
    }

    /// Back to rest from the current position and velocity (critically damped).
    private func springBack(velocity: CGFloat) {
        let rel = SheetDrag.relativeVelocity(velocity, from: offset, to: 0)
        let a = UIViewPropertyAnimator(duration: SheetDrag.springDuration, timingParameters: spring(rel))
        a.addAnimations { self.setOffset(0) }
        run(a)
    }

    /// Off the screen from the current position and velocity, then `onClosed`.
    private func close(velocity: CGFloat) {
        guard !closing else { return }
        closing = true
        captureInFlightOffset()
        let target = offscreenOffset
        let rel = SheetDrag.relativeVelocity(max(velocity, 0), from: offset, to: target)
        let a = UIViewPropertyAnimator(duration: SheetDrag.springDuration, timingParameters: spring(rel))
        a.addAnimations {
            self.panel.transform = CGAffineTransform(translationX: 0, y: target)
            self.scrimView.alpha = 0
        }
        a.addCompletion { [weak self] _ in self?.rep.onClosed() }
        view.isUserInteractionEnabled = false
        run(a)
    }

    private func spring(_ relativeVelocity: Double) -> UISpringTimingParameters {
        UISpringTimingParameters(dampingRatio: SheetDrag.springDamping,
                                 initialVelocity: CGVector(dx: 0, dy: relativeVelocity))
    }

    private func run(_ a: UIViewPropertyAnimator) {
        animator = a
        a.startAnimation()
    }

    /// Stop a running animation where it is on screen.
    private func captureInFlightOffset() {
        guard let a = animator, a.isRunning else { return }
        let ty = panel.layer.presentation()?.affineTransform().ty ?? offset
        let alpha = scrimView.layer.presentation()?.opacity
        a.stopAnimation(true)
        panel.transform = CGAffineTransform(translationX: 0, y: ty)
        if let alpha { scrimView.alpha = CGFloat(alpha) }
        animator = nil
    }

    // MARK: Gestures

    @objc private func scrimTapped() {
        close(velocity: 0)
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: view).y
        let v = g.velocity(in: view).y
        switch g.state {
        case .began:
            // Count from here, so the panel does not jump by the pan's start distance.
            g.setTranslation(.zero, in: view)
            captureInFlightOffset()
            startOffset = max(offset, 0)
            SheetDragLog.shared.record(rep.name, "began", 0, v)
        case .changed:
            setOffset(SheetDrag.offset(forTranslation: startOffset + t))
            SheetDragLog.shared.record(rep.name, "changed", t, v)
        case .ended:
            let decision = SheetDrag.decision(offset: offset, velocity: v, height: height)
            SheetDragLog.shared.record(rep.name, "ended", t, v, decision.rawValue)
            if decision == .close { close(velocity: v) } else { springBack(velocity: v) }
        case .cancelled, .failed:
            SheetDragLog.shared.record(rep.name, "cancelled", t, v, SheetDrag.Decision.springBack.rawValue)
            springBack(velocity: 0)
        default:
            break
        }
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === pan, !closing else { return false }
        let point = pan.location(in: panel)
        let v = pan.velocity(in: view)
        if rep.excluded(point) { return false }
        if let list = scrollView(at: point) {
            return SheetDrag.listAllowsDrag(contentOffsetY: list.contentOffset.y,
                                            topInset: list.adjustedContentInset.top,
                                            listMoving: list.isDragging || list.isDecelerating,
                                            velocityX: v.x, velocityY: v.y)
        }
        return SheetDrag.headerAllowsDrag(velocityX: v.x, velocityY: v.y)
    }

    /// A scroll view inside the panel must wait until our pull has failed.
    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard g === pan, let scroll = other.view as? UIScrollView else { return false }
        return other === scroll.panGestureRecognizer && scroll.isDescendant(of: panel)
    }

    private func scrollView(at point: CGPoint) -> UIScrollView? {
        var view = panel.hitTest(point, with: nil)
        while let current = view, current !== panel {
            if let scroll = current as? UIScrollView, scroll.isScrollEnabled { return scroll }
            view = current.superview
        }
        return nil
    }
}

/// Debug screen "Sheet drag log": the last 60 pull events, newest first.
@MainActor
@Observable
final class SheetDragLog {
    static let shared = SheetDragLog()
    static let capacity = 60

    private(set) var lines: [String] = []
    @ObservationIgnored private var beganAt: Date?
    @ObservationIgnored private let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    func record(_ panel: String, _ state: String, _ translation: CGFloat, _ velocity: CGFloat, _ decision: String = "") {
        let now = Date()
        if state == "began" { beganAt = now }
        let ms = Int((now.timeIntervalSince(beganAt ?? now) * 1000).rounded())
        let when = state == "began" ? clock.string(from: now) : "+\(ms) ms"
        var line = "\(when) \(panel) \(state) y \(String(format: "%.1f", translation)) vy \(String(format: "%.0f", velocity))"
        if !decision.isEmpty { line += " -> \(decision)" }
        lines.insert(line, at: 0)
        if lines.count > Self.capacity { lines.removeLast(lines.count - Self.capacity) }
    }
}
