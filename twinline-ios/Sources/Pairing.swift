import Foundation
import Security

struct Pairing {
    var id: String
    var psk: Data
    var androidName: String?
}

/// The pairing secret lives in the Keychain; the rest is plain preferences.
enum PairingStore {
    private static let service = "app.twinline.phone"
    private static let pskAccount = "psk"
    private static let defaults = UserDefaults.standard

    static func save(_ pairing: Pairing) {
        keychainSet(pairing.psk, account: pskAccount)
        defaults.set(pairing.id, forKey: "pairing.id")
        defaults.set(pairing.androidName, forKey: "pairing.name")
    }

    static func load() -> Pairing? {
        guard let psk = keychainGet(account: pskAccount),
              psk.count == 32,
              let id = defaults.string(forKey: "pairing.id")
        else { return nil }
        return Pairing(id: id, psk: psk, androidName: defaults.string(forKey: "pairing.name"))
    }

    static func clear() {
        keychainDelete(account: pskAccount)
        defaults.removeObject(forKey: "pairing.id")
        defaults.removeObject(forKey: "pairing.name")
    }

    // MARK: Keychain

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func keychainSet(_ data: Data, account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
        var add = baseQuery(account: account)
        add[kSecValueData as String] = data
        // Readable after the first unlock so the link can resume in the background.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    private static func keychainGet(account: String) -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func keychainDelete(account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }
}

/// Parses the QR code that the Android app shows:
/// {"v":1,"id":"<uuid>","key":"<base64url, 32 bytes, no padding>","svc":"<uuid>","name":"<model>"}
enum PairingQR {
    private struct Payload: Decodable {
        let v: Int
        let id: String
        let key: String
        let name: String?
    }

    static func parse(_ text: String) -> Pairing? {
        guard let data = text.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.v == Wire.version,
              let key = decodeBase64URL(payload.key),
              key.count == 32
        else { return nil }
        return Pairing(id: payload.id, psk: key, androidName: payload.name)
    }

    private static func decodeBase64URL(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s.append("=") }
        return Data(base64Encoded: s)
    }
}
