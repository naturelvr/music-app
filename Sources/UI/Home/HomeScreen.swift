import SwiftUI
import UIKit

/// Home, built 1:1 from `design/Home-values.md` / `design/Home.dc.html`.
/// Static background, the scrolling sections, and the bottom fade. The dock is not part of
/// this view: the root draws it over every tab.
struct HomeScreen: View {
    let player: Player
    let history: PlayHistory
    /// Scroll offset changes (old, new), for the dock's collapse rules.
    let onScroll: (CGFloat, CGFloat) -> Void

    private typealias V = HomeValues

    var body: some View {
        let recent = history.recentlyPlayed
        let picks = history.quickPicks
        // Playlists arrive with the Library phase; until then the section is hidden.
        let isEmpty = recent.isEmpty && picks.isEmpty

        ZStack(alignment: .topLeading) {
            HomeBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if !recent.isEmpty {
                        sectionTitle(HomeStrings.recentlyPlayed)
                        recentlyPlayed(recent)
                    }
                    if !picks.isEmpty {
                        sectionTitle(HomeStrings.quickPicks)
                        quickPicks(picks)
                    }
                }
                .padding(.top, V.Content.paddingTop)
                .padding(.bottom, V.Content.paddingBottom)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea() // positions are from the screen top (mockup), not the safe area
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                onScroll(old, new)
            }

            if isEmpty {
                Text(HomeStrings.empty)
                    .font(.system(size: V.EmptyState.fontSize, weight: V.EmptyState.fontWeight))
                    .foregroundStyle(V.Colours.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .allowsHitTesting(false)
            }

            HomeBottomFade()
            TopFade()
        }
        .frame(width: V.canvasWidth, height: V.canvasHeight, alignment: .topLeading)
        .clipped()
        // Mockup canvas (402 x 874 = the iPhone 17 screen), anchored top-left in a full-screen frame.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .foregroundStyle(V.Colours.textMain)
    }

    // MARK: - Header

    /// Title only; the profile button lives on Library (Nikola, 15 Dec).
    private var header: some View {
        HStack(spacing: 0) {
            Text(HomeStrings.homeTitle)
                .font(.system(size: V.Header.titleSize, weight: V.Header.titleWeight))
                .tracking(V.Header.titleTracking)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .frame(height: V.Header.height)
        .padding(.horizontal, V.Content.sidePadding)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: V.SectionTitle.fontSize, weight: V.SectionTitle.fontWeight))
            .lineLimit(1)
            .padding(.horizontal, V.Content.sidePadding)
            .padding(.top, V.SectionTitle.marginTop)
            .padding(.bottom, V.SectionTitle.marginBottom)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Recently played

    private func recentlyPlayed(_ songs: [Song]) -> some View {
        typealias R = V.RecentlyPlayed
        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: R.gap) {
                ForEach(songs) { song in
                    Button { play(song, section: QueueContext.recentlyPlayed) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            CoverArt(url: song.artworkURL, size: R.coverSize)
                                .clipShape(.rect(cornerRadius: R.coverRadius))
                                .shadow(color: .black.opacity(R.shadowOpacity), radius: R.shadowRadius, x: 0, y: R.shadowY)
                            Text(song.title)
                                .font(.system(size: R.titleSize, weight: R.titleWeight))
                                .lineLimit(1)
                                .padding(.top, R.titleTop)
                            Text(song.artist)
                                .font(.system(size: R.artistSize))
                                .foregroundStyle(V.Colours.textSecondary)
                                .lineLimit(1)
                                .padding(.top, R.artistTop)
                        }
                        .frame(width: R.cardWidth, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, V.Content.sidePadding)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled() // the cover shadows reach past the row
    }

    // MARK: - Quick picks

    private func quickPicks(_ songs: [Song]) -> some View {
        typealias Q = V.QuickPicks
        let font = UIFont.systemFont(ofSize: Q.titleSize, weight: .semibold)
        let columns = Array(repeating: GridItem(.fixed(Q.tileWidth), spacing: Q.gap, alignment: .leading), count: Q.columns)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: Q.gap) {
            ForEach(songs) { song in
                Button { play(song, section: QueueContext.quickPicks) } label: {
                    HStack(spacing: 0) {
                        CoverArt(url: song.artworkURL, size: Q.coverSize)
                        Text(song.title)
                            .font(.system(size: Q.titleSize, weight: Q.titleWeight))
                            .lineLimit(Q.titleMaxLines)
                            .lineSpacing(Q.titleLineHeight - font.lineHeight)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, Q.titleSidePadding)
                        Spacer(minLength: 0)
                    }
                    .frame(width: Q.tileWidth, height: Q.tileHeight)
                    .background(Q.tileFill)
                    .clipShape(.rect(cornerRadius: Q.tileRadius))
                    .contentShape(.rect(cornerRadius: Q.tileRadius))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, V.Content.sidePadding)
    }

    /// One song with autoplay (0.13.0); the queue's context is the section's name.
    private func play(_ song: Song, section: String) {
        player.playSingle(song, context: section)
    }
}

