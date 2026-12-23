import SwiftUI
import UIKit

/// The find bar (0.16.0): one design for every list page (Liked songs, playlist pages, the Add
/// sheet's Find, later Library).
///
/// Why it cannot jump: the bar is NOT part of the scroll content. It is an overlay above the
/// ScrollView. Its visibility comes from `ScrollCollapse.bar` (a pure function of the scroll
/// offset), nothing inserts, removes or shifts content, there is no `scrollTo` on focus changes,
/// and the page ignores the keyboard safe area. So focusing the field gives the ScrollView nothing
/// to scroll into view and the keyboard nothing to push.
///
/// 0.16.1 (Nikola, 20 Dec): hidden at rest, revealed by pulling down from the top. The scroll
/// content starts with an empty zone `reveal` points tall; the page opens scrolled past it
/// (`ScrollPosition(point:)` at y = reveal), and `RevealSnap` settles a released pull either revealed (zone
/// fully shown) or hidden. Page offset = raw scroll offset - reveal.

/// Where a list page is scrolled to. Kept out of the page's own state (0.42.0): only the parts that move
/// with the scroll read it, so the rows aren't sorted and made again on every step.
@MainActor
@Observable
final class PageScroll {
    /// The page offset: 0 at rest, negative while pulled down.
    var offset: CGFloat = 0
    /// The raw scroll offset, the find bar's zone included.
    @ObservationIgnored var raw: CGFloat = 0
}

/// Per-page state of the bar. `pinOffset` is the scroll offset when the pin started (the content
/// keeps a minimum height from it, so filtering can never clamp the offset).
struct FindState {
    var query = ""
    /// 0 = normal collapse, 1 = pinned. Set to 1 at once when the pin starts; animated to 0 over
    /// 0.2 s when it ends (the only animation in the scroll/collapse code).
    var pinBlend: Double = 0
    var pinOffset: CGFloat?
    /// The bar's measured top on screen (debug line).
    var measuredY: CGFloat = 0

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Minimum height of the scroll content (page offsets; `ScrollCollapse.minimumContentHeight`).
    func minimumContentHeight(reveal: CGFloat, screenHeight: CGFloat) -> CGFloat {
        CGFloat(ScrollCollapse.minimumContentHeight(reveal: Double(reveal), screenHeight: Double(screenHeight),
                                                    offsetAtPin: pinOffset.map(Double.init)))
    }
}

/// The bar itself: 370 x 35, radius 18, white 10% fill, 1 pt white 14% border, magnifier 16, 14 pt.
struct FindField: View {
    let placeholder: String
    @Binding var query: String
    var focused: FocusState<Bool>.Binding
    var onMeasure: ((CGFloat) -> Void)? = nil

    private typealias F = MyPlaylistValues.FindBar

    var body: some View {
        HStack(spacing: F.gap) {
            FindIcon()
                .foregroundStyle(F.icon)
            TextField(placeholder, text: $query, prompt: Text(placeholder).foregroundStyle(F.placeholder))
                .font(.system(size: F.textSize))
                .foregroundStyle(F.typed)
                .frame(maxHeight: .infinity)
                .focused(focused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .tint(AppAccent.color)
        }
        .padding(.leading, F.paddingLeft)
        .padding(.trailing, F.paddingLeft)
        .frame(width: F.width, height: F.height)
        .background(F.fill, in: .rect(cornerRadius: F.radius))
        .overlay {
            RoundedRectangle(cornerRadius: F.radius)
                .strokeBorder(F.border, lineWidth: F.borderWidth)
                .allowsHitTesting(false)
        }
        .contentShape(.rect(cornerRadius: F.radius))
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { onMeasure?($0) }
    }
}

/// In the rows' place when Find matches nothing (0.34.1).
struct FindNoResults: View {
    private typealias M = SearchValues.Message

