import Foundation

/// Reads a table one row at a time (quotes, line breaks inside a field, a mark at the file's start). A row's
/// fields become text only when they are asked for, so a file of 100 MB is no problem.
struct CSVRow {
    fileprivate let bytes: UnsafeRawBufferPointer
    fileprivate let fields: [Range<Int>]

    var count: Int { fields.count }

    /// Empty when the row is too short.
    subscript(_ place: Int?) -> String {
        guard let place, fields.indices.contains(place) else { return "" }
        var range = fields[place]
        let quote = UInt8(ascii: "\"")
        let isQuoted = range.count >= 2 && bytes[range.lowerBound] == quote && bytes[range.upperBound - 1] == quote
        if isQuoted { range = (range.lowerBound + 1)..<(range.upperBound - 1) }
        let text = String(decoding: bytes[range], as: UTF8.self)
        return (isQuoted ? text.replacingOccurrences(of: "\"\"", with: "\"") : text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var texts: [String] { fields.indices.map { self[$0] } }
}

enum CSVRows {
    /// Rows without any text are skipped. `body` returns false to stop.
    static func forEach(in data: Data, _ body: (CSVRow) -> Bool) {
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var place = 0
            if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { place = 3 }
            var fields: [Range<Int>] = []
            var start = place
            var inQuotes = false
            /// False: stop.
            func endRow(at end: Int) -> Bool {
                fields.append(start..<end)
                defer { fields.removeAll(keepingCapacity: true) }
                guard fields.contains(where: { !$0.isEmpty }) else { return true }
                var goOn = true
                ImportJSON.pooled { goOn = body(CSVRow(bytes: bytes, fields: fields)) }
                return goOn
            }
            while place < bytes.count {
                let byte = bytes[place]
                if inQuotes {
                    // A doubled quote closes and opens again.
                    if byte == UInt8(ascii: "\"") { inQuotes = false }
                } else if byte == UInt8(ascii: "\"") {
                    inQuotes = true
                } else if byte == UInt8(ascii: ",") {
                    fields.append(start..<place)
                    start = place + 1
                } else if byte == 10 || byte == 13 {
                    guard endRow(at: place) else { return }
                    if byte == 13, place + 1 < bytes.count, bytes[place + 1] == 10 { place += 1 }
                    start = place + 1
                }
                place += 1
            }
            if start < bytes.count { _ = endRow(at: bytes.count) }
        }
    }

    /// The first row.
    static func header(of data: Data) -> [String] {
        var header: [String] = []
        forEach(in: data) { row in
            header = row.texts
            return false
        }
        return header
    }
}
