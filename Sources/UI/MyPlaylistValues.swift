import CoreGraphics
import SwiftUI

/// Every value of my playlists' pages and the Create sheet (0.15.0), from Nikola's Phase 4 brief
/// ("EXACT VALUES") and the boards in `design/` (PlaylistEmpty, PlaylistEmptyScrolled,
/// CreatePlaylist, CreatePlaylistTyping; non-empty pages: PlaylistChill, PlaylistScrolled,
/// PlaylistMenu). Nothing is rounded. Canvas 402 x 874 pt; x and y from the screen's top-left,
/// y in scroll content unless marked "pinned"; Create sheet values are inside the sheet.
/// The accent comes from `AppAccent`; strings live in `MyPlaylistStrings`.
enum MyPlaylistValues {
    enum Colours {
        static let text = Color(hex: 0xF4F6F7)
        /// "0 min" / duration: white 62%.
        static let meta = Color(hex: 0xF4F6F7, opacity: 0.62)
        /// Non-empty page owner and duration: rgba(244,246,247,0.6).
        static let metaChill = Color(hex: 0xF4F6F7, opacity: 0.6)
        static let subtitle = Color(hex: 0xF4F6F7, opacity: 0.7)
        /// White pills (Play, "+ Add to this playlist", Refresh): fill #F4F6F7, ink #0B0C0D.
        static let pillFill = Color(hex: 0xF4F6F7)
        static let pillInk = Color(hex: 0x0B0C0D)
        /// Play triangle on the empty page: #000.
        static let playTriangle = Color.black
        /// E badge: fill white 62%, letter #1C1C1E.
        static let badgeFill = Color(hex: 0xF4F6F7, opacity: 0.62)
        static let badgeInk = Color(hex: 0x1C1C1E)
        /// Circled "+" ring: #F4F6F7.
        static let ring = Color(hex: 0xF4F6F7)
        /// Scrolled header band: rgba(18,20,22,0.62) over the blur.
        static let headerTint = Color(hex: 0x121416, opacity: 0.62)
        /// Bottom fade colour rgba(18,20,22,0.97).
        static let fade = Color(hex: 0x121416)
        /// Shimmer placeholder rows.
        static let shimmer = Color.white.opacity(0.08)
        static let shimmerHighlight = Color.white.opacity(0.16)
    }

    // MARK: Shared

    /// Glass circles (back, "...", shuffle, download): 44, `.glassEffect` as on every other screen.
    enum Glass {
        static let size: CGFloat = 44
        static let backX: CGFloat = 16
        static let moreX: CGFloat = 341.6
        /// Pinned.
        static let y: CGFloat = 62
        /// Back: chevron (polyline 5,9 12,16 19,9 in 24) turned to point left, 22 pt, stroke 2.6.
        static let backIconSize: CGFloat = 22
        static let backStroke: CGFloat = 2.6
        /// "...": three dots in 16.3 x 4, r 1.7 at x 2, 8.15, 14.3.
        static let dotsWidth: CGFloat = 16.3
        static let dotsHeight: CGFloat = 4
        static let dotRadius: CGFloat = 1.7
        static let dotCentres: [CGFloat] = [2, 8.15, 14.3]
    }

    /// Song rows (every list on these pages): pitch 64.
    enum Row {
        static let height: CGFloat = 48
        static let pitch: CGFloat = 64
        static let coverX: CGFloat = 16
        static let coverSize: CGFloat = 48
        static let coverRadius: CGFloat = 4
        static let textX: CGFloat = 76
        /// Right 64 -> 402 - 76 - 64.
        static let textWidth: CGFloat = 262
        static let titleTop: CGFloat = 6.7
        static let titleSize: CGFloat = 16
        static let titleLineHeight: CGFloat = 17
        static let subtitleTop: CGFloat = 27.3
        static let subtitleSize: CGFloat = 14
        static let subtitleLineHeight: CGFloat = 16
        /// E badge 14 x 14, radius 2.5, letter 10 bold, 5 pt before the artist.
        static let badgeSize: CGFloat = 14
        static let badgeRadius: CGFloat = 2.5
        static let badgeLetterSize: CGFloat = 10
        static let badgeGap: CGFloat = 5
        /// Circled "+": 22.1 ring, stroke 1.7, arms 9 long (6.5...15.5 in the 22 grid), right edge
        /// 384.7 -> x 362.6, top 13 inside the row. Touch area 44 around it.
        static let plusSize: CGFloat = 22.1
        static let plusGrid: CGFloat = 22
        static let plusRingRadius: CGFloat = 9.9
        static let plusStroke: CGFloat = 1.7
        static let plusArmFrom: CGFloat = 6.5
        static let plusArmTo: CGFloat = 15.5
        static let plusX: CGFloat = 384.7 - 22.1
        static let plusTop: CGFloat = 13
        static let hitSize: CGFloat = 44
    }

