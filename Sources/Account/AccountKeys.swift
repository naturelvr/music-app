import Foundation
import Security

/// What Vela shows the server instead of a password (0.54.0). In the iPhone's Keychain, on this iPhone only.
struct AccountKeys: Codable, Equatable, Sendable {
    /// Good for an hour.
    var access: String
    /// Gets the next pair; each works once.
    var refresh: String
    var expires: Date

    init(_ session: ServerSession, now: Date = Date()) {
        access = session.accessToken
        refresh = session.refreshToken
        expires = now.addingTimeInterval(Double(session.expiresIn))
    }

    enum Read {
        case keys(AccountKeys), missing
        /// The iPhone wasn't unlocked since it was started.
        case locked(OSStatus)
    }

    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.naturelvr.musicapp.account", kSecAttrAccount: "vela"]
    }

    static func read() -> Read {
        var query = item
        query[kSecReturnData] = true
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        switch status {
        case errSecSuccess:
            guard let data = found as? Data, let keys = try? JSONDecoder().decode(AccountKeys.self, from: data) else { return .missing }
            return .keys(keys)
        case errSecItemNotFound: return .missing
        default: return .locked(status)
        }
    }

    /// Also with a locked screen: music plays and is saved then.
    @discardableResult
    func save() -> OSStatus {
        guard let data = try? JSONEncoder().encode(self) else { return errSecParam }
        let values: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(Self.item as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        return SecItemAdd(Self.item.merging(values) { $1 } as CFDictionary, nil)
    }

    static func remove() {
        SecItemDelete(item as CFDictionary)
    }
}
