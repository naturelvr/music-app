import CVela
import Foundation

// What the server's syncing functions are asked (`Server/sync.sql`), and how parts travel.

extension ServerCall {
    /// A server that knows no syncing yet says 400: there are no such columns.
    static let syncLibrary = ServerCall(method: "GET", path: "rest/v1/libraries",
                                        query: [URLQueryItem(name: "select", value: "syncs,number")], isSignedIn: true)
    static let savedLibrary = ServerCall(method: "GET", path: "rest/v1/libraries",
                                         query: [URLQueryItem(name: "select", value: "saved_at")], isSignedIn: true)
    static let startSyncing = ServerCall(path: "rest/v1/rpc/start_syncing", body: [:], isSignedIn: true)

    /// `column`: where a part's number stands, "number" or, before syncing, "saved_at".
    func selecting(_ columns: String) -> ServerCall {
        var call = self
        call.query = query.map { $0.name == "select" ? URLQueryItem(name: "select", value: columns) : $0 }
        return call
    }

    static func sync(_ parts: [(name: String, data: String?, on: Int)], device: UUID) -> ServerCall {
        ServerCall(path: "rest/v1/rpc/sync_parts", body: [
            "device": .text(device.uuidString.lowercased()),
            "parts": .list(parts.map { ["name": .text($0.name), "data": $0.data.map(Value.text) ?? .null, "on": .text(String($0.on))] }),
        ], isSignedIn: true)
    }
}

/// The queue on the server (`Server/queue.sql`).
struct SavedQueue: Decodable, Sendable {
    let device: String
    let started: Int
    let version: UUID
    let data: String
    let place: String
}

extension ServerCall {
    static let queue = ServerCall(method: "GET", path: "rest/v1/queues",
                                  query: [URLQueryItem(name: "select", value: "device,started,version,data,place")], isSignedIn: true)

    /// `data` nil: only the place is another.
    static func saveQueue(device: String, started: Int, version: UUID, data: String?, place: String) -> ServerCall {
        ServerCall(path: "rest/v1/rpc/save_queue", body: [
            "device": .text(device), "started": .text(String(started)), "version": .text(version.uuidString.lowercased()),
            "data": data.map(Value.text) ?? .null, "place": .text(place),
        ], isSignedIn: true)
    }
}

/// As on the iPhone (`LibraryKeeper`): text packed, pictures as they are, both as base64.
enum Packing {
    static func isPicture(_ name: String) -> Bool { name == LibraryParts.photo || LibraryParts.coverID(name) != nil }

    static func pack(_ name: String, _ data: Data) -> String {
        guard !isPicture(name) else { return data.base64EncodedString() }
        return (through(laptop_pack, data) ?? data).base64EncodedString()
    }

    static func unpack(_ name: String, _ text: String) -> Data? {
        guard let data = Data(base64Encoded: text) else { return nil }
        // As on the iPhone: what isn't packed is taken as it is.
        return isPicture(name) ? data : through(laptop_unpack, data) ?? data
    }

    private static func through(_ work: (UnsafePointer<UInt8>?, Int64, UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?) -> Int64, _ data: Data) -> Data? {
        var out: UnsafeMutablePointer<UInt8>?
        let size = data.withUnsafeBytes { work($0.bindMemory(to: UInt8.self).baseAddress, Int64(data.count), &out) }
        guard size >= 0, let out else { return nil }
        return Data(bytesNoCopy: out, count: Int(size), deallocator: .free)
    }

    static func sha256(_ data: Data) -> Data {
        var out = [UInt8](repeating: 0, count: 32)
        data.withUnsafeBytes { laptop_sha256($0.bindMemory(to: UInt8.self).baseAddress, Int64(data.count), &out) }
        return Data(out)
    }
}

extension SyncValue {
    /// With a label: `Data` can be encoded too, and would come out as a text.
    init?(of value: some Encodable) { self.init(try? JSONEncoder().encode(value)) }
}
