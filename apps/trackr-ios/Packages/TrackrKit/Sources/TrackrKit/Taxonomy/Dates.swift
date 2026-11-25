import Foundation

/// The server sends calendar days as "yyyy-MM-dd" (due, plannedFor). They
/// are days, not instants — always interpreted in the user's calendar.
public enum Day {
    public static func date(from day: String?, calendar: Calendar = .current) -> Date? {
        guard let parts = day?.split(separator: "-").compactMap({ Int($0) }), parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// The server's "yyyy-MM-dd" for a date in the user's calendar.
    public static func string(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Whole days from today to `date`: 0 today, negative when past.
    public static func days(until date: Date, now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }
}

/// Server instants are ISO 8601, with or without fractional seconds.
public enum Timestamp {
    public static func date(from string: String?) -> Date? {
        guard let string else { return nil }
        return (try? Date(string, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)))
            ?? (try? Date(string, strategy: .iso8601))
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
        self = switch Day.days(until: due, now: now, calendar: calendar) {
        case ..<0: .overdue
        case 0: .today
        case 1 ... 3: .soon
        default: .normal
        }
    }
}
