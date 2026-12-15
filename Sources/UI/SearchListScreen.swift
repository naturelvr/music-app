import SwiftUI

/// The phase 1 search list, unstyled, kept inside the Search tab until the Search design
/// arrives (Nikola). Same background as Home; leaves room for the dock.
struct SearchListScreen: View {
    let player: Player
    let search: SearchModel
    /// Space kept free at the bottom for the custom dock (0 with the native tab bar).
    let bottomReserve: CGFloat
    let onScroll: (CGFloat, CGFloat) -> Void

    var body: some View {
        @Bindable var search = search

        NavigationStack {
            List(Array(search.results.enumerated()), id: \.element.id) { index, song in
                Button {
                    player.play(search.results, startAt: index, query: search.query)
                } label: {
                    SongRow(song: song, isCurrent: player.nowPlaying?.videoID == song.videoID)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background { HomeBackground().ignoresSafeArea() }
            .overlay { emptyState }
            .navigationTitle("Music App")
            .toolbar {
                if search.status == .loading && !search.results.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { ProgressView() }
                }
            }
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs")
            .autocorrectionDisabled()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { old, new in
                onScroll(old, new)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: bottomReserve)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if search.results.isEmpty {
            switch search.status {
            case .idle:
                ContentUnavailableView("Search for songs", systemImage: "magnifyingglass")
            case .loading:
                ProgressView()
            case .loaded:
                ContentUnavailableView.search(text: search.query)
            case let .failed(message):
                ContentUnavailableView {
                    Label("Search failed", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Retry") { search.retry() }
                }
            }
        } else if case let .failed(message) = search.status {
            // Old results are still shown; say the new search failed.
            VStack {
                Spacer()
                HStack {
                    Text(message).font(.footnote).lineLimit(2)
                    Button("Retry") { search.retry() }.font(.footnote.bold())
                }
                .padding(10)
                .background(.regularMaterial, in: .rect(cornerRadius: 10))
                .padding()
            }
        }
    }
}

private struct SongRow: View {
    let song: Song
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: song.artworkURL, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.body)
                    .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                    .lineLimit(1)
                Text([song.artist, song.duration].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
