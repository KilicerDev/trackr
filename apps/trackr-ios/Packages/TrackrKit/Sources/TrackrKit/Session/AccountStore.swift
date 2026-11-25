//
//  The signed-in workspaces: one entry per trackr server, plus which one is
//  active. Tokens live in the Keychain (KeychainStore); everything else is
//  here so a switcher can list workspaces without touching the network.
//
//  UserDefaults keys and the Account JSON shape match the old
//  trackr-mobile-ios app — see KeychainStore for why.
//

import CryptoKit
import Foundation

public struct Account: Codable, Equatable, Identifiable, Sendable {
    public var host: URL
    /// Server branding name, cached for the switcher.
    public var name: String?
    public var logoURL: URL?
    /// False until the instance was asked — distinguishes "no logo" from
    /// "never asked".
    public var brandingKnown = false
    public var lastUsed: Date = .now

    public var id: String { host.absoluteString }

    public var label: String {
        if let name, !name.isEmpty { return name }
        return host.host() ?? host.absoluteString
    }

    public init(host: URL) {
        self.host = host
    }
}

enum AccountStore {
    private static let accountsKey = "trackr.accounts"
    private static let activeKey = "trackr.activeHost"
    private static let lastHostKey = "trackr.serverURL"
    private static var defaults: UserDefaults { .standard }

    static var accounts: [Account] {
        get {
            guard let data = defaults.data(forKey: accountsKey) else { return [] }
            return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: accountsKey) }
    }

    static var activeHost: URL? {
        get { defaults.url(forKey: activeKey) }
        set { defaults.set(newValue, forKey: activeKey) }
    }

    /// Sign-in prefill: the last host used, kept across sign-out on purpose.
    static var lastHost: URL? {
        get { defaults.url(forKey: lastHostKey) }
        set { defaults.set(newValue, forKey: lastHostKey) }
    }

    /// Insert-or-replace by host, keeping cached branding when the new entry
    /// has none (a re-sign-in shouldn't blank the logo).
    static func upsert(_ account: Account) {
        var list = accounts
        guard let index = list.firstIndex(where: { $0.host == account.host }) else {
            accounts = list + [account]
            return
        }
        var next = account
        let existing = list[index]
        if next.name == nil { next.name = existing.name }
        if !next.brandingKnown {
            next.logoURL = existing.logoURL
            next.brandingKnown = existing.brandingKnown
        }
        list[index] = next
        accounts = list
    }

    static func update(_ host: URL, _ change: (inout Account) -> Void) {
        var list = accounts
        guard let index = list.firstIndex(where: { $0.host == host }) else { return }
        change(&list[index])
        accounts = list
    }

    /// Drops the workspace and every per-workspace preference key.
    static func remove(_ host: URL) {
        accounts = accounts.filter { $0.host != host }
        if activeHost == host { activeHost = nil }
        let suffix = ".\(scopeKey(for: host))"
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("trackr.") && key.hasSuffix(suffix) {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Per-workspace keys

    /// Per-workspace preferences (favorites, filters, timer) use keys
    /// suffixed with this short host hash so two servers never share one.
    static func scopeKey(for host: URL) -> String {
        SHA256.hash(data: Data(host.absoluteString.utf8))
            .prefix(8)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    static func scoped(_ key: String, host: URL) -> String {
        "\(key).\(scopeKey(for: host))"
    }
}
