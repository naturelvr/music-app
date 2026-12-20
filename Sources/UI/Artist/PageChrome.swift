import SwiftUI

/// Pieces shared by the artist, Releases, About, liked-by-artist and album pages (0.18.0).
/// Same buttons, header band and rows as the playlist pages.

private typealias A = ArtistValues
private typealias P = PlaylistValues
private typealias H = HomeValues

/// Header band opacity: 0 -> 1 from `start` over 50 pt of scroll (smoothstep, as the playlists).
func pageBandOpacity(offset: CGFloat, start: Double) -> Double {
    ScrollCollapse.smoothstep((Double(offset) - start) / A.bandFade)
}

/// The playlist pages' bottom fade (`MyPlaylistValues.BottomFade`): 300 pt with the dock
/// expanded, 90 pt collapsed, so no black band sits above the compact bar (b55, Nikola).
struct DockFade: View {
    let collapsed: Bool

    var body: some View {
        typealias F = MyPlaylistValues.BottomFade
        let colour = MyPlaylistValues.Colours.fade
        let height = collapsed ? F.collapsed : F.expanded
        return LinearGradient(stops: [.init(color: colour.opacity(0), location: 0),
                                      .init(color: colour.opacity(F.opacity), location: F.solidFromTop),
                                      .init(color: colour.opacity(F.opacity), location: 1)],
                              startPoint: .top, endPoint: .bottom)
            .frame(width: H.canvasWidth, height: height)
            .offset(y: H.canvasHeight - height)
            .animation(.easeInOut(duration: 0.3), value: collapsed)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Back: glass circle 44 at (16, 62) with the 12 x 20 chevron.
struct PageBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PageChevron()
                .stroke(A.Colours.text, style: StrokeStyle(lineWidth: P.Back.chevronStroke, lineCap: .round, lineJoin: .round))
                .frame(width: P.Back.chevronWidth, height: P.Back.chevronHeight)
                .frame(width: P.Back.size, height: P.Back.size)
                .glassEffect(.regular, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PlaylistStrings.back)
        .offset(x: P.Back.x, y: P.Back.y)
    }
}

/// "...": glass circle at (342, 62), as on the playlist pages. Nothing in it yet (logged).
struct PageMoreButton: View {
    let action: () -> Void

    var body: some View {
        typealias M = QueueValues.Menu
        return Button(action: action) {
            Image(NowPlayingValues.Icon.more)
                .renderingMode(.template)
                .resizable()
                .frame(width: M.iconSize, height: M.iconSize)
                .foregroundStyle(A.Colours.text)
                .frame(width: M.buttonSize, height: M.buttonSize)
                .glassEffect(.regular, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PlaylistStrings.more)
        .offset(x: M.buttonX, y: M.buttonY)
    }
}

private struct PageChevron: Shape {
    func path(in rect: CGRect) -> Path {
        let i = P.Back.chevronStroke / 2
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX - i, y: rect.minY + i))
        p.addLine(to: CGPoint(x: rect.minX + i, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX - i, y: rect.maxY - i))
        return p
    }
}

/// The playlist pages' scrolled header: blurred band 120 high (fading out from 72%) with the
/// small title at 73.
struct PageHeaderBand: View {
    let title: String
    let opacity: Double

    var body: some View {
        typealias Hd = P.Header
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThinMaterial)
            P.Colours.headerTint
            Text(title)
                .font(.system(size: Hd.titleSize, weight: Hd.titleWeight))
                .lineLimit(1)
                .padding(.horizontal, 70)
                .frame(width: H.canvasWidth, height: Hd.titleLineHeight)
                .offset(y: Hd.titleTop)
        }
        .frame(width: H.canvasWidth, height: Hd.height)
        .mask {
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: Hd.maskSolidTo),
                                   .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(opacity < 0.5)
    }
}

/// White toast at y 660 ("Added to your Library").
struct PageToast: View {
    let text: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let text {
                Text(text)
                    .font(.system(size: A.Toast.textSize, weight: .medium))
                    .foregroundStyle(A.Colours.toastInk)
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .frame(width: H.canvasWidth - 2 * A.Toast.side, height: A.Toast.height, alignment: .leading)
                    .background(A.Colours.toastFill, in: .rect(cornerRadius: A.Toast.radius))
                    .offset(x: A.Toast.side, y: A.Toast.top)
                    .transition(.opacity.combined(with: .offset(y: 8)))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .animation(.easeOut(duration: 0.25), value: text)
        .allowsHitTesting(false)
    }
}

