import SwiftUI

/// Artist, Releases, About and album pages (0.18.0), from the approved demo
/// `design/phase5/ArtistDemo.html` (402 x 874). Buttons, rows and the header band reuse the
/// playlist pages' values (`PlaylistValues`) so the pages match the rest of the app.
enum ArtistValues {
    enum Colours {
        static let text = Color(hex: 0xF4F6F7)
        /// Secondary text rgba(244,246,247,0.62).
        static let secondary = Color(hex: 0xF4F6F7, opacity: 0.62)
        static let screen = Color(hex: 0x121416)
        /// About card #1d2023.
        static let card = Color(hex: 0x1D2023)
        /// Chip border rgba(244,246,247,0.28); selected chip text #0b0c0d.
        static let chipBorder = Color(hex: 0xF4F6F7, opacity: 0.28)
        static let chipInk = Color(hex: 0x0B0C0D)
        /// Toast: #f4f6f7 with #121416 text.
        static let toastFill = Color(hex: 0xF4F6F7)
        static let toastInk = Color(hex: 0x121416)
    }

    /// Photo header 430 high: the photo fades into the page from 45% of its height (55% dark at
    /// 72%, solid at the bottom). Name 44 heavy (line 48, tracking -1) 44 above the bottom;
    /// listeners 14 at 70% 16 above the bottom.
    enum Hero {
        static let height: CGFloat = 430
        static let fadeStart: Double = 0.45
        static let fadeMiddle: Double = 0.72
        static let fadeMiddleOpacity: Double = 0.55
        static let nameSize: CGFloat = 44
        static let nameWeight: Font.Weight = .heavy
        static let nameTracking: CGFloat = -1
        static let nameLineHeight: CGFloat = 48
        static let nameBottom: CGFloat = 44
        static let listenersSize: CGFloat = 14
        static let listenersBottom: CGFloat = 16
        static let sidePadding: CGFloat = 16
        /// Scroll: the photo moves at 40% and fades out over 380 pt; pulling down stretches it.
        static let parallax: CGFloat = 0.4
        static let fadeDistance: CGFloat = 380
        /// Header band with the name from this offset (fading in over 50 pt).
        static let bandStart: Double = 330
    }

    /// Shuffle / Play / Follow (or + on albums): the playlist pages' row, 64 high, 4 below the
    /// header on the artist page and 14 below the year on albums.
    enum Actions {
        static let height: CGFloat = 64
        static let artistGap: CGFloat = 4
        static let albumGap: CGFloat = 14
        /// Circles and pill are centred in the row.
        static let followIconSize: CGFloat = 22
    }

    enum Section {
        static let gap: CGFloat = 30
        static let titleSize: CGFloat = 22
        static let titleWeight: Font.Weight = .bold
        static let titleBelow: CGFloat = 12
        static let sidePadding: CGFloat = 16
        /// "Show all" 13 at 62%.
        static let linkSize: CGFloat = 13
    }

    /// Song rows: 64 pitch (48 + 16); the numbered ones (Popular) have a 26 wide number column at
    /// x 12 and the cover at x 46.
    enum Rows {
        static let pitch: CGFloat = 64
        static let coverSize: CGFloat = 48
        static let numberX: CGFloat = 12
        static let numberWidth: CGFloat = 26
        static let numberSize: CGFloat = 15
        static let numberedCoverX: CGFloat = 46
        static let coverX: CGFloat = 16
        static let textGap: CGFloat = 12
        static let titleSize: CGFloat = 16
        static let subtitleSize: CGFloat = 14
        /// Liked check 20 (accent circle, dark tick), 4 before the dots' 44 pt area.
        static let checkSize: CGFloat = 20
        static let dotsArea: CGFloat = 44
        static let dotsRight: CGFloat = 6
    }

    /// "You liked" row: 14 below the actions; round photo 48 with a 20 pt accent heart badge.
    enum YouLiked {
        static let marginTop: CGFloat = 14
        static let badgeSize: CGFloat = 20
        static let badgeOffset: CGFloat = 3
    }

