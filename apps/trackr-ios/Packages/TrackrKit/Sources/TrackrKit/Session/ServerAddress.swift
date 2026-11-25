import Foundation

/// trackr is self-hostable, so there is no default server — the user types
/// one. Mirrors the web repo's server-url.ts normalization: bare hosts get
/// https://, trailing slashes go, a base path stays, and the result must be
/// http(s) with a hostname.
public enum ServerAddress {
    public static func normalize(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://\(text)" }
        while text.hasSuffix("/") { text.removeLast() }
        guard
            let url = URL(string: text),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            url.host() != nil
        else { return nil }
        return url
    }
}
