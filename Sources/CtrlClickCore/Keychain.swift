import Foundation
import Security

/// Les clés API restent dans le trousseau de session du Mac.
public enum Keychain {
    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: AppInfo.bundleID, kSecAttrAccount: account]
    }

    public static func read(_ account: String) -> String? {
        var item: CFTypeRef?
        let search = query(account).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Dit si une clé existe, sans la lire : macOS ne demande donc rien.
    public static func contains(_ account: String) -> Bool {
        SecItemCopyMatching(query(account) as CFDictionary, nil) == errSecSuccess
    }

    public static func save(_ value: String, for account: String) throws {
        let data = Data(value.utf8)
        var status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(account).merging([kSecValueData: data, kSecAttrLabel: "\(AppInfo.name) (\(account))"]) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw EngineError.system(tr("Le trousseau a refusé d'enregistrer la clé.", "The keychain refused to save the key."))
        }
    }

    public static func remove(_ account: String) { SecItemDelete(query(account) as CFDictionary) }
}
