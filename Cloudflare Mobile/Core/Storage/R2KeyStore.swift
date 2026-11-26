//
//  R2KeyStore.swift
//  Cloudflare Mobile
//
//  R2 access keys live in the Keychain, one pair per Cloudflare account.
//

import Foundation
import Security

enum R2KeyStore {
    private static let account = "r2-credentials"

    private static func service(_ accountID: String) -> String {
        (Bundle.main.bundleIdentifier ?? "com.cloudflare.mobile") + ".r2." + accountID
    }

    static func read(accountID: String) -> R2Credentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(accountID),
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let credentials = try? JSONDecoder().decode(R2Credentials.self, from: data),
              credentials.isComplete
        else { return nil }
        return credentials
    }

    @discardableResult
    static func save(_ credentials: R2Credentials, accountID: String) -> Bool {
        clear(accountID: accountID)
        guard let data = try? JSONEncoder().encode(credentials) else { return false }
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(accountID),
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    static func clear(accountID: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(accountID),
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
