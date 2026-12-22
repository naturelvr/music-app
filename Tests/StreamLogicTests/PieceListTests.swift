import Foundation
import Testing
@testable import StreamLogic

struct PieceListTests {
    private func number(_ value: Int, _ count: Int = 4) -> [UInt8] {
        (0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }

    private func box(_ type: String, _ content: [UInt8]) -> [UInt8] {
        number(content.count + 8) + Array(type.utf8) + content
    }

    private func index(version: Int = 0, gap: Int = 0, pieces: [(size: Int, ticks: Int)]) -> [UInt8] {
        let wide = version == 1 ? 8 : 4
        var content = number(version, 1) + number(0, 3) + number(1) + number(44_100)
        content += number(0, wide) + number(gap, wide) + number(0, 2) + number(pieces.count, 2)
        for piece in pieces { content += number(piece.size) + number(piece.ticks) + number(0x9000_0000) }
        return box("sidx", content)
    }

    private let header: [UInt8] = [0, 0, 0, 12] + Array("ftyp".utf8) + [1, 2, 3, 4]

    @Test(arguments: [0, 1]) func readsThePieces(version: Int) throws {
        let start = header + index(version: version, pieces: [(1000, 441_000), (900, 220_500)])
        let list = try #require(PieceList(start: Data(start), fileLength: start.count + 1900))
        #expect(list.headerLength == 12)
        #expect(list.pieces == [
            .init(offset: start.count, length: 1000, seconds: 10),
            .init(offset: start.count + 1000, length: 900, seconds: 5),
        ])
        #expect(list.seconds == 15)
    }

    @Test func countsAGapAfterTheIndex() throws {
        let start = header + index(gap: 7, pieces: [(1000, 441_000)])
        #expect(try #require(PieceList(start: Data(start), fileLength: start.count + 1007)).pieces[0].offset == start.count + 7)
    }

    @Test func refusesWhatItCannotTrust() {
        let start = header + index(pieces: [(1000, 441_000)])
        let length = start.count + 1000
        #expect(PieceList(start: Data(start), fileLength: length) != nil)
        #expect(PieceList(start: Data(start), fileLength: length + 1) == nil)
        #expect(PieceList(start: Data(start.dropLast()), fileLength: length) == nil)
        #expect(PieceList(start: Data(header), fileLength: length) == nil)
        #expect(PieceList(start: Data("<html>not a song</html>".utf8), fileLength: length) == nil)
        #expect(PieceList(start: Data(), fileLength: 0) == nil)
        #expect(PieceList(start: Data(header + index(pieces: [])), fileLength: length) == nil)
        #expect(PieceList(start: Data(header + index(pieces: [(1 << 31 | 1000, 441_000)])), fileLength: length) == nil)
        #expect(PieceList(start: Data(header + box("moof", [0]) + index(pieces: [(1000, 441_000)])), fileLength: length + 9) == nil)
    }

    @Test func writesAPlaylist() throws {
        let start = header + index(pieces: [(1000, 440_320), (900, 220_500)])
        let list = try #require(PieceList(start: Data(start), fileLength: start.count + 1900))
        let link = "https://example.com/videoplayback?a=1&b=2"
        let lines = list.playlist(url: try #require(URL(string: link))).split(separator: "\n").map(String.init)
        #expect(lines.first == "#EXTM3U")
        #expect(lines.contains("#EXT-X-TARGETDURATION:10"))
        #expect(lines.contains("#EXT-X-MAP:URI=\"\(link)\",BYTERANGE=\"12@0\""))
        #expect(lines.contains("#EXT-X-BYTERANGE:1000@\(start.count)"))
        #expect(lines.contains("#EXT-X-BYTERANGE:900@\(start.count + 1000)"))
        #expect(lines.filter { $0 == link }.count == 2)
        #expect(lines.last == "#EXT-X-ENDLIST")
    }
}