    /// Page background over `HomeBackground`: linear 180 deg, rgba(64,64,64,0.70) 0% ->
    /// rgba(40,40,40,0.40) 50% -> transparent, 560 tall, scrolling with the content.
    enum Backdrop {
        static let height: CGFloat = 560
        static let stops: [Gradient.Stop] = [
            .init(color: Color(.sRGB, red: 64 / 255, green: 64 / 255, blue: 64 / 255, opacity: 0.70), location: 0),
            .init(color: Color(.sRGB, red: 40 / 255, green: 40 / 255, blue: 40 / 255, opacity: 0.40), location: 0.5),
            .init(color: Color(.sRGB, red: 18 / 255, green: 20 / 255, blue: 22 / 255, opacity: 0), location: 1),
        ]
    }

    /// Bottom fade over the list: 300 pt with the dock expanded, 90 pt collapsed; rgba(18,20,22,0.97)
    /// from 52% (bottom up) to 0.
    enum BottomFade {
        static let expanded: CGFloat = 300
        static let collapsed: CGFloat = 90
        static let opacity: Double = 0.97
        /// Top-to-bottom: transparent at 0, solid from 48%.
        static let solidFromTop: CGFloat = 0.48
    }

    /// White pills: radius 16, height 31.9, text 14 bold.
    enum Pill {
        static let height: CGFloat = 31.9
        static let radius: CGFloat = 16
        static let textSize: CGFloat = 14
    }

    /// Scrolled header band (as the PlaylistScrolled / PlaylistEmptyScrolled boards): pinned,
    /// 120 tall, blur + tint, opaque to 72% then fading. Shown (0.2 s fade, Claude's default as on
    /// Liked songs) once the big title's bottom passes the band's bottom.
    enum Header {
        static let height: CGFloat = 120
        static let maskSolidTo: Double = 0.72
        static let fadeDuration: Double = 0.2
    }

    // MARK: Empty playlist (PlaylistEmpty / PlaylistEmptyScrolled)

    enum Empty {
        static let titleTop: CGFloat = 174.5
        static let titleSize: CGFloat = 21
        static let titleLineHeight: CGFloat = 28
        static let ownerTop: CGFloat = 204.5
        static let ownerSize: CGFloat = 15
        static let ownerLineHeight: CGFloat = 18
        static let durationTop: CGFloat = 228
        static let durationSize: CGFloat = 13
        static let durationLineHeight: CGFloat = 15

        static let shuffleX: CGFloat = 64.8
        static let circleTop: CGFloat = 261.8
        /// Shuffle: the board's drawn icon, 22 pt, stroke 2.
        static let shuffleIconSize: CGFloat = 22
        static let shuffleStroke: CGFloat = 2
        static let playX: CGFloat = 127
        static let playTop: CGFloat = 260
        static let playWidth: CGFloat = 147.7
        static let playHeight: CGFloat = 48
        static let playRadius: CGFloat = 24
        /// Black triangle 20 pt (polygon 6,4.2 19.5,12 6,19.8, stroke 3 round), 7 gap, "Play" 16 bold.
        static let playIconSize: CGFloat = 20
        static let playIconStroke: CGFloat = 3
        static let playGap: CGFloat = 7
        static let playTextSize: CGFloat = 16
        static let downloadX: CGFloat = 292.7
        /// Plain down arrow, 22 pt, stroke 2: M12 4.5v12 M7 11.5l5 5 5-5.
        static let downloadIconSize: CGFloat = 22
        static let downloadStroke: CGFloat = 2