/// 62 pt fade under the status bar, over the scrolling content of Home, Search and Library.
struct TopFade: View {
    private typealias F = HomeValues.TopFade

    var body: some View {
        LinearGradient(
            colors: [F.colour.opacity(F.topOpacity), F.colour.opacity(F.bottomOpacity)],
            startPoint: .top, endPoint: .bottom)
            .frame(width: HomeValues.canvasWidth, height: F.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The one "N" profile button (glass circle). Tap does nothing yet (reserved for Settings);
/// long press opens the debug screen.
struct ProfileButton: View {
    let onLongPress: () -> Void
    private typealias P = LibraryValues.Profile

    var body: some View {
        Text(LibraryStrings.profileInitial)
            .font(.system(size: P.letterSize, weight: P.letterWeight))
            .foregroundStyle(HomeValues.Colours.textMain)
            .frame(width: P.size, height: P.size)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
            .onLongPressGesture(perform: onLongPress)
            .accessibilityLabel(LibraryStrings.profileLabel)
            .accessibilityAddTraits(.isButton)
    }
}

/// Static background: base, two blurred blobs (CSS blur 80 profile, drawn once), scrim.
struct HomeBackground: View {
    private typealias B = HomeValues.Background

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeValues.Colours.screenBase
            ForEach(Array(B.blobs.enumerated()), id: \.offset) { _, blob in
                let mask = BlurredDisc.mask(diameter: blob.size, sigma: blob.blur)
                Image(decorative: mask.image, scale: BlurredDisc.pixelsPerPoint)
                    .renderingMode(.template)
                    .resizable()
                    .foregroundStyle(blob.colour)
                    .frame(width: mask.side, height: mask.side)
                    .opacity(blob.opacity)
                    .position(x: blob.x + blob.size / 2, y: blob.y + blob.size / 2)
            }
            B.scrim
        }
        .frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 300 pt fade at the bottom: over the list, behind the dock, no touches.
struct HomeBottomFade: View {
    private typealias F = HomeValues.BottomFade

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: F.colour.opacity(F.topOpacity), location: 0),
                .init(color: F.colour.opacity(F.bottomOpacity), location: F.solidFromTop),
                .init(color: F.colour.opacity(F.bottomOpacity), location: 1),
            ],
            startPoint: .top, endPoint: .bottom)
            .frame(width: HomeValues.canvasWidth, height: F.height)
            .offset(y: F.y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Cover art without its own shape: the caller clips it. Plain #121416 until it loads.
struct CoverArt: View {
    let url: URL?
    let size: CGFloat

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            HomeValues.Colours.coverPlaceholder
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .task(id: url) {
            image = nil
            guard let url else { return }
            image = await ArtworkLoader.shared.image(for: url, pixels: Int((size * displayScale).rounded()))
        }
    }
}