    /// Release rows: 80 high, cover 64 at x 16, text at x 94; "Latest release" 12 above the title.
    enum Releases {
        static let rowHeight: CGFloat = 80
        static let coverSize: CGFloat = 64
        static let coverX: CGFloat = 16
        static let textX: CGFloat = 94
        static let labelSize: CGFloat = 12
        static let titleSize: CGFloat = 16
        static let subtitleSize: CGFloat = 14
        static let headingSize: CGFloat = 18
        static let headingTop: CGFloat = 18
    }

    /// Glass pill buttons ("Show more", "See discography"): 32 high, 16 sides, 14 semibold.
    enum Pill {
        static let height: CGFloat = 32
        static let sidePadding: CGFloat = 16
        static let textSize: CGFloat = 14
        static let showMoreTop: CGFloat = 8
        static let discographyTop: CGFloat = 10
    }

    /// Carousels: 150 cards, 14 apart, 16 at the sides; cover radius 6; title 14 (2 lines),
    /// subtitle 13. Artists: 140 circles, name 14 semibold and "Artist", centred.
    enum Carousel {
        static let cardWidth: CGFloat = 150
        static let artistWidth: CGFloat = 140
        static let gap: CGFloat = 14
        static let sidePadding: CGFloat = 16
        static let coverRadius: CGFloat = 6
        static let titleTop: CGFloat = 8
        static let titleSize: CGFloat = 14
        static let subtitleSize: CGFloat = 13
    }

    /// About card: 16 from the sides, radius 12, photo 200, text 14/16 inside; bio 15 (line 20),
    /// three lines.
    enum About {
        static let radius: CGFloat = 12
        static let photoHeight: CGFloat = 200
        static let padding: CGFloat = 16
        static let paddingTop: CGFloat = 14
        static let listenersSize: CGFloat = 14
        static let bioSize: CGFloat = 15
        static let bioLineHeight: CGFloat = 20
        static let bioTop: CGFloat = 6
        /// About page: photo 330, listeners 30 heavy, bio 16 (line 23).
        static let pagePhotoHeight: CGFloat = 330
        static let pageListenersSize: CGFloat = 30
        static let pageBioSize: CGFloat = 16
        static let pageBioLineHeight: CGFloat = 23
        static let pageBandStart: Double = 240
    }

    /// Album page: cover 250 under the bar (118), radius 6, shadow 40 / y 18 at 45%; title 24
    /// bold 22 below; artist 15 semibold; "Album · 2022" 13; background from the cover colour
    /// (60% at the top, 20% at 380, the page colour at 560).
    enum Album {
        static let top: CGFloat = 118
        static let coverSize: CGFloat = 250
        static let coverRadius: CGFloat = 6
        static let shadowRadius: CGFloat = 20
        static let shadowY: CGFloat = 18
        static let shadowOpacity: Double = 0.45
        static let titleTop: CGFloat = 22
        static let titleSize: CGFloat = 24
        static let artistTop: CGFloat = 4
        static let artistSize: CGFloat = 15
        static let metaTop: CGFloat = 3
        static let metaSize: CGFloat = 13
        static let tracksTop: CGFloat = 10
        static let footerTop: CGFloat = 18
        static let footerSize: CGFloat = 13
        static let tintTop: Double = 0.6
        static let tintMiddle: Double = 0.2
        static let tintMiddleY: CGFloat = 380
        static let tintEndY: CGFloat = 560
        static let bandStart: Double = 380
    }

    /// Releases page: chips under the bar (122), 32 high, 8 apart, 14 sides.
    enum Chips {
        static let top: CGFloat = 122
        static let height: CGFloat = 32
        static let gap: CGFloat = 8
        static let sidePadding: CGFloat = 14
        static let textSize: CGFloat = 14
    }

    /// Toast at y 660, 48 high, 14 from the sides, radius 12; 1.8 s.
    enum Toast {
        static let top: CGFloat = 660
        static let height: CGFloat = 48
        static let side: CGFloat = 14
        static let radius: CGFloat = 12
        static let textSize: CGFloat = 14
        static let duration: Duration = .seconds(1.8)
    }

    /// Pages that start under the bar (Releases, liked songs): content from 118.
    static let barHeight: CGFloat = 118
    /// The header band fades in over this many points.
    static let bandFade: Double = 50
}

private extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}