        /// "+ Add to this playlist": 163.7 x 31.9 at (119.2, 338.2); plus 14 stroke 2, gap 6.
        static let addX: CGFloat = 119.2
        static let addTop: CGFloat = 338.2
        static let addWidth: CGFloat = 163.7
        static let addPlusSize: CGFloat = 14
        static let addPlusStroke: CGFloat = 2
        static let addGap: CGFloat = 6

        /// "Recommended songs": left 17, top 402, 18.5 bold, line 26.
        static let headingX: CGFloat = 17
        static let headingTop: CGFloat = 402
        static let headingSize: CGFloat = 18.5
        static let headingLineHeight: CGFloat = 26
        /// Rows 450, 514, ... (pitch 64), 6 rows.
        static let rowsTop: CGFloat = 450
        /// Refresh: 78.8 x 31.9 at left 161.6, 64.1 below the last row's top (629.1 - 565).
        static let refreshX: CGFloat = 161.6
        static let refreshWidth: CGFloat = 78.8
        static let refreshBelowLastRow: CGFloat = 64.1

        /// Scrolled: name pill (pinned) 147.7 x 44 at (127, 62), radius 22, glass, 16 bold.
        static let namePillX: CGFloat = 127
        static let namePillWidth: CGFloat = 147.7
        static let namePillHeight: CGFloat = 44
        static let namePillTextSize: CGFloat = 16
        // Header fade: `ScrollCollapse.headerOpacity(page: .emptyPlaylist, ...)` (0.16.0).
        /// Gap between the "Recommended songs" heading and the first row: 450 - 402.
        static let headingToRows: CGFloat = 48
    }

    // MARK: Playlist with songs (PlaylistChill / PlaylistScrolled)

    enum Filled {
        /// Collage 402 x 387, pinned behind the page (0.16.0), masked #000 40% -> transparent. The
        /// shade (clear at 40% -> black 35%) is inside the mask, so its bottom edge never shows
        /// (5A drew it 400 tall outside the mask: the hard line at y 400).
        static let collageHeight: CGFloat = 387
        static let collageMaskSolidTo: Double = 0.4
        static let shadeFrom: Double = 0.4
        static let shadeOpacity: Double = 0.35
        /// Tint behind the page (0.16.0, PlaylistScrollDemo `.bgv`, Nikola's answer 3): fixed, not
        /// scrolling, anchored to the page top; 180deg rgba(64,64,64,0.70) 0% -> rgba(40,40,40,0.40)
        /// 35% -> rgba(18,20,22,0) 70% of the 874 pt screen. Replaces 5A's 900 pt grey tint.
        static let tintHeight: CGFloat = 874
        static let tintStops: [Gradient.Stop] = [
            .init(color: Color(.sRGB, red: 64 / 255, green: 64 / 255, blue: 64 / 255, opacity: 0.70), location: 0),
            .init(color: Color(.sRGB, red: 40 / 255, green: 40 / 255, blue: 40 / 255, opacity: 0.40), location: 0.35),
            .init(color: Color(.sRGB, red: 18 / 255, green: 20 / 255, blue: 22 / 255, opacity: 0), location: 0.70),
        ]

        static let titleTop: CGFloat = 330
        static let titleSize: CGFloat = 24
        static let titleLineHeight: CGFloat = 29
        static let titleTracking: CGFloat = -0.2
        static let ownerTop: CGFloat = 362
        static let ownerSize: CGFloat = 16
        static let ownerLineHeight: CGFloat = 19
        static let durationTop: CGFloat = 384.5
        static let durationSize: CGFloat = 14
        static let durationLineHeight: CGFloat = 17

        /// Action row as on Liked songs (same icons and sizes), Play pill top 417, circles 419.
        static let playTop: CGFloat = 417
        static let circleTop: CGFloat = 419
        /// Download arrow stroke 2.2 on this board (Liked songs: 1.8).
        static let downloadStroke: CGFloat = 2.2

