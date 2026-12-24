import Foundation
import Testing
@testable import PlaylistLogic

@Suite("Files with a second copy (0.42.0)")
@MainActor
struct SafeFileTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("safe-file-\(UUID().uuidString)")

    private func open() -> SafeFile<[String]> { SafeFile(folder: folder, name: "likes") }
    private var main: URL { folder.appendingPathComponent("likes.json") }
    private var copy: URL { folder.appendingPathComponent("likes.copy.json") }

    private func saved(_ url: URL) -> [String]? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String].self, from: $0) }
    }

    private func put(_ text: String, in url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func keptAside() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("-unreadable-") }
    }

    private func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    @Test("Nothing saved yet: nil, and saving works")
    func first() {
        defer { cleanUp() }
        let file = open()
        #expect(file.load() == nil)
        #expect(file.note == "no file yet")
        file.save(["a"])
        file.finishWriting()
        #expect(saved(main) == ["a"])
        #expect(saved(copy) == ["a"])
    }

    @Test("Read off the main thread: the same as always")
    func later() async throws {
        defer { cleanUp() }
        let empty = open()
        let nothing = await empty.loadLater()
        #expect(nothing == nil)
        #expect(empty.note == "no file yet")

        try put(#"["a","b"]"#, in: main)
        let file = open()
        let found = await file.loadLater()
        #expect(found == ["a", "b"])
        #expect(!file.isWaiting)
        file.finishWriting()
        #expect(saved(copy) == ["a", "b"])

        try put("{ broken", in: main)
        let second = open()
        let kept = await second.loadLater()
        #expect(kept == ["a", "b"])
        second.finishWriting()
        #expect(saved(main) == ["a", "b"])
        #expect(try keptAside().count == 1)
    }

    @Test("Many quick changes: the last one stays, in both files")
    func order() {
        defer { cleanUp() }
        let file = open()
        _ = file.load()
        for i in 1...200 { file.save(["\(i)"]) }
        file.finishWriting()
        #expect(saved(main) == ["200"])
        #expect(saved(copy) == ["200"])
        #expect(open().load() == ["200"])
    }

    @Test("A file from before second copies gets its copy at the first start")
    func firstCopy() throws {
        defer { cleanUp() }
        try put(#"["a","b"]"#, in: main)
        let file = open()
        #expect(file.load() == ["a", "b"])
        #expect(file.note == "loaded")
        file.finishWriting()
        #expect(saved(copy) == ["a", "b"])
    }

    @Test("Damaged, cut short or empty: the copy is used, written back, and the damaged file is kept",
          arguments: ["not json", #"["a","#, ""])
    func damaged(text: String) throws {
        defer { cleanUp() }
        try put(text, in: main)
        try put(#"["a","b"]"#, in: copy)
        let file = open()
        #expect(file.load() == ["a", "b"])
        #expect(!file.isWaiting)
        file.finishWriting()
        #expect(saved(main) == ["a", "b"])
        let aside = try #require(try keptAside().first)
        #expect(try String(contentsOf: folder.appendingPathComponent(aside), encoding: .utf8) == text)
    }

    @Test("Gone: the copy is used and written back")
    func gone() throws {
        defer { cleanUp() }
        try put(#"["a"]"#, in: copy)
        let file = open()
        #expect(file.load() == ["a"])
        file.finishWriting()
        #expect(saved(main) == ["a"])
        #expect(try keptAside().isEmpty)
    }

    @Test("A damaged copy doesn't matter and is repaired")
    func damagedCopy() throws {
        defer { cleanUp() }
        try put(#"["a"]"#, in: main)
        try put("not json", in: copy)
        let file = open()
        #expect(file.load() == ["a"])
        file.finishWriting()
        #expect(saved(copy) == ["a"])
    }

    @Test("Both damaged: nil, both kept aside, saving works")
    func bothDamaged() throws {
        defer { cleanUp() }
        try put("x", in: main)
        try put("y", in: copy)
        let file = open()
        #expect(file.load() == nil)
        #expect(!file.isWaiting)
        #expect(try keptAside().count == 2)
        file.save(["new"])
        file.finishWriting()
        #expect(saved(main) == ["new"])
    }

    /// A folder in the file's place: it is there, but can't be opened as a file.
    @Test("There, but it can't be opened: nothing is written until it can")
    func locked() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: main, withIntermediateDirectories: true)
        let file = open()
        #expect(file.load() == nil)
        #expect(file.isWaiting)
        file.save(["new"])
        file.finishWriting()
        #expect(saved(copy) == nil)
        #expect(try keptAside().isEmpty)

        try FileManager.default.removeItem(at: main)
        try put(#"["a"]"#, in: main)
        #expect(file.load() == ["a"])
        #expect(!file.isWaiting)
        file.save(["a", "b"])
        file.finishWriting()
        #expect(saved(main) == ["a", "b"])
    }

    @Test("It can't be opened, but the copy can: the copy is used")
    func lockedWithCopy() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: main, withIntermediateDirectories: true)
        try put(#"["a"]"#, in: copy)
        let file = open()
        #expect(file.load() == ["a"])
        file.finishWriting()
        #expect(saved(main) == ["a"])
    }
}
