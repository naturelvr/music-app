import Foundation
import Observation

/// Settings > Storage (0.23.0): what "Cache" counts and "Clear cache" removes: covers (disk),
/// moving covers (0.46.0), the saved Home, the lyrics and saved songs (0.32.0). Never playlists, likes, history, the play log or the queue
/// (those live in Application Support, not here).
enum AppCache {
    /// Bytes on disk, measured off the main thread.
    static func size() async -> Int {
        let covers = ArtworkLoader.shared.diskBytes
        let files = await Task.detached(priority: .utility) {
            fileBytes(HomeFeedStore.cacheURL) + fileBytes(Mixes.cacheURL) + folderBytes(LyricsCache.cacheFolder)
                + folderBytes(SavedSongs.folder) + folderBytes(MovingCovers.folder)
        }.value
        return covers + files
    }

    static func clear() async {
        ArtworkLoader.shared.clear()
        await SavedSongs.shared.clear()
        await MovingCovers.shared.clear()
        await OfflineMode.shared.savedSongsChanged()
        await Task.detached(priority: .utility) {
            let manager = FileManager.default
            try? manager.removeItem(at: HomeFeedStore.cacheURL)
            try? manager.removeItem(at: Mixes.cacheURL)
            try? manager.removeItem(at: LyricsCache.cacheFolder)
        }.value
    }

    /// The size both Settings and Storage show, so clearing on Storage updates Settings too.
    @MainActor
    @Observable
    final class Usage {
        static let shared = Usage()
        private(set) var bytes: Int?

        func refresh() async {
            bytes = await AppCache.size()
        }

        func clear() async {
            await AppCache.clear()
            await refresh()
        }

        /// "84 MB", or "…" while measuring.
        var text: String { bytes.map(AppCache.text) ?? "…" }
    }

    /// "84 MB", "Zero KB".
    static func text(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private static func fileBytes(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private static func folderBytes(_ url: URL) -> Int {
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total = 0
        for case let file as URL in files { total += fileBytes(file) }
        return total
    }
}