        /// Rows from 495.4 (0.16.1: the find bar no longer rests here; rows take its old top,
        /// 30.2 under the Play pill's bottom), pitch 64. Was 554 in 0.16.0.
        static let rowsTop: CGFloat = 495.4
        /// 0.20.0: the description (Name & details) under the title, 13 / line 16 at 360; the owner,
        /// length, buttons and rows move down by 20 then.
        static let descriptionTop: CGFloat = 360
        static let descriptionSize: CGFloat = 13
        static let descriptionLineHeight: CGFloat = 16
        static let descriptionShift: CGFloat = 20
        /// Small title in the band: top 73, 17 bold, line 21.
        static let smallTitleTop: CGFloat = 73
        static let smallTitleSize: CGFloat = 17
        static let smallTitleLineHeight: CGFloat = 21
        /// Claude's choice (no board): "Recommended songs" heading 24 below the last song row's
        /// 16 pt gap, i.e. 40 below its bottom; its rows 48 below the heading, as on the empty page.
        static let recommendedGap: CGFloat = 40
    }

    // MARK: Find bar (0.16.0, PlaylistScrollDemo + 5B brief B3), shared by Liked songs, playlist
    // pages and the Add sheet. Position and collapse: `ScrollCollapse.bar`.

    enum FindBar {
        static let x: CGFloat = 16
        static let width: CGFloat = 370
        static let height: CGFloat = 35
        static let radius: CGFloat = 18
        static let fill = Color.white.opacity(0.10)
        static let border = Color.white.opacity(0.14)
        static let borderWidth: CGFloat = 1
        static let paddingLeft: CGFloat = 12
        static let gap: CGFloat = 8
        /// Magnifier 16 x 16 (24 grid: circle (10.5, 10.5) r 6.5, line (15.5, 15.5)-(21, 21)),
        /// stroke 2.6 in the grid, #F4F6F7 at 72%.
        static let iconSize: CGFloat = 16
        static let iconStroke: CGFloat = 2.6
        static let icon = Color(hex: 0xF4F6F7, opacity: 0.72)
        /// Placeholder 14 pt, #F4F6F7 at 70%. Typed text: same size, full #F4F6F7 (no board value).
        static let textSize: CGFloat = 14
        static let placeholder = Color(hex: 0xF4F6F7, opacity: 0.7)
        static let typed = Color(hex: 0xF4F6F7)
        /// Fade when the pin ends past the collapse point (Nikola's answer 8): 0.2 s ease-out.
        static let unpinFade: Double = 0.2
    }

    // MARK: Add sheet (0.16.0; boards AddToPlaylist, AddFind, AddFindResults). Inside the sheet
    // (sheet top 62 on the screen) unless noted.

