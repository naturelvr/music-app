import Foundation

/// Any JSON. The merging looks at saved parts this way, so that it needs no types of the app and keeps fields a newer
/// version wrote.
enum SyncValue: Hashable, Sendable, Codable {
    case null
    case yes(Bool)
    case whole(Int)
    case number(Double)
    case text(String)
    case list([SyncValue])
    case object([String: SyncValue])

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let text = try? value.decode(String.self) {
            self = .text(text)
        } else if let yes = try? value.decode(Bool.self) {
            self = .yes(yes)
        } else if let whole = try? value.decode(Int.self) {
            self = .whole(whole)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let list = try? value.decode([SyncValue].self) {
            self = .list(list)
        } else {
            self = .object(try value.decode([String: SyncValue].self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case let .yes(yes): try value.encode(yes)
        case let .whole(whole): try value.encode(whole)
        case let .number(number): try value.encode(number)
        case let .text(text): try value.encode(text)
        case let .list(list): try value.encode(list)
        case let .object(object): try value.encode(object)
        }
    }

    init?(_ data: Data?) {
        guard let data, let value = try? JSONDecoder().decode(SyncValue.self, from: data) else { return nil }
        self = value
    }

    /// The same contents always give the same bytes.
    var data: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)) ?? Data()
    }

    // MARK: Looking inside

    var object: [String: SyncValue]? { if case let .object(object) = self { object } else { nil } }
    var list: [SyncValue]? { if case let .list(list) = self { list } else { nil } }
    var text: String? { if case let .text(text) = self { text } else { nil } }
    var double: Double? {
        switch self {
        case let .whole(whole): Double(whole)
        case let .number(number): number
        default: nil
        }
    }

    /// Nil takes the field away.
    subscript(_ key: String) -> SyncValue? {
        get { object?[key] }
        set {
            var fields = object ?? [:]
            fields[key] = newValue
            self = .object(fields)
        }
    }
}
