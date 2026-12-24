import Foundation

/// The list of files in a zip, and their contents. Unpacking itself is the system's (`inflate`), so this runs in
/// the tests, too. Reads what the three services send: large files (zip64) and zips inside zips.
struct ZipFile {
    enum Problem: Error { case notAZip, damaged, needsPassword, unknownPacking, tooLarge }

    struct Entry: Equatable, Sendable {
        var name: String
        var method: Int
        var flags: Int
        var packedSize: Int
        var size: Int
        fileprivate var headerAt: Int

        var isFolder: Bool { name.hasSuffix("/") }
    }

    /// Raw deflate: the packed bytes and the size they unpack to.
    typealias Inflate = (Data, Int) throws -> Data

    let data: Data
    let entries: [Entry]

    static func isZip(_ data: Data) -> Bool {
        data.starts(with: [0x50, 0x4B, 0x03, 0x04]) || data.starts(with: [0x50, 0x4B, 0x05, 0x06])
    }

    init(_ data: Data) throws {
        guard Self.isZip(data) else { throw Problem.notAZip }
        self.data = data
        entries = try data.withUnsafeBytes { try Self.readEntries(Bytes($0)) }
    }

    func contents(of entry: Entry, limit: Int, inflate: Inflate) throws -> Data {
        guard entry.flags & 1 == 0 else { throw Problem.needsPassword }
        guard entry.size <= limit, entry.packedSize <= limit else { throw Problem.tooLarge }
        let start = try data.withUnsafeBytes { raw -> Int in
            let bytes = Bytes(raw)
            guard try bytes.number(at: entry.headerAt, size: 4) == 0x0403_4B50 else { throw Problem.damaged }
            // The name and the extra field are written again here, with their own lengths.
            return entry.headerAt + 30 + (try bytes.number(at: entry.headerAt + 26, size: 2))
                + (try bytes.number(at: entry.headerAt + 28, size: 2))
        }
        guard start >= 0, start + entry.packedSize <= data.count else { throw Problem.damaged }
        let packed = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + entry.packedSize))
        switch entry.method {
        case 0: return packed
        case 8:
            guard entry.size > 0 else { return Data() }
            let unpacked = try inflate(packed, entry.size)
            guard unpacked.count == entry.size else { throw Problem.damaged }
            return unpacked
        default: throw Problem.unknownPacking
        }
    }

    // MARK: The list at the end of the file

    private struct Bytes {
        let raw: UnsafeRawBufferPointer
        init(_ raw: UnsafeRawBufferPointer) { self.raw = raw }

        /// Little-endian, 2, 4 or 8 bytes.
        func number(at place: Int, size: Int) throws -> Int {
            guard place >= 0, place <= raw.count - size else { throw Problem.damaged }
            var value: UInt64 = 0
            for i in 0..<size { value |= UInt64(raw[place + i]) << UInt64(8 * i) }
            guard let number = Int(exactly: value) else { throw Problem.damaged }
            return number
        }
    }

    private static func readEntries(_ bytes: Bytes) throws -> [Entry] {
        let count = bytes.raw.count
        // The end mark stands last, before a comment of at most 65,535 bytes.
        var end = count - 22
        let earliest = max(0, count - 22 - 65_535)
        while end >= earliest, try bytes.number(at: end, size: 4) != 0x0605_4B50 { end -= 1 }
        guard end >= earliest, end >= 0 else { throw Problem.damaged }
        var number = try bytes.number(at: end + 10, size: 2)
        var place = try bytes.number(at: end + 16, size: 4)
        if end >= 20, try bytes.number(at: end - 20, size: 4) == 0x0706_4B50 {
            let big = try bytes.number(at: end - 12, size: 8)
            guard try bytes.number(at: big, size: 4) == 0x0606_4B50 else { throw Problem.damaged }
            number = try bytes.number(at: big + 32, size: 8)
            place = try bytes.number(at: big + 48, size: 8)
        }
        var entries: [Entry] = []
        for _ in 0..<number {
            guard try bytes.number(at: place, size: 4) == 0x0201_4B50 else { throw Problem.damaged }
            let nameLength = try bytes.number(at: place + 28, size: 2)
            let extraLength = try bytes.number(at: place + 30, size: 2)
            let commentLength = try bytes.number(at: place + 32, size: 2)
            let nameEnd = place + 46 + nameLength
            guard nameEnd + extraLength <= count else { throw Problem.damaged }
            var entry = Entry(name: String(decoding: bytes.raw[(place + 46)..<nameEnd], as: UTF8.self),
                              method: try bytes.number(at: place + 10, size: 2),
                              flags: try bytes.number(at: place + 8, size: 2),
                              packedSize: try bytes.number(at: place + 20, size: 4),
                              size: try bytes.number(at: place + 24, size: 4),
                              headerAt: try bytes.number(at: place + 42, size: 4))
            try readLargeSizes(&entry, bytes, from: nameEnd, to: nameEnd + extraLength)
            entries.append(entry)
            place = nameEnd + extraLength + commentLength
        }
        return entries
    }

    /// Zip64: numbers that don't fit into 4 bytes stand in an extra field, in this order.
    private static func readLargeSizes(_ entry: inout Entry, _ bytes: Bytes, from start: Int, to end: Int) throws {
        let none = 0xFFFF_FFFF
        guard entry.size == none || entry.packedSize == none || entry.headerAt == none else { return }
        var place = start
        while place + 4 <= end {
            let kind = try bytes.number(at: place, size: 2)
            let length = try bytes.number(at: place + 2, size: 2)
            place += 4
            if kind == 1 {
                if entry.size == none { entry.size = try bytes.number(at: place, size: 8); place += 8 }
                if entry.packedSize == none { entry.packedSize = try bytes.number(at: place, size: 8); place += 8 }
                if entry.headerAt == none { entry.headerAt = try bytes.number(at: place, size: 8) }
                return
            }
            place += length
        }
    }
}
