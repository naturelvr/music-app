import SwiftUI
import UIKit

/// One entry of a text-only "..." popover (0.16.0): a simple list so items can be filled in
/// deliberately later. `action == nil` = visible but inert (the page logs "not built yet").
enum MenuEntry {
    case item(title: String, tall: Bool = false, action: (() -> Void)?)
    /// 1 pt line, margin 6 / 28, white 12% (PlaylistMenuNew board).
    case divider
}

/// The glass "..." popover shared by Liked songs and playlist pages (PlaylistMenu /
/// PlaylistMenuNew boards: width 250, radius 32, padding 12 0, items 18 pt, 46 high, 64 for a
/// two-line item, horizontal padding 28). Glass = `.glassEffect` as on every screen (approved),
/// with the board's 1 pt border and shadow.
/// Safety only (Nikola's answer 7): when the popover is taller than the space below its top on
/// the device, its content scrolls inside it instead of being clipped. On the iPhone 17 (874 pt)
/// the playlist menu (about 745 pt from y 62) fits and looks exactly like the board.
struct PopoverMenu: View {
    let entries: [MenuEntry]
    /// Called for an inert item (to log it), with its title.
    let onInert: (String) -> Void
    let onClose: () -> Void

    private typealias M = QueueValues.Menu
    static let dividerHeight: CGFloat = 1
    static let dividerMarginV: CGFloat = 6
    static let dividerMarginH: CGFloat = 28
    static let dividerColour = Color.white.opacity(0.12)
    /// Space kept under the popover when it has to scroll.
    static let bottomMargin: CGFloat = 16

    var body: some View {
        let screen = LayoutProbe.windowHeight > 0 ? LayoutProbe.windowHeight : HomeValues.canvasHeight
        let available = max(M.rowHeight * 3, screen - M.y - Self.bottomMargin)
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: M.width)
        .glassEffect(.regular, in: .rect(cornerRadius: M.radius))
        .overlay {
            RoundedRectangle(cornerRadius: M.radius)
                .strokeBorder(M.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(M.shadowOpacity), radius: M.shadowRadius, y: M.shadowY)
        // Limits only what the popover is offered; the glass hugs the chosen content.
        .frame(maxHeight: available, alignment: .top)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(entries.indices, id: \.self) { i in
                switch entries[i] {
                case .divider:
                    Self.dividerColour
                        .frame(height: Self.dividerHeight)
                        .padding(.vertical, Self.dividerMarginV)
                        .padding(.horizontal, Self.dividerMarginH)
                        .accessibilityHidden(true)
                case let .item(title, tall, action):
                    Button {
                        if let action { action() } else { onInert(title) }
                        onClose()
                    } label: {
                        Text(title)
                            .font(.system(size: M.textSize))
                            .lineSpacing(M.lineHeight - UIFont.systemFont(ofSize: M.textSize).lineHeight)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: tall ? M.tallRowHeight : M.rowHeight, alignment: .leading)
                            .padding(.horizontal, M.rowPaddingH)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, M.padding)
    }
}
