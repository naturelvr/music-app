import SwiftUI
import UIKit

/// The find bar (0.16.0): one design for every list page (Liked songs, playlist pages, the Add
/// sheet's Find, later Library).
///
/// Why it cannot jump: the bar is NOT part of the scroll content. It is an overlay above the
/// ScrollView; the content only keeps an empty gap where the bar rests. Its position and collapse
/// come from `ScrollCollapse.bar` (a pure function of the scroll offset), nothing inserts, removes
/// or shifts content, there is no `scrollTo`, and the page ignores the keyboard safe area. So
/// focusing the field gives the ScrollView nothing to scroll into view and the keyboard nothing
/// to push.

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

    /// Minimum height of the scroll content while pinned (nil = none).
    func minimumContentHeight(screenHeight: CGFloat) -> CGFloat? {
        pinOffset.map { CGFloat(ScrollCollapse.pinnedMinimumContentHeight(offsetAtPin: Double($0),
                                                                           screenHeight: Double(screenHeight))) }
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
            Magnifier()
                .stroke(F.icon, style: StrokeStyle(lineWidth: F.iconStroke * F.iconSize / 24, lineCap: .round))
                .frame(width: F.iconSize, height: F.iconSize)
                .accessibilityHidden(true)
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

/// Places and collapses the bar from `ScrollCollapse.bar`. Animatable in the pin blend only, so
/// the 0.2 s unpin fade is an animation of the function's input, never of layout.
struct CollapsingFindBar: ViewModifier, Animatable {
    let restingTop: CGFloat
    let offset: CGFloat
    var pinBlend: Double

    nonisolated var animatableData: Double {
        get { pinBlend }
        set { pinBlend = newValue }
    }

    func body(content: Content) -> some View {
        let bar = ScrollCollapse.bar(restingTop: Double(restingTop), offset: Double(offset), pinned: pinBlend)
        return content
            .scaleEffect(x: 1, y: CGFloat(bar.scaleY), anchor: .top)
            .opacity(bar.opacity)
            .offset(x: MyPlaylistValues.FindBar.x, y: CGFloat(bar.y))
            .allowsHitTesting(bar.hitTesting)
            .accessibilityHidden(!bar.hitTesting)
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
    let offset: CGFloat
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
                        state.pinOffset = offset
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
                              screen, event, pageY, state.measuredY, offset, keyboardHeight, pinned ? "yes" : "no")
            metrics.recordFindBar(line)
        }
    }
}

/// Magnifier in a 24 box: circle (10.5, 10.5) r 6.5, line (15.5, 15.5)-(21, 21).
struct Magnifier: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        p.addEllipse(in: CGRect(x: rect.minX + 4 * s, y: rect.minY + 4 * s, width: 13 * s, height: 13 * s))
        p.move(to: CGPoint(x: rect.minX + 15.5 * s, y: rect.minY + 15.5 * s))
        p.addLine(to: CGPoint(x: rect.minX + 21 * s, y: rect.minY + 21 * s))
        return p
    }
}