/// Shows a toast for 1.8 s; a newer one replaces it.
struct ToastTimer {
    private(set) var text: String?
    private var shown = 0

    mutating func show(_ value: String) -> Int {
        shown += 1
        text = value
        return shown
    }

    mutating func hide(ifStill id: Int) {
        if shown == id { text = nil }
    }
}

/// Glass pill: "Show more", "See discography", "Try again".
struct GlassPill: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: A.Pill.textSize, weight: .semibold))
                .foregroundStyle(A.Colours.text)
                .padding(.horizontal, A.Pill.sidePadding)
                .frame(height: A.Pill.height)
                .glassEffect(.regular, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Section title 22 bold at x 16 (with an optional "Show all" on the right).
struct PageSectionTitle: View {
    let title: String
    var link: String? = nil
    var onLink: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: A.Section.titleSize, weight: A.Section.titleWeight))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let link {
                Button(action: onLink) {
                    Text(link)
                        .font(.system(size: A.Section.linkSize))
                        .foregroundStyle(A.Colours.secondary)
                        .frame(minHeight: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, A.Section.sidePadding)
        .padding(.bottom, A.Section.titleBelow)
    }
}

/// Loading spinner or a failure with "Try again", centred on the page.
struct PageStatus: View {
    let message: String?
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            if let message {
                Text(message)
                    .font(.system(size: 15))
                    .foregroundStyle(A.Colours.secondary)
                    .multilineTextAlignment(.center)
                GlassPill(title: ArtistStrings.tryAgain, action: retry)
            } else {
                ProgressView().tint(A.Colours.text)
            }
        }
        .padding(.horizontal, 40)
        .frame(width: H.canvasWidth, height: H.canvasHeight)
    }
}

/// Shuffle circle, white Play pill and a third circle (Follow / +): the playlist pages' row.
struct PageActionsRow<Third: View>: View {
    let onShuffle: () -> Void
    let onPlay: () -> Void
    @ViewBuilder let third: () -> Third

