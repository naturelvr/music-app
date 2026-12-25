import Foundation

/// What may be typed on the account pages (0.54.0). Pure; tested on Ubuntu.
enum AccountRules {
    static let minPassword = 8
    /// The server takes no longer ones.
    static let maxPassword = 72
    static let codeLength = 6
    /// Between two codes to the same address.
    static let codeWait = 60

    /// Without the spaces a keyboard adds; nil: this can't be an address.
    static func email(_ typed: String) -> String? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard text.count <= 254, parts.count == 2, !parts[0].isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let labels = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }), labels[labels.count - 1].count >= 2 else { return nil }
        return text
    }

    /// Counted in bytes at the top end, as the server does.
    static func isPassword(_ typed: String) -> Bool {
        typed.count >= minPassword && typed.utf8.count <= maxPassword
    }

    /// The digits of what was typed or pasted.
    static func code(_ typed: String) -> String {
        String(typed.compactMap { $0.wholeNumberValue }.filter { (0...9).contains($0) }.prefix(codeLength).map { Character(String($0)) })
    }

    /// Seconds until a code can be sent again.
    static func wait(since sent: Date, for seconds: Int = codeWait, now: Date) -> Int {
        min(max(Int((sent.addingTimeInterval(Double(seconds)).timeIntervalSince(now)).rounded(.up)), 0), max(seconds, 0))
    }

    /// "0:42"
    static func clock(_ seconds: Int) -> String {
        "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)"
    }
}
