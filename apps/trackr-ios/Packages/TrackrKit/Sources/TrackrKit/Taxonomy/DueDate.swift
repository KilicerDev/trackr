import Foundation

/// The server sends calendar days as "yyyy-MM-dd" (due, plannedFor). They
/// are days, not instants — always interpreted in the user's calendar.
public enum Day {
    public static func date(from day: String?, calendar: Calendar = .current) -> Date? {
        guard let parts = day?.split(separator: "-").compactMap({ Int($0) }), parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

/// How urgent a due date reads (web parity: overdue red, today accent,
/// within 3 days amber).
public enum DueTone: Sendable {
    case overdue, today, soon, normal

    public init(due: Date, isClosed: Bool, now: Date = .now, calendar: Calendar = .current) {
        guard !isClosed else {
            self = .normal
            return
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: due).day ?? 0
        self = switch days {
        case ..<0: .overdue
        case 0: .today
        case 1 ... 3: .soon
        default: .normal
        }
    }
}
