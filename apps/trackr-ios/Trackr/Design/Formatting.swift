import Foundation
import TrackrKit

/// The design's wording for durations and days ("7h 30m", "16. Sep",
/// "30. Sep 2026") — fixed German month abbreviations, no locale dots.
enum Format {
    private static let months = ["Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"]

    /// "30m", "6h", "7h 30m". Zero reads "0m".
    static func duration(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        switch (h, m) {
        case (0, _): return "\(m)m"
        case (_, 0): return "\(h)h"
        default: return "\(h)h \(m)m"
        }
    }

    /// A running clock: "12:04" under an hour, "1:02:09" above.
    static func clock(seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// "16. Sep" — with the year when it isn't this year (or `withYear`).
    static func day(_ date: Date, withYear: Bool = false, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let base = "\(c.day ?? 0). \(months[((c.month ?? 1) - 1) % 12])"
        let thisYear = calendar.component(.year, from: .now)
        return withYear || c.year != thisYear ? "\(base) \(c.year ?? 0)" : base
    }

    static func day(_ string: String?, withYear: Bool = false) -> String? {
        Day.date(from: string).map { day($0, withYear: withYear) }
    }

    static func monthTitle(_ date: Date, calendar: Calendar = .current) -> String {
        let names = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August",
                     "September", "Oktober", "November", "Dezember"]
        let c = calendar.dateComponents([.year, .month], from: date)
        return "\(names[((c.month ?? 1) - 1) % 12]) \(c.year ?? 0)"
    }

    /// "1 Aufgabe" / "4 Aufgaben".
    static func count(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n) \(n == 1 ? one : many)"
    }

    /// "EK" from "Ertugul Kilic".
    static func initials(_ name: String?) -> String {
        let parts = (name ?? "?").split(separator: " ")
        return parts.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}
