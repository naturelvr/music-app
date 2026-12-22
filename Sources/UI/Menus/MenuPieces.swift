import SwiftUI
import UIKit

/// One menu row: text and icon. iOS draws `.destructive` red. The icons are white, not the app's
/// accent; `accent` keeps the accent colour (iOS ignores `foregroundStyle` in menus, so the
/// symbol itself is coloured).
struct MenuActionButton: View {
    let title: String
    let symbol: String
    var role: ButtonRole? = nil
    var accent = false
    let action: () -> Void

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
                if accent, let image = UIImage(systemName: symbol) {
                    Image(uiImage: image.withTintColor(AppAccent.uiColor, renderingMode: .alwaysOriginal))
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

/// What lifts out of a list on touch and hold: the row's cover and texts on a dark card (rows
/// themselves have no background).
struct HeldRowPreview<Cover: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let cover: () -> Cover

    private static var width: CGFloat { 386 }
    private static var height: CGFloat { 64 }

    var body: some View {
        HStack(spacing: 12) {
            cover()
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16))
                    .foregroundStyle(ArtistValues.Colours.text)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(ArtistValues.Colours.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(width: Self.width, height: Self.height)
        .background(Color(.sRGB, red: 28 / 255, green: 29 / 255, blue: 31 / 255))
    }
}

extension View {
    /// Touch and hold on a song row: its "..." menu.
    func holdMenu(_ menu: SongMenu) -> some View {
        contextMenu {
            menu
        } preview: {
            HeldRowPreview(title: menu.song.title, subtitle: menu.song.artist) {
                CoverArt(url: menu.song.artworkURL, size: 48)
                    .clipShape(.rect(cornerRadius: 4))
            }
        }
    }

    /// Touch and hold on a list row of an album, playlist or artist.
    func holdMenu(_ menu: PageMenu, title: String, subtitle: String, artworkURL: String?, round: Bool = false) -> some View {
        contextMenu {
            menu
        } preview: {
            HeldRowPreview(title: title, subtitle: subtitle) {
                CoverArt(url: artworkURL.flatMap(URL.init(string:)), size: 48)
                    .clipShape(.rect(cornerRadius: round ? 24 : 4))
            }
        }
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