    var body: some View {
        typealias Ac = P.Actions
        // The playlist row's numbers, moved so the row starts at 0 (circles 2 below the pill's top).
        let pillTop = (A.Actions.height - Ac.playHeight) / 2
        let circleTop = pillTop + (Ac.circleTop - Ac.top)
        return ZStack(alignment: .topLeading) {
            Color.clear
            Button(action: onShuffle) {
                Image(P.Icon.shuffle)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: Ac.shuffleIconWidth, height: Ac.shuffleIconHeight)
                    .frame(width: Ac.circleSize, height: Ac.circleSize)
                    .glassEffect(.regular, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PlaylistStrings.shuffle)
            .offset(x: Ac.shuffleX, y: circleTop)

            Button(action: onPlay) {
                HStack(spacing: Ac.playGap) {
                    Image(P.Icon.play)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: Ac.playIconSize, height: Ac.playIconSize)
                    Text(PlaylistStrings.play)
                        .font(.system(size: Ac.playTextSize, weight: Ac.playTextWeight))
                }
                .foregroundStyle(P.Colours.playInk)
                .frame(width: Ac.playWidth, height: Ac.playHeight)
                .background(P.Colours.playFill, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .offset(x: Ac.playX, y: pillTop)

            third()
                .frame(width: Ac.circleSize, height: Ac.circleSize)
                .offset(x: Ac.downloadX, y: circleTop)
        }
        .frame(width: H.canvasWidth, height: A.Actions.height, alignment: .topLeading)
    }
}

/// Accent circle with a dark tick (liked song, followed artist, saved album).
struct AccentCheck: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(AppAccent.color)
            Path { p in
                p.move(to: CGPoint(x: size * 0.31, y: size * 0.52))
                p.addLine(to: CGPoint(x: size * 0.44, y: size * 0.65))
                p.addLine(to: CGPoint(x: size * 0.69, y: size * 0.38))
            }
            .stroke(A.Colours.chipInk, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

/// A song row (64 pitch): optional number column (Popular), cover 48, title, subtitle with the E
/// badge, the liked check and the dots (song menu).
struct BrowseSongRow: View {
    let song: Song
    var number: Int? = nil
    let subtitle: String
    let isCurrent: Bool
    let isLiked: Bool
    let onPlay: () -> Void
    let onMore: () -> Void

    var body: some View {
        typealias R = A.Rows
        return HStack(spacing: 0) {
            Button(action: onPlay) {
                HStack(spacing: 0) {
                    if let number {
                        Text(String(number))
                            .font(.system(size: R.numberSize))
                            .foregroundStyle(A.Colours.secondary)
                            .frame(width: R.numberWidth)
                            .padding(.leading, R.numberX)
                            .padding(.trailing, R.numberedCoverX - R.numberX - R.numberWidth)
                    } else {
                        Color.clear.frame(width: R.coverX, height: 1)
                    }
                    CoverArt(url: song.artworkURL, size: R.coverSize)
                        .clipShape(.rect(cornerRadius: P.Rows.coverRadius))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(.system(size: R.titleSize))
                            .foregroundStyle(isCurrent ? AppAccent.color : A.Colours.text)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            if song.isExplicit { ExplicitBadge() }
                            Text(subtitle).lineLimit(1)
                        }
                        .font(.system(size: R.subtitleSize))
                        .foregroundStyle(P.Colours.subtitle)
                    }
                    .padding(.leading, R.textGap)
                    Spacer(minLength: 8)
                    if isLiked {
                        AccentCheck(size: R.checkSize)
                            .padding(.trailing, 4)
                            .accessibilityLabel(PlaylistStrings.likedTitle)
                    }
                }
                .frame(height: R.pitch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button(action: onMore) {
                Image(P.Icon.more)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: P.Rows.dotsWidth, height: P.Rows.dotsHeight)
                    .foregroundStyle(P.Colours.dots)
                    .frame(width: R.dotsArea, height: R.dotsArea)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PlaylistStrings.more)
            .padding(.trailing, R.dotsRight)
        }
        .frame(width: H.canvasWidth, height: R.pitch)
    }
}

/// The E badge (as on Search and Liked rows).
struct ExplicitBadge: View {
    var body: some View {
        typealias B = SearchValues.ExplicitBadge
        return Text(SearchStrings.explicitLetter)
            .font(.system(size: B.letterSize, weight: B.letterWeight))
            .foregroundStyle(H.Colours.screenBase)
            .frame(width: B.size, height: B.size)
            .background(H.Colours.textMain.opacity(B.fillOpacity), in: .rect(cornerRadius: B.radius))
            .accessibilityLabel(SearchStrings.explicitLabel)
    }
}

/// A release row: cover 64, optional "Latest release", title, "Single · 2026".
struct ReleaseRow: View {
    let release: BrowseRelease
    var label: String? = nil
    let onTap: () -> Void

    var body: some View {
        typealias R = A.Releases
        return Button(action: onTap) {
            HStack(spacing: 0) {
                CoverArt(url: release.artworkURL.flatMap(URL.init(string:)), size: R.coverSize)
                    .clipShape(.rect(cornerRadius: P.Rows.coverRadius))
                    .padding(.leading, R.coverX)
                VStack(alignment: .leading, spacing: 2) {
                    if let label {
                        Text(label)
                            .font(.system(size: R.labelSize))
                            .foregroundStyle(A.Colours.secondary)
                    }
                    Text(release.title)
                        .font(.system(size: R.titleSize))
                        .lineLimit(1)
                    Text(ArtistStrings.kindYear(release.kind, release.year))
                        .font(.system(size: R.subtitleSize))
                        .foregroundStyle(P.Colours.subtitle)
                        .lineLimit(1)
                }
                .padding(.leading, R.textX - R.coverX - R.coverSize)
                Spacer(minLength: 16)
            }
            .frame(width: H.canvasWidth, height: R.rowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Round artist photo.
struct ArtistPhoto: View {
    let url: String?
    let size: CGFloat

    var body: some View {
        CoverArt(url: url.flatMap(URL.init(string:)), size: size)
            .clipShape(.circle)
    }
}
