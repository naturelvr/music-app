import Compression
import Foundation
import UniformTypeIdentifiers

/// Opens the files a person picked for Import (0.49.0): one or several, zipped, or the folder that Files makes
/// out of a zip.
enum ImportFiles {
    static let types: [UTType] = [.zip, .json, .commaSeparatedText, .html, .plainText, .folder]

    static func read(_ picked: [URL]) async throws -> ImportFileContents {
        try await Task.detached(priority: .userInitiated) {
            var reader = ImportFileReader(inflate: inflate)
            for url in picked {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                // Files in iCloud Drive are downloaded first.
                var problem: NSError?
                var failure: (any Error)?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &problem) { readable in
                    do {
                        for file in try files(in: readable) {
                            reader.add(try Data(contentsOf: file, options: .mappedIfSafe), name: file.lastPathComponent)
                        }
                    } catch {
                        failure = error
                    }
                }
                if let error = problem ?? failure { throw error }
            }
            return try reader.finish()
        }.value
    }

    private static func files(in url: URL) throws -> [URL] {
        guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { return [url] }
        let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        return (all?.allObjects as? [URL] ?? []).filter { ["json", "csv", "zip", "html", "htm"].contains($0.pathExtension.lowercased()) }
    }

    /// Raw deflate, as in zip files.
    @Sendable private static func inflate(_ packed: Data, size: Int) throws -> Data {
        var unpacked = Data(count: size)
        let count = unpacked.withUnsafeMutableBytes { target -> Int in
            packed.withUnsafeBytes { source -> Int in
                guard let to = target.bindMemory(to: UInt8.self).baseAddress,
                      let from = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(to, size, from, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard count == size else { throw ZipFile.Problem.damaged }
        return unpacked
    }
}
