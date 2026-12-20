import Foundation

/// Scroll-driven header, collage and find-bar math for the playlist pages (0.16.0, build 5B).
/// Pure: every value is a function of the scroll offset (and, for the find bar, of how much it
/// is "pinned"), so scrolling up is the exact reverse of scrolling down. Tested on Ubuntu.
/// 0.16.1: the find bar is hidden at rest and revealed by pulling down from the top.
/// All numbers are in the 402 x 874 mockup space, from `design/build5b/PlaylistScrollDemo.html`
/// and Nikola's 5B brief.
enum ScrollCollapse {
    /// Collage height (402 x 387).
    static let collageHeight: Double = 387
    /// Header band and small title: 0 -> 1 over this many points of scroll.
    static let headerFadeDistance: Double = 50
    /// 0.16.1: the find bar's top when revealed, just under the back / "..." buttons (Nikola's
    /// screenshot, 20 Dec).
    static let barTop: Double = 115

    /// The three page kinds and their numbers.
    enum Page: CaseIterable {
        case likedSongs
        case playlistWithSongs
        case emptyPlaylist

        /// 0.16.1: how far the content moves down when the find bar is revealed (the hidden zone
        /// above the page); nil = no find bar. Playlist 134 (Nikola's screenshot), Liked 56 (the
        /// title sits under the bar; no collage to fill).
        var revealDistance: Double? {
            switch self {
            case .likedSongs: return 56
            case .playlistWithSongs: return 134
            case .emptyPlaylist: return nil
            }
        }

        /// Scroll offset where the header band and small title start to fade in.
        var headerStart: Double {
            switch self {
            case .likedSongs: return 120
            case .playlistWithSongs: return 250
            case .emptyPlaylist: return 200
            }
        }
    }

    static func clamp(_ x: Double, _ low: Double = 0, _ high: Double = 1) -> Double {
        min(max(x, low), high)
    }

    /// Hermite smoothstep on [0, 1]: 0 below 0, 1 above 1, 3x^2 - 2x^3 in between.
    static func smoothstep(_ x: Double) -> Double {
        let t = clamp(x)
        return t * t * (3 - 2 * t)
    }

    // MARK: Find bar (0.16.1: hidden at rest, pull down from the top to reveal)
    //
    // Offsets are page offsets: 0 = the page at rest with the bar hidden, negative = pulled into
    // the hidden zone (-reveal = bar revealed, the content `reveal` points lower), positive =
    // scrolled into the list. The view keeps the zone as real scroll content above the page, so
    // revealing is plain scrolling: nothing is inserted, removed or resized.

    struct Bar: Equatable {
        /// Top of the bar from the screen top.
        let y: Double
        /// Eased hide progress, 0 = fully visible, 1 = gone.
        let progress: Double
        /// Vertical scale (anchor top) = 1 - progress.
        let scaleY: Double
        /// Opacity = 1 - progress.
        let opacity: Double
        /// Touches reach the bar only while progress <= 0.5.
        let hitTesting: Bool
    }

    /// The bar at `offset` for a page whose zone is `reveal` points tall. It stays at `barTop`
    /// and grows in (smoothstep) between 15% and 70% of the pull.
    /// - `pinned`: 0 = follows the pull, 1 = pinned (field focused or query not empty: always
    ///   fully visible). Values in between blend the two; the view animates this one input for
    ///   0.2 s when the pin ends.
    static func bar(reveal: Double, offset: Double, pinned: Double = 0) -> Bar {
        let visible = smoothstep((-offset - 0.15 * reveal) / (0.55 * reveal))
        let p = (1 - visible) * (1 - clamp(pinned))
        return Bar(y: barTop, progress: p, scaleY: 1 - p, opacity: 1 - p, hitTesting: p <= 0.5)
    }

    /// The bar for a page kind; nil when the page has no bar (empty playlist).
    static func bar(page: Page, offset: Double, pinned: Double = 0) -> Bar? {
        page.revealDistance.map { bar(reveal: $0, offset: offset, pinned: pinned) }
    }

    /// Where the scroll settles when a gesture ends (`proposed` = where it would stop on its own).
    /// - A gesture that started in the list (`gestureStart` more than 1 pt into it) never reveals
    ///   the bar: a fling up stops at the top (0).
    /// - Otherwise, ending inside the zone snaps: past half the zone = revealed (-reveal), else
    ///   hidden (0). Past the zone's top (rubber band) = revealed.
    /// - Anything else is left alone.
    static func settleTarget(proposed: Double, gestureStart: Double, reveal: Double) -> Double {
        guard reveal > 0, proposed < 0 else { return proposed }
        if gestureStart > 1 { return 0 }
        if proposed <= -reveal { return -reveal }
        return -proposed >= reveal / 2 ? -reveal : 0
    }

    /// Minimum height of the scroll content: tall enough to rest with the zone hidden (zone +
    /// screen) and, while pinned, never shorter than the offset at the pin + screen, so filtering
    /// can't make the ScrollView clamp the offset and move the rows.
    static func minimumContentHeight(reveal: Double, screenHeight: Double, offsetAtPin: Double?) -> Double {
        let base = reveal + screenHeight
        guard let pin = offsetAtPin else { return base }
        return max(base, max(0, pin + reveal) + screenHeight)
    }

    // MARK: Collage

    struct Collage: Equatable {
        let translateY: Double
        /// Uniform scale, anchor top-centre.
        let scale: Double
        let opacity: Double
    }

    /// The pinned 2 x 2 collage at `offset`. Scrolling: it moves up at 35% speed, zooms to 1.2
    /// over its own height and fades out between 40 and 330. Pull-down (offset < 0): it stretches
    /// from the top (no gap), fully opaque.
    static func collage(offset: Double) -> Collage {
        if offset < 0 {
            return Collage(translateY: 0, scale: 1 + (-offset) / collageHeight, opacity: 1)
        }
        let t = clamp(offset / collageHeight)
        return Collage(translateY: -0.35 * offset,
                       scale: 1 + 0.2 * t,
                       opacity: 1 - clamp((offset - 40) / 290))
    }

    // MARK: Header

    /// Opacity of the blurred band and the small title: 0 -> 1 over 50 pt from the page's start.
    static func headerOpacity(page: Page, offset: Double) -> Double {
        clamp((offset - page.headerStart) / headerFadeDistance)
    }
}
