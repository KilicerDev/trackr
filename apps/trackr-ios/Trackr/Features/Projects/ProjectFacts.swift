import SwiftUI
import TrackrKit

/// Numbers and wording the project screens print.
enum ProjectFacts {
    struct Progress {
        var done = 0
        var total = 0
        var open = 0
        var inProgress = 0
        var overdue = 0
        /// Longest overdue, in days.
        var overdueDays = 0

        var share: Double { total == 0 ? 0 : Double(done) / Double(total) }
        var percent: Int { Int((share * 100).rounded()) }
    }

    /// Cancelled tasks don't count; done ones count as done.
    static func progress(_ tasks: [API.Task]) -> Progress {
        var p = Progress()
        for task in tasks where task.taskStatus != .cancelled {
            p.total += 1
            if task.taskStatus == .done { p.done += 1; continue }
            p.open += 1
            if task.taskStatus == .inProgress { p.inProgress += 1 }
            if let days = task.overdueDays {
                p.overdue += 1
                p.overdueDays = max(p.overdueDays, days)
            }
        }
        return p
    }

    /// Open tasks, most pressing first: overdue, then by due date, then key.
    static func openTasks(_ tasks: [API.Task]) -> [API.Task] {
        tasks.filter { !$0.taskStatus.isClosed }.sorted { a, b in
            let oa = a.overdueDays ?? -1, ob = b.overdueDays ?? -1
            if oa != ob { return oa > ob }
            switch (a.due, b.due) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.key.localizedStandardCompare(b.key) == .orderedAscending
            }
        }
    }

    /// "Aktiv", "Pausiert", …
    static func statusLabel(_ status: ProjectStatus) -> String {
        switch status {
        case .prospect: "Anfrage"
        case .planned: "Geplant"
        case .active: "Aktiv"
        case .paused: "Pausiert"
        case .completed: "Abgeschlossen"
        case .cancelled: "Abgebrochen"
        case .archived: "Archiviert"
        }
    }

    static func roleLabel(_ role: String) -> String {
        switch role {
        case "project.manager": "Leitung"
        case "project.viewer": "Lesend"
        default: "Mitglied"
        }
    }

    /// "KW 48" for a Monday "yyyy-MM-dd".
    static func weekLabel(_ monday: String) -> String {
        guard let date = Day.date(from: monday) else { return "" }
        return "KW \(Calendar(identifier: .iso8601).component(.weekOfYear, from: date))"
    }

    /// "7,5h" — chart labels, one decimal at most.
    static func hours(_ minutes: Int) -> String {
        let h = Double(minutes) / 60
        if h == h.rounded() { return "\(Int(h))h" }
        return String(format: "%.1fh", h).replacingOccurrences(of: ".", with: ",")
    }

    /// Swatches offered in settings (the design's eight).
    static let colors = ["#9ed9c5", "#c9a2e0", "#a8bcd9", "#e6cf8f", "#e6a7b8", "#c7c0f0", "#efab55", "#9a9a9a"]
}

extension View {
    /// The design's grey-banded card: title row on the band, white body.
    func projectCard<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.geist(15, .semibold)).foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                trailing()
            }
            .padding(.horizontal, 18)
            .frame(height: 48)
            .background(Palette.band)
            self
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.raised)
        }
        .clipShape(.rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.hairline))
    }

    func projectCard(_ title: String) -> some View {
        projectCard(title) { EmptyView() }
    }
}

/// "Alle 8 →" style link in a card header.
struct CardLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold))
            }
            .font(.geist(13, .medium))
            .foregroundStyle(Palette.inkSoft)
        }
        .buttonStyle(.press)
    }
}
