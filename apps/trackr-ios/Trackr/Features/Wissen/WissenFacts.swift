//
//  Wording and small mappings for Wissen: icons from the web's lucide names,
//  meeting period titles, date tiles, the line under a row.
//

import SwiftUI
import TrackrKit

enum WissenScope: String, CaseIterable {
    case notes, meetings, wiki

    var title: String {
        switch self {
        case .notes: "Notizen"
        case .meetings: "Meetings"
        case .wiki: "Wiki"
        }
    }
}

enum WissenFacts {
    /// The web stores lucide icon names; these are their SF Symbol cousins.
    static func symbol(_ lucide: String, isFolder: Bool = false) -> String {
        if isFolder { return "folder" }
        return switch lucide {
        case "book", "book-open": "book.closed"
        case "folder": "folder"
        case "users": "person.2"
        case "list", "list-checks": "list.bullet"
        case "calendar": "calendar"
        case "lightbulb": "lightbulb"
        case "rocket": "paperplane"
        case "star": "star"
        default: "doc.text"
        }
    }

    static func title(_ period: MeetingSection.Period) -> String {
        switch period {
        case .upcoming: "Demnächst"
        case .today: "Heute"
        case .thisWeek: "Diese Woche"
        case .lastWeek: "Letzte Woche"
        case .month(let start): Format.monthTitle(start)
        case .undated: "Ohne Datum"
        }
    }

    /// What "+" names a new note until it gets a real title.
    static let untitled = "Ohne Titel"

    static func displayTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? untitled : trimmed
    }

    /// "zuletzt vor 2 Std" for a list row.
    static func edited(_ iso: String) -> String {
        TicketFacts.relative(Timestamp.date(from: iso)).map { "bearbeitet \($0)" } ?? ""
    }

    /// "Do 27. Nov" for a meeting day.
    static func meetingDay(_ day: String?) -> String? {
        guard let day, let formatted = Format.day(day) else { return nil }
        return "\(WeekFacts.weekday(day)) \(formatted)"
    }

    /// The web link for sharing.
    static func webURL(_ ref: DocumentRef, host: URL) -> URL {
        switch ref {
        case .note(let id): host.appending(path: "notes").appending(path: id)
        case .wiki(let id): host.appending(path: "wiki").appending(path: id)
        }
    }
}
