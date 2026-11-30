//
//  Bearer-token storage, one Keychain item per workspace keyed by host.
//
//  Service and account format are identical to the old trackr-mobile-ios
//  app on purpose: once this app ships under the old bundle ID as an
//  update, existing users stay signed in.
//
//  Always the data-protection (iOS-style) keychain: the default on iOS,
//  and on the Mac (Catalyst) it needs the keychain-access-groups
//  entitlement in Trackr.macos.entitlements.
//

import Foundation
import OSLog
import Security

enum KeychainStore {
    private static let service = "dev.kilicer.trackr.session"
    private static let log = Logger(subsystem: "dev.kilicer.trackr", category: "keychain")

    static func token(for host: URL) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: host.absoluteString,
            kSecUseDataProtectionKeychain as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            // Not-found is the normal signed-out case; anything else means
            // the session silently can't persist.
            if status != errSecItemNotFound { log.error("token read failed: \(status)") }
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// `nil` deletes the item.
    static func setToken(_ token: String?, for host: URL) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: host.absoluteString,
            kSecUseDataProtectionKeychain as String: true,
        ]
        let deleted = SecItemDelete(base as CFDictionary)
        if deleted != errSecSuccess, deleted != errSecItemNotFound {
            log.error("token delete failed: \(deleted)")
        }
        guard let token else { return }
        var add = base
        add[kSecValueData as String] = Data(token.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let added = SecItemAdd(add as CFDictionary, nil)
        if added != errSecSuccess { log.error("token write failed: \(added)") }
    }
}
