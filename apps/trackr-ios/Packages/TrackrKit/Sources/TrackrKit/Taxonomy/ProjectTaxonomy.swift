/// Mirror of PROJECT_STATUS in web/src/lib/config/taxonomy.ts.
public enum ProjectStatus: String, CaseIterable, Identifiable, Sendable {
    case prospect, planned, active, paused, completed, cancelled, archived

    public var id: Self { self }

    public var label: String {
        switch self {
        case .prospect: "Prospect"
        case .planned: "Planned"
        case .active: "Active"
        case .paused: "Paused"
        case .completed: "Completed"
        case .cancelled: "Cancelled"
        case .archived: "Archived"
        }
    }

    public var colorHex: UInt32 {
        switch self {
        case .prospect: 0xC08BD6
        case .planned: 0x7A9CF0
        case .active: 0x7FC8A9
        case .paused, .archived: 0x9AA4B2
        case .completed: 0x7C9B86
        case .cancelled: 0xEF7A6D
        }
    }
}

// MARK: - Project keys

public enum ProjectKey {
    /// The web's suggestion while typing a name: one word → its first five
    /// letters, several → their initials ("Kunden Portal Relaunch" → "KPR").
    public static func suggest(from name: String) -> String {
        // Like the web: drop everything but A–Z, 0–9 and spaces ("H&G" → "HG").
        let cleaned = name.uppercased().filter { ($0.isLetter && $0.isASCII) || $0.isNumber || $0 == " " }
        let parts = cleaned.split(separator: " ")
        guard !parts.isEmpty else { return "" }
        if parts.count == 1 { return String(parts[0].prefix(5)) }
        return String(parts.compactMap(\.first).prefix(5))
    }

    /// What the server stores: A–Z and 0–9, at most five.
    public static func normalize(_ raw: String) -> String {
        String(raw.uppercased().filter { ($0.isLetter && $0.isASCII) || $0.isNumber }.prefix(5))
    }
}
