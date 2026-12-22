import SwiftUI
import UIKit

/// One menu row: text and icon. The icons are white, not the app's accent; `accent` keeps the accent
/// colour. iOS draws only the text of `.destructive` red, its icon takes the accent: that icon is
/// red here. (iOS ignores `foregroundStyle` in menus, so the symbol itself is coloured.)
struct MenuActionButton: View {
    let title: String
    let symbol: String
    var role: ButtonRole? = nil
    var accent = false
    let action: () -> Void

    private var iconColour: UIColor? {
        // The app is always dark.
        if role == .destructive { return .systemRed.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)) }
        return accent ? AppAccent.uiColor : nil
    }

    var body: some View {
        if role == .destructive {
            button
        } else {
            button.tint(.white)
        }
    }

    private var button: some View {
        Button(role: role, action: action) {
            Label {
                Text(title)
            } icon: {
                if let iconColour, let image = UIImage(systemName: symbol) {
                    Image(uiImage: image.withTintColor(iconColour, renderingMode: .alwaysOriginal))
                } else {
                    Image(systemName: symbol)
                }
            }
        }
    }
}

/// A 44 pt glass circle that opens an iOS menu. The glass is on the menu, not in its label, and
/// interactive: inside the label it flickers when the menu closes.
struct GlassMenuButton<Icon: View, Content: View>: View {
    var label = PlaylistStrings.more
    @ViewBuilder let content: () -> Content
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        Menu(content: content) {
            icon()
                .frame(width: QueueValues.Menu.buttonSize, height: QueueValues.Menu.buttonSize)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }
}

/// The page's "...": glass circle at (342, 62).
struct PageMoreButton<Content: View>: View {
    @ViewBuilder let content: () -> Content
    private typealias M = QueueValues.Menu

    var body: some View {
        GlassMenuButton(content: content) {
            Image(NowPlayingValues.Icon.more)
                .renderingMode(.template)
                .resizable()
                .frame(width: M.iconSize, height: M.iconSize)
                .foregroundStyle(ArtistValues.Colours.text)
        }
        .offset(x: M.buttonX, y: M.buttonY)
    }
}

/// The three dots of a song row: the song's menu, in a touch area of `width` x `height` centred on
/// the dots.
struct SongDotsMenu: View {
    let menu: SongMenu
    let colour: Color
    var width: CGFloat = 44
    var height: CGFloat = 44

    var body: some View {
        Menu {
            menu
        } label: {
            Image(PlaylistValues.Icon.more)
                .renderingMode(.template)
                .resizable()
                .frame(width: PlaylistValues.Rows.dotsWidth, height: PlaylistValues.Rows.dotsHeight)
                .foregroundStyle(colour)
                .frame(width: width, height: height)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(PlaylistStrings.more)
    }
}

/// What lifts out of a list on touch and hold: the row itself, without a card (0.34.2, Nikola). iOS
/// shrinks a lifted view wider than the screen less 16 at each side, so the shape starts `inset`
/// in and is at most that wide: the row keeps its size and place. The corners are the covers' own, so none is cut.
struct HeldRowShape: Shape {
    let inset: CGFloat
    private let maxWidth: CGFloat = 402 - 2 * 16

    init(inset: CGFloat = 16) { self.inset = inset }

    func path(in rect: CGRect) -> Path {
        let shown = CGRect(x: rect.minX + inset, y: rect.minY, width: min(rect.width - inset, maxWidth), height: rect.height)
        return Path(roundedRect: shown, cornerRadius: 4)
    }
}

extension View {
    /// Touch and hold on a song row: its "..." menu. `inset`: the space at the row's left (`HeldRowShape`).
    func holdMenu(_ menu: SongMenu, inset: CGFloat = 16) -> some View {
        contentShape(.contextMenuPreview, HeldRowShape(inset: inset))
            .contextMenu { menu }
    }

    /// Touch and hold on a list row of an album, playlist or artist. nil: no menu.
    func holdMenu(_ menu: PageMenu?) -> some View {
        contentShape(.contextMenuPreview, HeldRowShape())
            .contextMenu { menu }
    }

    /// Touch and hold on a song's tile (cover with its texts): the tile itself lifts.
    func holdMenu(tile menu: SongMenu) -> some View {
        contentShape(.contextMenuPreview, .rect(cornerRadius: 12))
            .contextMenu { menu }
    }

    /// Touch and hold on a tile (cover with its texts): the tile itself lifts. nil: no menu.
    func holdMenu(tile menu: PageMenu?) -> some View {
        contentShape(.contextMenuPreview, .rect(cornerRadius: 12))
            .contextMenu { menu }
    }
}
