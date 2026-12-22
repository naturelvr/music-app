import Foundation

/// The two kinds of internet address. YouTube signs an audio link for the address that asked for it.
enum IPFamily: String, Sendable, CaseIterable {
    case v4 = "IPv4"
    case v6 = "IPv6"

    /// The family of an address as text, or nil if it is neither.
    init?(address: String) {
        if address.contains(":") {
            self = .v6
        } else if address.split(separator: ".").count == 4 {
            self = .v4
        } else {
            return nil
        }
    }

    /// The family an audio link was made for, from its `ip` parameter.
    init?(link: URL) {
        guard let address = URLComponents(url: link, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "ip" })?.value else { return nil }
        self.init(address: address)
    }
}

/// An HTTP/1.1 answer read from the raw bytes of a connection.
struct HTTPAnswer: Equatable, Sendable {
    let status: Int
    /// Names in lower case.
    let headers: [String: String]
    /// The body so far, with chunked encoding removed.
    let body: Data
    /// Whether the whole body has arrived. False for a body that only ends with the connection.
    let isComplete: Bool

    /// Nil until the whole head has arrived, or if it isn't HTTP.
    init?(_ bytes: Data) {
        guard let headEnd = bytes.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: bytes[bytes.startIndex..<headEnd.lowerBound], encoding: .isoLatin1) else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ")
        guard start.count >= 2, start[0].hasPrefix("HTTP/1."), let status = Int(start[1]) else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        self.status = status
        self.headers = headers

        let rest = bytes[headEnd.upperBound...]
        if headers["transfer-encoding"]?.lowercased().contains("chunked") == true {
            (body, isComplete) = Self.unchunked(rest)
        } else if let length = headers["content-length"].flatMap(Int.init), length >= 0 {
            body = Data(rest.prefix(length))
            isComplete = rest.count >= length
        } else {
            body = Data(rest)
            isComplete = status == 204 || status == 304
        }
    }

    private static func unchunked(_ bytes: Data) -> (Data, Bool) {
        var body = Data()
        var position = bytes.startIndex
        let lineEnd = Data("\r\n".utf8)
        while let end = bytes.range(of: lineEnd, in: position..<bytes.endIndex) {
            let line = String(decoding: bytes[position..<end.lowerBound], as: UTF8.self)
            guard let size = Int(line.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces), radix: 16), size >= 0 else {
                return (body, false)
            }
            if size == 0 { return (body, true) }
            // The chunk and the line end after it.
            guard bytes.endIndex - end.upperBound >= size + 2 else { return (body, false) }
            let chunkEnd = end.upperBound + size
            body.append(bytes[end.upperBound..<chunkEnd])
            position = chunkEnd + 2
        }
        return (body, false)
    }
}
