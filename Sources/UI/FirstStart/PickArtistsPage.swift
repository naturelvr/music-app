import SwiftUI

/// "Pick a few artists" (0.53.0): in the first start and from an empty Home.
struct PickArtistsPage: View {
    /// Only in the first start.
    let canSkip: Bool
    /// From Home, the tab bar and the mini player stand where the button would be (0.54.0).
    let lift: CGFloat
    let onBack: () -> Void

    @State private var picker: ArtistPicker
    @FocusState private var isTyping: Bool

    init(services: PageServices, canSkip: Bool, lift: CGFloat, onBack: @escaping () -> Void) {
        self.canSkip = canSkip
        self.lift = lift
        self.onBack = onBack
        _picker = State(initialValue: ArtistPicker(services: services))
    }

    private static let columns = Array(repeating: GridItem(.fixed(ArtistFace.size), spacing: 19, alignment: .top),
                                       count: ArtistPicking.columns)

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    FirstStartTitle(title: FirstStartStrings.artistsTitle, line: FirstStartStrings.popular)
                    field
                        .padding(.top, 16)
                    artists
                        .padding(.top, 22)
                }
                .padding(.top, 122)
                .padding(.bottom, 180 + lift)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.immediately)
            .scrollIndicators(.hidden)
            .hidesSystemTopBlur()
            .ignoresSafeArea()

            TopBlur()
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0), .init(color: .black, location: 0.4)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: HomeValues.canvasWidth, height: 158 + lift)
                .offset(y: 716 - lift)
                .allowsHitTesting(false)
            WideButton(title: FirstStartStrings.next(with: picker.page.picked.count), isOn: picker.canGoOn) {
                picker.keep()
                onBack()
            }
            .offset(y: WideButton.top - lift)
            PageBackButton(action: onBack)
            if canSkip { SkipButton(action: onBack) }
        }
        .firstStartPage()
        .task { await picker.loadPopular() }
        .task(id: picker.query) { await picker.search() }
    }

    // MARK: Search

    private var field: some View {
        @Bindable var picker = picker
        return HStack(spacing: SearchValues.Field.gap) {
            TextField(FirstStartStrings.searchArtists, text: $picker.query,
                      prompt: Text(FirstStartStrings.searchArtists).foregroundStyle(HomeValues.Colours.textMain.opacity(0.6)))
                .font(.system(size: 16))
                .frame(maxHeight: .infinity)
                .focused($isTyping)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .tint(AppAccent.color)
            if !picker.query.isEmpty {
                Button {
                    picker.query = ""
                    isTyping = false
                } label: {
                    SymbolIcon(name: AppSymbol.clear, width: SearchValues.ClearButton.iconWidth)
                        .foregroundStyle(HomeValues.Colours.textMain.opacity(SearchValues.ClearButton.opacity))
                        .frame(width: 16, height: 36)
                        .contentShape(Rectangle().inset(by: -14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SearchStrings.clear)
            }
        }
        .padding(.horizontal, SearchValues.Field.innerPadding)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 16)
    }

    // MARK: Artists

    @ViewBuilder
    private var artists: some View {
        if picker.isSearching {
            if let found = picker.found {
                if found.isEmpty { line(FirstStartStrings.noArtists) } else { grid(found) }
            } else if picker.searchFailed {
                line(FirstStartStrings.artistsFailed)
            } else {
                waiting
            }
        } else if picker.page.shown.isEmpty, picker.status == .failed {
            EmptyBlock(title: FirstStartStrings.artistsFailed, text: HomeStrings.loadFailedDetail, button: HomeStrings.retry) {
                Task { await picker.loadPopular() }
            }
            .padding(.top, 76)
        } else if picker.status == .loading {
            waiting
        } else {
            grid(picker.page.shown)
        }
    }

    private func grid(_ artists: [BrowseArtist]) -> some View {
        LazyVGrid(columns: Self.columns, spacing: 26) {
            ForEach(artists) { artist in
                let isPicked = picker.page.isPicked(artist.id)
                Button {
                    isTyping = false
                    withAnimation(.snappy(duration: 0.3)) { picker.tap(artist) }
                } label: {
                    ArtistFace(artist: artist, isPicked: isPicked)
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .frame(width: HomeValues.canvasWidth)
        .animation(.snappy(duration: 0.35), value: artists.map(\.id))
    }

    private var waiting: some View {
        LazyVGrid(columns: Self.columns, spacing: 26) {
            ForEach(0 ..< 12, id: \.self) { _ in ArtistFace(artist: nil, isPicked: false) }
        }
        .frame(width: HomeValues.canvasWidth)
        .accessibilityHidden(true)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(HomeValues.Colours.textSecondary)
            .padding(.horizontal, 20)
    }
}

/// A round photo with the name under it; picked: a ring and a check in the accent colour. nil: still loading.
private struct ArtistFace: View {
    static let size: CGFloat = 108

    let artist: BrowseArtist?
    let isPicked: Bool

    var body: some View {
        VStack(spacing: 10) {
            Group {
                if let artist {
                    CoverArt(url: artist.photoURL.flatMap(URL.init(string:)), size: Self.size)
                } else {
                    Color.white.opacity(HomeValues.Shelf.skeletonFill)
                        .frame(width: Self.size, height: Self.size)
                }
            }
            .clipShape(.circle)
            .overlay {
                if isPicked {
                    Circle()
                        .strokeBorder(AppAccent.color, lineWidth: 2.5)
                        .padding(-3.5)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isPicked {
                    SymbolIcon(name: AppSymbol.check, width: 13, weight: .bold)
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(AppAccent.color, in: .circle)
                        .background { Circle().fill(.black).padding(-3) }
                        .offset(x: 2, y: 2)
                }
            }
            Text(artist?.name ?? " ")
                .font(.system(size: 13.5, weight: .medium))
                .lineLimit(1)
                .frame(width: 128, height: 18)
                .padding(.horizontal, -10)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
