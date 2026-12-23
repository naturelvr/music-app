import Foundation

/// The song lists of the albums and YouTube playlists in Your Library, kept on the phone so they open
/// without internet too (0.43.0): one JSON file per page in Application Support. Only the lists: songs
/// are saved by playing them (`SavedSongs`). `BrowseStore` fills it and reads it when a page can't be
/// loaded.
actor SavedPages {
    static let shared = SavedPages()

    private static let folder = URL.applicationSupportDirectory.appending(path: "SavedPages", directoryHint: .isDirectory)

    func has(_ id: String) -> Bool {
        guard let file = Self.file(id) else { return false }
        return FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
    }

    /// Nil: not kept, or written by a version that kept other things.
    func page<Page: Decodable & Sendable>(_ id: String) -> Page? {
        guard let file = Self.file(id), let data = try? Data(contentsOf: file) else { return nil }
        guard let page = try? JSONDecoder().decode(Page.self, from: data) else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return page
    }

    /// Returns false when it couldn't be written.
    @discardableResult
    func keep(_ page: some Encodable & Sendable, id: String) -> Bool {
        guard let file = Self.file(id) else { return false }
        do {
            try Self.makeFolder()
            try JSONEncoder().encode(page).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Removes the pages that are no longer in Your Library.
    func removeAll(except ids: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where !ids.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Everything here can be fetched again, so it stays out of the phone's own backup.
    private static func makeFolder() throws {
        guard !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var url = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    /// The browse id is the file's name; nil for anything that isn't one.
    private static func file(_ id: String) -> URL? {
        guard BrowseID.isValid(id) else { return nil }
        return folder.appending(path: id + ".json", directoryHint: .notDirectory)
    }
}