    var body: some View {
        Text(SearchStrings.noResultsAll)
            .font(.system(size: M.fontSize))
            .foregroundStyle(HomeValues.Colours.textSecondary)
            .padding(.horizontal, M.sidePadding)
            .padding(.top, M.marginTop)
    }
}

/// Places and shows / hides the bar from `ScrollCollapse.bar`. Animatable in the pin blend only,
/// so the 0.2 s unpin fade is an animation of the function's input, never of layout.
struct CollapsingFindBar: ViewModifier, Animatable {
    let reveal: CGFloat
    let scroll: PageScroll
    var pinBlend: Double

    nonisolated var animatableData: Double {
        get { pinBlend }
        set { pinBlend = newValue }
    }

    func body(content: Content) -> some View {
        let bar = ScrollCollapse.bar(reveal: Double(reveal), offset: Double(scroll.offset), pinned: pinBlend)
        return content
            .scaleEffect(x: 1, y: CGFloat(bar.scaleY), anchor: .top)
            .opacity(bar.opacity)
            .offset(x: MyPlaylistValues.FindBar.x, y: CGFloat(bar.y))
            .allowsHitTesting(bar.hitTesting)
            .accessibilityHidden(!bar.hitTesting)
    }
}

/// Where the current scroll gesture started (page offset), for `RevealSnap`. A plain reference
/// so the snap behaviour (a value type SwiftUI copies) reads what the page wrote at the gesture's
/// start. Only touched on the main thread.
final class RevealGesture: @unchecked Sendable {
    var start: Double = 0
}

/// Settles a released scroll with `ScrollCollapse.settleTarget`: a pull from the top ends revealed
/// or hidden, never in between; a fling from the list stops at the top. Raw offsets here (the zone
/// is the first `reveal` points of the content).
struct RevealSnap: ScrollTargetBehavior {
    let reveal: CGFloat
    let gesture: RevealGesture

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard reveal > 0 else { return }
        let proposed = Double(target.rect.minY - reveal)
        let settled = ScrollCollapse.settleTarget(proposed: proposed, gestureStart: gesture.start,
                                                  reveal: Double(reveal))
        if settled != proposed { target.rect.origin.y = CGFloat(settled) + reveal }
    }
}

/// Pin rules and the debug line, applied to the page root.
/// - Pinned while the field is focused or the query is not empty: the bar never collapses and the
///   content keeps a minimum height (see `FindState`).
/// - Debug (Nikola's approval): on focus on/off and keyboard open/close, one line in the debug
///   screen's "Find bar" section: page y, bar y, offset, keyboard height.
struct FindPinning: ViewModifier {
    let screen: String
    let focused: Bool
    let scroll: PageScroll
    @Binding var state: FindState
    let metrics: Metrics

    @State private var pageY: CGFloat = 0
    @State private var keyboardHeight: CGFloat = 0

    private var pinned: Bool { focused || !state.query.isEmpty }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { pageY = $0 }
            .onChange(of: pinned) { _, now in
                if now {
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) {
                        state.pinOffset = scroll.offset
                        state.pinBlend = 1
                    }
                } else {
                    state.pinOffset = nil
                    withAnimation(.easeOut(duration: MyPlaylistValues.FindBar.unpinFade)) { state.pinBlend = 0 }
                }
            }
            .onChange(of: focused) { _, now in log(now ? "focus on" : "focus off") }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                    keyboardHeight = max(0, HomeValues.canvasHeight - frame.minY)
                }
                log("keyboard open")
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardHeight = 0
                log("keyboard close")
            }
    }

    /// Written one main-loop turn later so page and bar belong to the same layout pass.
    private func log(_ event: String) {
        Task { @MainActor in
            await Task.yield()
            let line = String(format: "%@: %@ | page y %.1f | bar y %.1f | offset %.1f | keyboard h %.1f | pinned %@",
                              screen, event, pageY, state.measuredY, scroll.offset, keyboardHeight, pinned ? "yes" : "no")
            metrics.recordFindBar(line)
        }
    }
}

/// Apple's magnifier in a field, in its 16 pt place (0.40.0).
struct FindIcon: View {
    private typealias F = MyPlaylistValues.FindBar

    var body: some View {
        SymbolIcon(name: AppSymbol.search, width: F.iconSize, weight: F.iconWeight)
            .frame(width: F.iconSize, height: F.iconSize)
    }
}
