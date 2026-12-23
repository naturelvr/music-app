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

/// Back: glass circle 44 at (16, 62) with the 12 x 20 chevron.
struct PageBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            BackIcon()
                .frame(width: P.Back.size, height: P.Back.size)
                .glassEffect(.regular, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PlaylistStrings.back)
        .offset(x: P.Back.x, y: P.Back.y)
    }
}

/// Share, where the other pages have "..." (artist page, 0.25.0).
struct PageShareButton: View {
    let action: () -> Void

    var body: some View {
        typealias M = QueueValues.Menu
        return Button(action: action) {
            Image(systemName: MenuSymbols.share)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(A.Colours.text)
                // The arrow's box sits low in the symbol: optically centred.
                .offset(y: -1.5)
                .frame(width: M.buttonSize, height: M.buttonSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(QueueStrings.menuShare)
        .offset(x: M.buttonX, y: M.buttonY)
    }
}

/// Apple's back arrow, one size everywhere (0.40.0). Apple sets it a little left of the middle.
struct BackIcon: View {
    var body: some View {
        SymbolIcon(name: AppSymbol.back, width: P.Back.iconWidth, weight: P.Back.iconWeight)
            .foregroundStyle(A.Colours.text)
            .offset(x: P.Back.iconShift)
    }
}

/// The artist pages' scrolled header: the small title with the blur behind it.
struct PageHeaderBand: View {
    let title: String
    let opacity: Double

    var body: some View {
        ScrolledHeader(title: title, reach: opacity, titleOpacity: opacity, fallback: A.Colours.screen)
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
                    PlayGlyph(box: Ac.playIconSize)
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
                .offset(x: Ac.thirdX, y: circleTop)
        }
        .frame(width: H.canvasWidth, height: A.Actions.height, alignment: .topLeading)
    }
}

/// Accent circle with Apple's tick, dark (followed artist, saved album or playlist).
struct AccentCheck: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(AppAccent.color)
            SymbolIcon(name: AppSymbol.check, width: 18)
                .foregroundStyle(A.Colours.chipInk)
        }
        .frame(width: size, height: size)
    }
}

/// The filled star of a liked song in a row (0.41.0; was a tick), in the middle of `box`.
struct LikedMark: View {
    let box: CGFloat

    var body: some View {
        SymbolIcon(name: AppSymbol.starFilled, width: 17)
            .foregroundStyle(AppAccent.color)
            .frame(width: box, height: box)
            .accessibilityElement()
            .accessibilityLabel(PlaylistStrings.likedTitle)
    }
}

/// A song row (64 pitch): optional number column (Popular), cover 48, title, subtitle, the
/// liked star and the dots (song menu).
struct BrowseSongRow: View {
    let song: Song
    var number: Int? = nil
    let subtitle: String
    let isCurrent: Bool
    let isLiked: Bool
    let onPlay: () -> Void
    /// Behind the dots and on touch and hold.
    let menu: SongMenu

    var body: some View {
        typealias R = A.Rows
        return HStack(spacing: 0) {
            Button { OfflineMode.shared.tap(song.videoID, onPlay) } label: {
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
                        Text(subtitle)
                            .font(.system(size: R.subtitleSize))
                            .foregroundStyle(P.Colours.subtitle)
                            .lineLimit(1)
                    }
                    .padding(.leading, R.textGap)
                    Spacer(minLength: 8)
                    if isLiked {
                        LikedMark(box: R.starBox)
                            .padding(.trailing, 4)
                    }
                }
                .frame(height: R.pitch)
                .opacity(OfflineMode.shared.opacity(song.videoID, isCurrent: isCurrent))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .holdMenu(menu)
            SongDotsMenu(menu: menu, colour: P.Colours.dots, width: R.dotsArea, height: R.dotsArea)
                .padding(.trailing, R.dotsRight)
        }
        .frame(width: H.canvasWidth, height: R.pitch)
        .linkAhead(song.videoID)
    }
}

extension View {
    /// The name of an album or playlist on its page, centred at `top`. A long one takes two lines (0.43.0):
    /// the first goes up over the cover, so nothing below moves. Longer than that it ends in "...".
    func pageTitle(inset: CGFloat, lineHeight: CGFloat, top: CGFloat) -> some View {
        lineLimit(2)
            .truncationMode(.tail)
            .multilineTextAlignment(.center)
            .padding(.horizontal, inset)
            .frame(width: HomeValues.canvasWidth)
            .frame(minHeight: lineHeight)
            // Outside the frame above: else that one is only a line high, with two lines in its middle (0.44.0).
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: lineHeight, alignment: .bottom)
            .offset(y: top)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A release row: cover 64, optional "Latest release", title, "Single · 2026". Touch and hold: the
/// album's menu.
struct ReleaseRow: View {
    let release: BrowseRelease
    var label: String? = nil
    let menu: PageMenu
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
        .holdMenu(menu)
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
