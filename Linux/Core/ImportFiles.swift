import CVela
import Foundation

/// Opens the files a person picked for Import, or dropped on its page, as `Sources/Import/ImportFiles.swift` on the iPhone: one or
/// several, zipped, or a folder.
enum ImportFiles {
    private static let kinds: Set<String> = ["json", "csv", "zip", "html", "htm", "txt"]

    static func read(_ picked: [URL]) async throws -> ImportFileContents {
        try await Task.detached(priority: .userInitiated) {
            var reader = ImportFileReader(inflate: inflate)
            for url in picked {
                for file in try files(in: url) {
                    reader.add(try Data(contentsOf: file, options: .mappedIfSafe), name: file.lastPathComponent)
                }
            }
            return try reader.finish()
        }.value
    }

    private static func files(in url: URL) throws -> [URL] {
        guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { return [url] }
        let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        return (all?.allObjects as? [URL] ?? []).filter { kinds.contains($0.pathExtension.lowercased()) }
    }

    /// Raw deflate, as in zip files.
    @Sendable private static func inflate(_ packed: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        var unpacked = Data(count: size)
        let count = unpacked.withUnsafeMutableBytes { target in
            packed.withUnsafeBytes { source in
                laptop_inflate(source.bindMemory(to: UInt8.self).baseAddress, Int64(source.count), target.bindMemory(to: UInt8.self).baseAddress, Int64(size))
            }
        }
        guard count == size else { throw ZipFile.Problem.damaged }
        return unpacked
    }
}
