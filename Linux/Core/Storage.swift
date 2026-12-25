import Foundation

/// Covers (kept by the window's own loader, `Covers` in main.cpp) and lyrics on the disk. Everything here can be fetched again.
enum Storage {
    static func size() -> Int { files().reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) } }

    /// Only the files: the loader expects its folders.
    static func clear() { files().forEach { try? FileManager.default.removeItem(at: $0) } }

    static func text(_ bytes: Int) -> String {
        let megabytes = Double(bytes) / 1_000_000
        return bytes == 0 ? "0 MB" : megabytes < 10 ? String(format: "%.1f MB", max(megabytes, 0.1)) : "\(Int(megabytes.rounded())) MB"
    }

    private static func files() -> [URL] {
        [URL.cachesDirectory.appending(path: "covers"), LyricsCache.cacheFolder].flatMap { folder in
            FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])?
                .compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true } ?? []
        }
    }
}