    enum AddSheet {
        /// Sheet: full width from y 62, 812 high, top radius 40, #1C1C1E; black 55% above it.
        static let top: CGFloat = 62
        static let height: CGFloat = 812
        static let radius: CGFloat = 40
        static let fill = Color(hex: 0x1C1C1E)
        static let scrim: Double = 0.55
        /// Grabber 36.3 x 4.1 at (182.7, 10), radius 2, white 35%.
        static let grabberX: CGFloat = 182.7
        static let grabberTop: CGFloat = 10
        static let grabberWidth: CGFloat = 36.3
        static let grabberHeight: CGFloat = 4.1
        static let grabberRadius: CGFloat = 2
        static let grabber = Color.white.opacity(0.35)
        /// Title "Add to Playlist" / "Find": top 36, 17 bold, line 20, centred.
        static let titleTop: CGFloat = 36
        static let titleSize: CGFloat = 17
        static let titleLineHeight: CGFloat = 20
        /// Find: glass back circle 44 at (15.6, 24), chevron 22 (stroke 2.6), pointing left.
        static let backX: CGFloat = 15.6
        static let backTop: CGFloat = 24
        /// Tabs / Find chips: top 86, 32 high, radius 16, gap 8, from x 16, 13.5 pt.
        /// Selected: AppAccent fill, #0B0C0D, semibold; others #39383C, #F4F6F7, medium.
        static let chipsTop: CGFloat = 86
        static let chipHeight: CGFloat = 32
        static let chipRadius: CGFloat = 16
        static let chipGap: CGFloat = 8
        static let chipSide: CGFloat = 16
        static let chipTextSize: CGFloat = 13.5
        static let chipFill = Color(hex: 0x39383C)
        static let chipInkSelected = Color(hex: 0x0B0C0D)
        /// Tab widths: Songs 68.9, From your Liked Songs 166.7, Recently played 127.3, Albums 80.
        static let tabWidths: [CGFloat] = [68.9, 166.7, 127.3, 80]
        /// Find chip widths: Songs 68.9, Playlists 79.8, Albums 77.1, Artists 71, Podcasts 70.
        static let filterWidths: [CGFloat] = [68.9, 79.8, 77.1, 71, 70]
        /// Rows from 146, pitch 64 (row values = MyPlaylistValues.Row); the list scrolls from the
        /// chips' bottom (118).
        static let listTop: CGFloat = 118
        static let rowsTop: CGFloat = 146
        /// Play triangle on the cover: 14 at (17, 17), white, shadow 3 pt black 50%.
        static let coverPlaySize: CGFloat = 14
        static let coverPlayInset: CGFloat = 17
        static let coverPlayShadow: CGFloat = 3
        /// Fade over the list's bottom: top 668, 84 high, #1C1C1E 0% -> 100% at 80%.
        static let fadeTop: CGFloat = 668
        static let fadeHeight: CGFloat = 84
        static let fadeSolidFrom: Double = 0.8
        /// Field: x 16, 369.7 x 48, radius 24, #282828. Rest: top 729 (AddToPlaylist); Find with
        /// the keyboard closed: 714 (AddFindResults; solid #1C1C1E below its bottom); keyboard
        /// open: 15 above the keyboard's top (AddFind: 448 = 511 - 15 - 48).
        static let fieldX: CGFloat = 16
        static let fieldWidth: CGFloat = 369.7
        static let fieldHeight: CGFloat = 48
        static let fieldRadius: CGFloat = 24
        static let fieldFill = Color(hex: 0x282828)
        static let fieldRestTop: CGFloat = 729
        static let fieldFindTop: CGFloat = 714
        static let fieldAboveKeyboard: CGFloat = 15
        /// Rest: padding 16, magnifier 16 (stroke 2.6), gap 12, 16 pt at 72%.
        static let restPaddingLeft: CGFloat = 16
        static let restGap: CGFloat = 12
        static let restTextSize: CGFloat = 16
        static let restInk = Color(hex: 0xF4F6F7, opacity: 0.72)
        /// Find: padding 17, 17 pt #F4F6F7; clear X 12 x 12 at right 17, top 18, stroke 1.8, 80%.
        static let findPaddingLeft: CGFloat = 17
        static let findTextSize: CGFloat = 17
        static let clearSize: CGFloat = 12
        static let clearRight: CGFloat = 17
        static let clearStroke: CGFloat = 1.8
        static let clearInk = Color(hex: 0xF4F6F7, opacity: 0.8)
        /// List bottom padding at rest: the fade's top (668) to the sheet's bottom (812).
        static let listBottomPadding: CGFloat = 812 - 668
    }

    // MARK: Song menu card (0.16.0, SongMenu board). Inside the card unless noted.

