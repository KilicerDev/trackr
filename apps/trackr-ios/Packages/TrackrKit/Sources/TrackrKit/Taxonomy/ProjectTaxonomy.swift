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
