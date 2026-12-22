import SwiftUI
import UIKit

extension View {
    /// The page's list melts into iOS's own soft blur under the clock (0.34.3, Nikola: no dark band).
    /// Named on purpose: with the iOS 27 SDK the automatic style can be the hard one.
    func softTopEdge() -> some View {
        scrollEdgeEffectStyle(.soft, for: .top)
    }
}

/// The scrolled header: the small title, with iOS's edge blur reaching down behind it and the glass
/// buttons. The blur itself is drawn by the page's scroll view, in its own colours.
struct TopBlur: UIViewRepresentable {
    let title: String
    /// The blur is on (the status bar's own always is).
    let isOn: Bool
    var titleOpacity: Double = 1
    var fontSize: CGFloat = PlaylistValues.Header.titleSize
    var weight: UIFont.Weight = .bold
    var centreY: CGFloat = PlaylistValues.Header.titleTop + PlaylistValues.Header.titleLineHeight / 2
    /// Space left of and right of the title (the glass buttons).
    var inset: CGFloat = 70
    /// Off: the page draws the title itself (the glass pill of an empty playlist).
    var showsTitle = true

    func makeUIView(context: Context) -> TopBlurView { TopBlurView() }

    func updateUIView(_ view: TopBlurView, context: Context) {
        view.label.text = title
        view.label.font = .systemFont(ofSize: fontSize, weight: weight)
        view.label.textColor = showsTitle ? UIColor(ArtistValues.Colours.text) : .clear
        view.label.alpha = titleOpacity
        view.label.isAccessibilityElement = showsTitle && titleOpacity >= 0.5
        view.centreY = centreY
        view.inset = inset
        view.isOn = isOn
        view.setNeedsLayout()
        view.connect()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TopBlurView, context: Context) -> CGSize? {
        CGSize(width: HomeValues.canvasWidth, height: PlaylistValues.Header.height)
    }
}

final class TopBlurView: UIView {
    let label = UILabel()
    var centreY: CGFloat = 0
    var inset: CGFloat = 0
    var isOn = false

    private let interaction = UIScrollEdgeElementContainerInteraction()

    init() {
        super.init(frame: .zero)
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.accessibilityTraits = .header
        addSubview(label)
        interaction.edge = .top
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Touches go to the page.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

    override func layoutSubviews() {
        super.layoutSubviews()
        // As tall as the glass buttons (44): the blur takes its shape from what is in this view.
        label.frame = CGRect(x: inset, y: centreY - 22, width: max(0, bounds.width - 2 * inset), height: 44)
        connect()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        connect()
        // The list may be laid out after this view.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            self?.connect()
        }
    }

    func connect() {
        guard isOn, window != nil else {
            if interaction.view != nil { removeInteraction(interaction) }
            return
        }
        if interaction.scrollView?.window == nil { interaction.scrollView = pageScrollView() }
        guard interaction.scrollView != nil, interaction.view == nil else { return }
        addInteraction(interaction)
    }

    /// The full-height list of this view's own page (not the horizontal rows in it, nor another page's).
    private func pageScrollView() -> UIScrollView? {
        var ancestor = superview
        while let view = ancestor {
            if let found = Self.tallScrollView(in: view) { return found }
            if view.next is UIViewController { return nil }
            ancestor = view.superview
        }
        return nil
    }

    private static func tallScrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.bounds.height >= HomeValues.canvasHeight / 2 { return scroll }
        for child in view.subviews {
            if let found = tallScrollView(in: child) { return found }
        }
        return nil
    }
}
