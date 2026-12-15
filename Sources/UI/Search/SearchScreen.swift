import SwiftUI
import UIKit

/// The Search tab, built 1:1 from `design/Search.dc.html`: a glass field that scrolls with the
/// results, song rows under it, nothing else (no idle page, no recents, no Cancel).
/// Search itself is the phase 1 `SearchModel` (debounce, cancel, cache), unchanged.
struct SearchScreen: View {
    let player: Player
    let search: SearchModel
    let likes: LikedSongs
    /// True while the Search tab is the one shown: the field takes focus and the keyboard opens.
    let isActive: Bool
    let onScroll: (CGFloat, CGFloat) -> Void

    @FocusState private var fieldFocused: Bool
    @State private var keyboardHeight: CGFloat = 0

    private typealias V = SearchValues
    private typealias H = HomeValues

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    field
                    content
                }
                .padding(.top, V.Content.paddingTop)
                // With the keyboard up the last rows must still scroll clear of it.
                .padding(.bottom, max(V.Content.paddingBottom, keyboardHeight))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                onScroll(old, new)
            }

            HomeBottomFade()
            TopFade()
        }
        .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
        .clipped()
        .ignoresSafeArea()
        .foregroundStyle(H.Colours.textMain)
        .onAppear { if isActive { fieldFocused = true } }
        .onChange(of: isActive) { _, active in fieldFocused = active }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardHeight = max(0, H.canvasHeight - frame.minY)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
    }

    // MARK: Field

    private var field: some View {
        @Bindable var search = search
        typealias F = V.Field
        return HStack(spacing: F.gap) {
            TextField(SearchStrings.placeholder, text: $search.query,
                      prompt: Text(SearchStrings.placeholder)
                          .foregroundStyle(H.Colours.textMain.opacity(F.placeholderOpacity)))
            .font(.system(size: F.textSize))
            .foregroundStyle(H.Colours.textMain)
            .focused($fieldFocused)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            .tint(H.Colours.tabSelected)

            if !search.query.isEmpty {
                clearButton
            }
        }
        .padding(.horizontal, F.innerPadding)
        .frame(height: F.height)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, F.sideMargin)
    }

    /// Clears the text; the keyboard stays open.
    private var clearButton: some View {
        typealias C = V.ClearButton
        return Button {
            search.query = ""
            fieldFocused = true
        } label: {
            ZStack {
                Circle().fill(H.Colours.textMain.opacity(C.fillOpacity))
                Image(V.Icon.clear)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: C.crossSize, height: C.crossSize)
                    .foregroundStyle(H.Colours.screenBase)
            }
            .frame(width: C.size, height: C.size)
            // Bigger touch area without moving the drawn circle.
            .frame(width: C.size, height: V.Field.height)
            .contentShape(Rectangle().inset(by: -(C.hitSize - C.size) / 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SearchStrings.clear)
    }

    // MARK: Results

    @ViewBuilder
    private var content: some View {
        if search.query.isEmpty {
            EmptyView()
        } else if case let .failed(message) = search.status {
            messageLine(message, retry: true)
            results
        } else if search.results.isEmpty && search.status == .loaded {
            messageLine(SearchStrings.noResults, retry: false)
        } else {
            results
        }
    }

    private var results: some View {
        LazyVStack(alignment: .leading, spacing: V.Results.gap) {
            ForEach(search.results) { song in
                SearchRow(song: song, liked: likes.isLiked(song.videoID),
                          onPlay: { play(song) }, onLike: { likes.toggle(song) })
            }
        }
        .padding(.top, V.Results.marginTop)
    }

    private func messageLine(_ text: String, retry: Bool) -> some View {
        typealias M = V.Message
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text)
                .foregroundStyle(H.Colours.textSecondary)
            if retry {
                Button(SearchStrings.retry) { search.retry() }
                    .buttonStyle(.plain)
                    .foregroundStyle(H.Colours.tabSelected)
            }
        }
        .font(.system(size: M.fontSize))
        .padding(.horizontal, M.sidePadding)
        .padding(.top, M.marginTop)
    }

    /// Single song, no queue (same as Home). The keyboard closes.
    private func play(_ song: Song) {
        fieldFocused = false
        player.play([song], startAt: 0)
    }
}

/// One result row: 48 pt, whole row plays; the like circle toggles Liked songs; dots are inert.
private struct SearchRow: View {
    let song: Song
    let liked: Bool
    let onPlay: () -> Void
    let onLike: () -> Void

    private typealias V = SearchValues
    private typealias R = SearchValues.Row
    private typealias H = HomeValues

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onPlay) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    CoverArt(url: song.artworkURL, size: R.coverSize)
                        .clipShape(.rect(cornerRadius: R.coverRadius))
                        .offset(x: R.paddingLeft)
                    Text(song.title)
                        .font(.system(size: R.titleSize))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: R.textWidth, height: R.titleLineHeight, alignment: .leading)
                        .offset(x: R.textX, y: R.titleTop)
                    subtitle
                        .frame(width: R.textWidth, height: R.subtitleLineHeight, alignment: .leading)
                        .clipped()
                        .offset(x: R.textX, y: R.subtitleTop)
                    Image(V.Icon.more)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: V.Dots.width, height: V.Dots.height)
                        .foregroundStyle(H.Colours.textMain.opacity(V.Dots.opacity))
                        .offset(x: V.Dots.x, y: V.Dots.y)
                        .accessibilityHidden(true)
                }
                .frame(width: H.canvasWidth, height: R.height)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)

            likeButton
        }
        .frame(width: H.canvasWidth, height: R.height, alignment: .topLeading)
    }

    private var subtitle: some View {
        typealias B = V.ExplicitBadge
        return HStack(spacing: 0) {
            if song.isExplicit {
                Text(SearchStrings.explicitLetter)
                    .font(.system(size: B.letterSize, weight: B.letterWeight))
                    .foregroundStyle(H.Colours.screenBase)
                    .frame(width: B.size, height: B.size)
                    .background(H.Colours.textMain.opacity(B.fillOpacity), in: .rect(cornerRadius: B.radius))
                    .offset(y: -B.raise)
                    .padding(.trailing, B.marginRight)
                    .accessibilityLabel(SearchStrings.explicitLabel)
            }
            Text(SearchStrings.typeSong)
            if !song.artist.isEmpty {
                Text(SearchStrings.separator)
                    .font(.system(size: R.separatorSize))
                    .offset(y: -R.separatorRaise)
                    .padding(.horizontal, R.separatorMargin)
                Text(song.artist)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(.system(size: R.subtitleSize))
        .foregroundStyle(H.Colours.textSecondary)
        .lineLimit(1)
    }

    private var likeButton: some View {
        typealias L = V.LikeCircle
        return Button(action: onLike) {
            Group {
                if liked {
                    Image(V.Icon.added)
                        .resizable()
                } else {
                    Image(V.Icon.add)
                        .renderingMode(.template)
                        .resizable()
                        .foregroundStyle(H.Colours.textMain.opacity(L.plusOpacity))
                }
            }
            .frame(width: L.size, height: L.size)
            .frame(width: L.hitSize, height: L.hitSize)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(liked ? SearchStrings.unlike : SearchStrings.like)
        // Centre the 44 pt area on the circle's centre (x 377, y 15.7 + 16.5 / 2).
        .offset(x: L.centreX - L.hitSize / 2, y: L.y + L.size / 2 - L.hitSize / 2)
    }
}
