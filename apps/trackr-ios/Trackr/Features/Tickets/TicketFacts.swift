import Foundation
import TrackrKit

/// Derived facts the ticket screens show: headline counts, relative times,
/// readable system events.
enum TicketFacts {
    struct Headline {
        var open = 0
        var organizations = 0
        var waiting = 0

        /// "6 offene Tickets in 3 Organisationen · 2 warten auf Antwort"
        var text: String {
            var line = "\(Format.count(open, "offenes Ticket", "offene Tickets")) in \(Format.count(organizations, "Organisation", "Organisationen"))"
            if waiting > 0 { line += " · \(waiting) \(waiting == 1 ? "wartet" : "warten") auf Antwort" }
            return line
        }
    }

    static func headline(_ tickets: [API.Ticket]) -> Headline {
        let open = tickets.filter { !$0.ticketStatus.isClosed }
        return Headline(
            open: open.count,
            organizations: Set(open.map(\.orgId)).count,
            waiting: open.count { $0.ticketStatus == .waitingOnAgent }
        )
    }

    /// "gerade eben", "vor 5 Min", "vor 3 Std", "gestern", "16. Sep".
    static func relative(_ date: Date?, now: Date = .now) -> String? {
        guard let date else { return nil }
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "gerade eben" }
        if seconds < 3600 { return "vor \(Int(seconds / 60)) Min" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "vor \(Int(seconds / 3600)) Std" }
        if calendar.isDateInYesterday(date) { return "gestern" }
        return Format.day(date)
    }

    /// "Status: Open → In Progress" for a system message; nil = use its body.
    static func describe(_ meta: API.TicketMessage.Meta?) -> String? {
        guard let meta, let event = meta.event else { return nil }
        func change(_ name: String, _ label: (String) -> String?) -> String? {
            guard let to = meta.to.flatMap(label) else { return nil }
            if let from = meta.from.flatMap(label) { return "\(name): \(from) → \(to)" }
            return "\(name): \(to)"
        }
        return switch event {
        case "status_changed": change("Status") { TicketStatus(rawValue: $0)?.label }
        case "priority_changed": change("Priorität") { TaskPriority(rawValue: $0)?.label }
        case "category_changed": change("Kategorie") { TicketCategory(rawValue: $0)?.label }
        case "assigned": "Verantwortliche geändert"
        case "edited": "Ticket bearbeitet"
        default: nil
        }
    }
}

extension API.Ticket {
    /// Last message, else last update, else creation.
    var lastActivity: Date? {
        Timestamp.date(from: lastMessageAt) ?? Timestamp.date(from: updatedAt) ?? Timestamp.date(from: createdAt)
    }

    /// Open and no staff reply yet — "Wartet auf erste Antwort" (web parity).
    var awaitsFirstResponse: Bool { !ticketStatus.isClosed && firstResponseAt == nil }

    /// High and urgent show as a pill; the rest stay quiet.
    var isPressing: Bool { ticketPriority == .high || ticketPriority == .urgent }
}