    enum SongMenu {
        /// Card on the screen: x 8.5, 385 wide, radius 40; top 386 and 481.6 high with seven items
        /// (`SongMenuLogic`: the bottom stays at 867.6 with six). Fill rgba(32,32,30,0.78) over the
        /// blur, 1 pt border white 14%; black 72% above.
        static let x: CGFloat = 8.5
        static let width: CGFloat = 385
        static let radius: CGFloat = 40
        static let fill = Color(.sRGB, red: 32 / 255, green: 32 / 255, blue: 30 / 255, opacity: 0.78)
        static let border = Color.white.opacity(0.14)
        static let scrim: Double = 0.72
        /// Grabber 36 x 4 at (157.5, 9), radius 2, white 35%.
        static let grabberX: CGFloat = 157.5
        static let grabberTop: CGFloat = 9
        static let grabberWidth: CGFloat = 36
        static let grabberHeight: CGFloat = 4
        /// Song: cover 46 (radius 4) at (15, 23); title 18 / line 22 at (75, 25); artist 16 at 65%
        /// at (75, 46); text to 15 from the right.
        static let coverX: CGFloat = 15
        static let coverTop: CGFloat = 23
        static let coverSize: CGFloat = 46
        static let textX: CGFloat = 75
        static let textWidth: CGFloat = 385 - 75 - 15
        static let titleTop: CGFloat = 25
        static let titleSize: CGFloat = 18
        static let titleLineHeight: CGFloat = 22
        static let artistTop: CGFloat = 46
        static let artistSize: CGFloat = 16
        static let artistLineHeight: CGFloat = 19
        static let artist = Color(hex: 0xF4F6F7, opacity: 0.65)
        /// Line under the song: top 76, 1 pt, white 8%, full width.
        static let dividerTop: CGFloat = 76
        static let divider = Color.white.opacity(0.08)
        /// Items: icon 24 (stroke 1.8) at x 21, first top 99, pitch 53.7; text at x 58.4, 2 below
        /// the icon's top, 17.5 / line 22, to 10 from the right.
        static let iconX: CGFloat = 21
        static let firstIconTop: CGFloat = 99
        static let pitch: CGFloat = 53.7
        static let iconSize: CGFloat = 24
        static let iconStroke: CGFloat = 1.8
        static let itemTextX: CGFloat = 58.4
        static let itemTextBelowIcon: CGFloat = 2
        static let itemTextSize: CGFloat = 17.5
        static let itemLineHeight: CGFloat = 22
        static let itemTextRight: CGFloat = 10
    }

    // MARK: Playlist picker (0.16.0, PickPlaylist board). Inside the sheet (top 62) unless noted.

    enum Picker {
        /// Sheet as the Add sheet (y 62, 812 high, radius 40, #1C1C1E); black 50% above.
        static let scrim: Double = 0.5
        /// Grabber 36 x 4 at (183, 10).
        static let grabberX: CGFloat = 183
        static let grabberWidth: CGFloat = 36
        static let grabberHeight: CGFloat = 4
        /// Cancel (16, 32) and Done (right 17, 32): 16 bold.
        static let topButtonsTop: CGFloat = 32
        static let topButtonSize: CGFloat = 16
        static let sideMargin: CGFloat = 16
        static let rightMargin: CGFloat = 17
        /// "Saved in" (16, 76) 22 bold / line 28; "New playlist" (right 17, 80) 16 bold AppAccent.
        static let savedInTop: CGFloat = 76
        static let savedInSize: CGFloat = 22
        static let savedInLineHeight: CGFloat = 28
        static let newPlaylistTop: CGFloat = 80
        /// Rows: the board's first row at 132 (the playlist the song is saved in), the next from
        /// 196 (Nikola's "rows from 196"), pitch 64. Cover 48 (radius 4) at x 16; name 18 / 22 at
        /// +7 (Liked Songs: +13, no count); count 15 at 62% at +32; check / "+" 22 at right 17, +13.
        static let rowsTop: CGFloat = 132
        static let pitch: CGFloat = 64
        static let listTop: CGFloat = 118
        static let coverX: CGFloat = 16
        static let coverSize: CGFloat = 48
        static let coverRadius: CGFloat = 4
        static let textX: CGFloat = 76
        static let textWidth: CGFloat = 402 - 76 - 56
        static let nameTop: CGFloat = 7
        static let likedNameTop: CGFloat = 13
        static let nameSize: CGFloat = 18
        static let nameLineHeight: CGFloat = 22
        static let countTop: CGFloat = 32
        static let countSize: CGFloat = 15
        static let countLineHeight: CGFloat = 18
        static let count = Color(hex: 0xF4F6F7, opacity: 0.62)
        static let markSize: CGFloat = 22
        static let markTop: CGFloat = 13
        /// Check: 12 box, path (2, 6.5) (5, 9.5) (10, 3), stroke 2, #0B0C0D on the accent.
        static let checkBox: CGFloat = 12
        static let checkStroke: CGFloat = 2
        static let checkInk = Color(hex: 0x0B0C0D)
        /// Done: (149, 714.6), 103.6 x 47.5, radius 24, AppAccent, 18 bold #0B0C0D.
        static let doneX: CGFloat = 149
        static let doneTop: CGFloat = 714.6
        static let doneWidth: CGFloat = 103.6
        static let doneHeight: CGFloat = 47.5
        static let doneRadius: CGFloat = 24
        static let doneSize: CGFloat = 18
    }

