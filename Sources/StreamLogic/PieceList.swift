import Foundation

/// Turns the index at the start of one of YouTube's audio files into an HLS playlist of its pieces
/// (about 10 seconds each). Given the plain file, AVPlayer loads most of it before the first sound,
/// which takes seconds on a slow network; with a playlist it starts after the first piece.
struct PieceList: Equatable, Sendable {
    struct Piece: Equatable, Sendable {
        let offset: Int
        let length: Int
        let seconds: Double
    }

    /// Bytes before the index: what a decoder needs to know before any piece.
    let headerLength: Int
    let pieces: [Piece]

    var seconds: Double { pieces.reduce(0) { $0 + $1.seconds } }

    /// `start` is the file from its first byte to at least the end of the index. Nil when the index
    /// is missing, incomplete, or doesn't match a file of `fileLength` bytes.
    init?(start: Data, fileLength: Int) {
        let bytes = [UInt8](start)
        var offset = 0
        while let box = Self.box(in: bytes, at: offset) {
            if box.type == "sidx" {
                guard offset > 0, offset + box.length <= bytes.count,
                      let pieces = Self.pieces(in: bytes, at: offset, length: box.length),
                      let last = pieces.last, last.offset + last.length == fileLength else { return nil }
                headerLength = offset
                self.pieces = pieces
                return
            }
            guard box.type != "moof", box.type != "mdat" else { return nil }
            offset += box.length
        }
        return nil
    }

    /// A finished playlist whose pieces are all parts of the file at `url`.
    func playlist(url: URL) -> String {
        let link = url.absoluteString
        let longest = pieces.map(\.seconds).max() ?? 0
        var lines = [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-TARGETDURATION:\(Int(longest.rounded(.up)))",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-PLAYLIST-TYPE:VOD",
            "#EXT-X-INDEPENDENT-SEGMENTS",
            "#EXT-X-MAP:URI=\"\(link)\",BYTERANGE=\"\(headerLength)@0\"",
        ]
        for piece in pieces {
            lines.append("#EXTINF:\(piece.seconds),")
            lines.append("#EXT-X-BYTERANGE:\(piece.length)@\(piece.offset)")
            lines.append(link)
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Reading

    private static func number(_ bytes: [UInt8], _ offset: Int, _ count: Int) -> Int? {
        guard offset >= 0, offset + count <= bytes.count else { return nil }
        let value = bytes[offset..<(offset + count)].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return Int(exactly: value)
    }

    private static func box(in bytes: [UInt8], at offset: Int) -> (type: String, length: Int)? {
        guard let length = number(bytes, offset, 4), length >= 8, offset + 8 <= bytes.count else { return nil }
        return (String(decoding: bytes[(offset + 4)..<(offset + 8)], as: UTF8.self), length)
    }

    /// The index box ("sidx", ISO 14496-12): a timescale, then the size and duration of each piece.
    private static func pieces(in bytes: [UInt8], at start: Int, length: Int) -> [Piece]? {
        guard let version = number(bytes, start + 8, 1), version <= 1,
              let timescale = number(bytes, start + 16, 4), timescale > 0 else { return nil }
        let wide = version == 1 ? 8 : 4
        // Earliest time, then the distance from the index to the first piece.
        guard let gap = number(bytes, start + 20 + wide, wide), gap < 1 << 40 else { return nil }
        let countAt = start + 20 + 2 * wide + 2
        guard let count = number(bytes, countAt, 2), count > 0,
              countAt + 2 + count * 12 <= start + length else { return nil }

        var offset = start + length + gap
        var pieces: [Piece] = []
        pieces.reserveCapacity(count)
        for index in 0..<count {
            let entry = countAt + 2 + index * 12
            // The top bit marks an index of indexes, which YouTube's songs don't use.
            guard let size = number(bytes, entry, 4), size > 0, size < 1 << 31,
                  let ticks = number(bytes, entry + 4, 4), ticks > 0 else { return nil }
            pieces.append(Piece(offset: offset, length: size, seconds: Double(ticks) / Double(timescale)))
            offset += size
        }
        return pieces
    }
}
