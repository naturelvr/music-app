import Foundation

/// Steps into JSON that may have changed its shape: what isn't there is nil, never a crash.
enum ImportJSON {
    typealias Object = [String: Any]

    static func read(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// `path`: names and places ("data", 0, "name").
    static func at(_ node: Any?, _ path: Any...) -> Any? {
        var current = node
        for step in path {
            if let name = step as? String {
                current = (current as? Object)?[name]
            } else if let place = step as? Int, let list = current as? [Any], list.indices.contains(place) {
                current = list[place]
            } else {
                return nil
            }
        }
        return current is NSNull ? nil : current
    }

    /// Text; a number counts, too (songs called "1979" are written as numbers in some files).
    static func text(_ node: Any?) -> String? {
        let text: String
        if let string = node as? String {
            text = string
        } else if let number = plainNumber(node) {
            text = number.stringValue
        } else {
            return nil
        }
        let trimmed = text.replacingOccurrences(of: "\u{A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func number(_ node: Any?) -> Double? {
        plainNumber(node)?.doubleValue ?? (node as? String).flatMap(Double.init)
    }

    static func bool(_ node: Any?) -> Bool? { node as? Bool }

    /// A number, but not true or false.
    private static func plainNumber(_ node: Any?) -> NSNumber? {
        guard let number = node as? NSNumber, !isBool(number) else { return nil }
        return number
    }

    private static func isBool(_ number: NSNumber) -> Bool {
        #if canImport(ObjectiveC)
        CFGetTypeID(number) == CFBooleanGetTypeID()
        #else
        String(cString: number.objCType) == "c"
        #endif
    }

    /// Each element of a list, one at a time, so that a file of 100 MB doesn't fill the memory and a damaged
    /// place costs one element, not the file. Nil: an element that can't be read, or an end that is missing.
    /// False when it isn't a list at all.
    @discardableResult
    static func forEach(in data: Data, _ body: (Any?) -> Void) -> Bool {
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
            var place = 0
            if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { place = 3 }
            while place < bytes.count, isSpace(bytes[place]) { place += 1 }
            guard place < bytes.count, bytes[place] == UInt8(ascii: "[") else { return false }
            place += 1
            var start: Int?
            var depth = 0
            var inText = false
            func element(until end: Int) {
                guard let from = start else { return }
                pooled {
                    let piece = Data(bytes[from..<end])
                    body(read(piece))
                }
                start = nil
            }
            while place < bytes.count {
                let byte = bytes[place]
                if inText {
                    if byte == UInt8(ascii: "\\") {
                        place += 1
                    } else if byte == UInt8(ascii: "\"") {
                        inText = false
                    }
                } else {
                    switch byte {
                    case UInt8(ascii: "\""):
                        inText = true
                        if start == nil { start = place }
                    case UInt8(ascii: "{"), UInt8(ascii: "["):
                        if start == nil { start = place }
                        depth += 1
                    case UInt8(ascii: "}"):
                        depth -= 1
                    case UInt8(ascii: "]"):
                        if depth == 0 {
                            element(until: place)
                            return true
                        }
                        depth -= 1
                    case UInt8(ascii: ",") where depth == 0:
                        element(until: place)
                    default:
                        if start == nil, !isSpace(byte) { start = place }
                    }
                }
                place += 1
            }
            // The file ends in the middle.
            if start != nil { body(nil) }
            return true
        }
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 32 || (9...13).contains(byte) }

    static func pooled(_ work: () -> Void) {
        #if canImport(ObjectiveC)
        autoreleasepool(invoking: work)
        #else
        work()
        #endif
    }
}