    // MARK: Now Playing "..." popover (0.16.0, NowPlayingMenu board), on the Now Playing screen.

    enum NowPlayingMenu {
        /// (187, 64.5), 200 x 86, radius 30; fill rgba(32,32,30,0.78) over the blur, 1 pt border
        /// white 14%; black 45% behind.
        static let x: CGFloat = 187
        static let y: CGFloat = 64.5
        static let width: CGFloat = 200
        static let height: CGFloat = 86
        static let radius: CGFloat = 30
        static let scrim: Double = 0.45
        /// Items: columns at x 24 and 124 (70 wide), top 20; icon 24 in a 28 high box; text 14 /
        /// line 17, 6 below, centred, two lines.
        static let columnX: [CGFloat] = [24, 124]
        static let columnWidth: CGFloat = 70
        static let itemTop: CGFloat = 20
        static let iconBox: CGFloat = 28
        static let textGap: CGFloat = 6
        static let textSize: CGFloat = 14
        static let lineHeight: CGFloat = 17
        /// 0.18.0: Go to album / Go to artist as a second row, 72 below the first (same columns);
        /// the popover grows by that much.
        static let rowPitch: CGFloat = 72
        static let twoRowHeight: CGFloat = 86 + 72
    }

    // MARK: Create sheet (CreatePlaylist / CreatePlaylistTyping), inside the sheet

    enum Create {
        /// Sheet: full width from y 62 to the bottom, top radius 40; black above it.
        static let sheetTop: CGFloat = 62
        static let sheetHeight: CGFloat = 874 - 62
        static let radius: CGFloat = 40
        /// #3F3F3F -> #2B2B2B (45%) -> #1C1C1E.
        static let stops: [Gradient.Stop] = [
            .init(color: Color(hex: 0x3F3F3F), location: 0),
            .init(color: Color(hex: 0x2B2B2B), location: 0.45),
            .init(color: Color(hex: 0x1C1C1E), location: 1),
        ]
        /// X: 24 pt box at (358, 20) inside (centre 370, 94 on the screen), stroke 2, white.
        static let closeX: CGFloat = 358
        static let closeTop: CGFloat = 20
        static let closeSize: CGFloat = 24
        static let closeStroke: CGFloat = 2
        /// Title: top 162, 20 bold, line 26, centred.
        static let titleTop: CGFloat = 162
        static let titleSize: CGFloat = 20
        static let titleLineHeight: CGFloat = 26
        /// Name: top 261, 34 bold, line 44, centred in x 40 ... 361.6.
        static let fieldX: CGFloat = 40
        static let fieldWidth: CGFloat = 321.6
        static let fieldTop: CGFloat = 261
        static let fieldSize: CGFloat = 34
        static let fieldLineHeight: CGFloat = 44
        /// Placeholder grey #8E8E8E; typed text white.
        static let placeholder = Color(hex: 0x8E8E8E)
        static let typed = Color.white
        /// Caret 3 x 40, radius 1.5, top 263 (2 below the field's top), AppAccent.
        static let caretWidth: CGFloat = 3
        static let caretHeight: CGFloat = 40
        static let caretTopInField: CGFloat = 2
        /// Underline: (40, 312.5), 321.6 x 1.5, white 45%.
        static let underlineTop: CGFloat = 312.5
        static let underlineHeight: CGFloat = 1.5
        static let underline = Color.white.opacity(0.45)
        /// Create: (144, 347), 113.7 x 57, radius 28.5, AppAccent, 19 bold #0B0C0D.
        static let createX: CGFloat = 144
        static let createTop: CGFloat = 347
        static let createWidth: CGFloat = 113.7
        static let createHeight: CGFloat = 57
        static let createRadius: CGFloat = 28.5
        static let createTextSize: CGFloat = 19
        static let createInk = Color(hex: 0x0B0C0D)
    }
}

private extension Color {
    /// sRGB colour from 0xRRGGBB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity)
    }
}
