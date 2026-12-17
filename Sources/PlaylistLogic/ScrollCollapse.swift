import Foundation

/// Scroll-driven header, collage and find-bar math for the playlist pages (0.16.0, build 5B).
/// Pure: every value is a function of the scroll offset (and, for the find bar, of how much it
/// is "pinned"), so scrolling up is the exact reverse of scrolling down. Tested on Ubuntu.
/// All numbers are in the 402 x 874 mockup space, from `design/build5b/PlaylistScrollDemo.html`
/// and Nikola's 5B brief.
enum ScrollCollapse {
    /// The find bar rides up with the list until its top reaches this line, then stays there
    /// while it collapses.
    static let headerBottom: Double = 118
    /// Collapse distance once pinned (the demo has 36 linear; the app uses 48 with smoothstep).
    static let collapseDistance: Double = 48
    /// Collage height (402 x 387).
    static let collageHeight: Double = 387
    /// Header band and small title: 0 -> 1 over this many points of scroll.
    static let headerFadeDistance: Double = 50

    /// The three page kinds and their numbers.
    enum Page: CaseIterable {
        case likedSongs
        case playlistWithSongs
        case emptyPlaylist

        /// The find bar's resting top (where it sits at offset 0); nil = no find bar.
        var restingBarTop: Double? {
            switch self {
            case .likedSongs: return 262
            case .playlistWithSongs: return 495.4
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

    // MARK: Find bar

    struct Bar: Equatable {
        /// Top of the bar from the screen top.
        let y: Double
        /// Eased collapse progress, 0 = fully visible, 1 = gone.
        let progress: Double
        /// Vertical scale (anchor top) = 1 - progress.
        let scaleY: Double
        /// Opacity = 1 - progress.
        let opacity: Double
        /// Touches reach the bar only while progress <= 0.5.
        let hitTesting: Bool
    }

    /// The find bar at `offset`.
    /// - `pinned`: 0 = normal collapse, 1 = pinned (field focused or query not empty: never
    ///   collapses, still rises to the header line and stops there). Values in between blend the
    ///   two; the view animates this one input for 0.2 s when the pin ends (Nikola's answer 8).
    static func bar(restingTop: Double, offset: Double, pinned: Double = 0) -> Bar {
        let free = restingTop - offset
        let y = max(headerBottom, free)
        let raw = clamp((headerBottom - free) / collapseDistance)
        let p = smoothstep(raw) * (1 - clamp(pinned))
        return Bar(y: y, progress: p, scaleY: 1 - p, opacity: 1 - p, hitTesting: p <= 0.5)
    }

    /// The bar for a page kind; nil when the page has no bar (empty playlist).
    static func bar(page: Page, offset: Double, pinned: Double = 0) -> Bar? {
        page.restingBarTop.map { bar(restingTop: $0, offset: offset, pinned: pinned) }
    }

    /// While the bar is pinned, the scroll content is at least this tall, so filtering can never
    /// shorten it below the current offset (which would make the ScrollView clamp the offset and
    /// move the bar).
    static func pinnedMinimumContentHeight(offsetAtPin: Double, screenHeight: Double) -> Double {
        max(0, offsetAtPin) + screenHeight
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
