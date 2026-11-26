//
//  Filters and sorting for the Tickets screen — same pattern as Tasks
//  (TaskFilters.swift): stored in UserDefaults, popups read the same keys.
//

import SwiftUI
import TrackrKit

enum TicketSort: String, CaseIterable {
    case urgency, activity, created, priority, subject

    var title: String {
        switch self {
        case .urgency: "Dringlichkeit"
        case .activity: "Letzte Aktivität"
        case .created: "Neueste zuerst"
        case .priority: "Priorität"
        case .subject: "Betreff A–Z"
        }
    }

    var icon: String {
        switch self {
        case .urgency: "flame"
        case .activity: "bubble.left.and.bubble.right"
        case .created: "sparkles"
        case .priority: "chart.bar"
        case .subject: "textformat"
        }
    }

    var order: (API.Ticket, API.Ticket) -> Bool {
        switch self {
        case .urgency:
            return API.Ticket.isMoreUrgent
        case .activity:
            return { a, b in
                let (x, y) = (a.lastMessageAt ?? a.updatedAt ?? "", b.lastMessageAt ?? b.updatedAt ?? "")
                return x != y ? x > y : API.Ticket.isMoreUrgent(a, than: b)
            }
        case .created:
            return { a, b in
                let (x, y) = (a.createdAt ?? "", b.createdAt ?? "")
                return x != y ? x > y : API.Ticket.isMoreUrgent(a, than: b)
            }
        case .priority:
            return { a, b in
                a.ticketPriority.bars != b.ticketPriority.bars ? a.ticketPriority.bars > b.ticketPriority.bars
                    : API.Ticket.isMoreUrgent(a, than: b)
            }
        case .subject:
            return { a, b in a.subject.localizedStandardCompare(b.subject) == .orderedAscending }
        }
    }
}

struct TicketFilterState {
    var statuses: Set<String>
    var priorities: Set<String>
    var categories: Set<String>
    var orgs: Set<String>
    var people: Set<String>
    var unassigned: Bool

    var count: Int {
        [statuses.isEmpty, priorities.isEmpty, categories.isEmpty, orgs.isEmpty, people.isEmpty].count { !$0 }
            + (unassigned ? 1 : 0)
    }

    func matches(_ ticket: API.Ticket) -> Bool {
        let assignees = ticket.assignees ?? []
        return (statuses.isEmpty || statuses.contains(ticket.ticketStatus.rawValue))
            && (priorities.isEmpty || priorities.contains(ticket.ticketPriority.rawValue))
            && (categories.isEmpty || categories.contains(ticket.ticketCategory.rawValue))
            && (orgs.isEmpty || orgs.contains(ticket.orgId))
            && (people.isEmpty || !people.isDisjoint(with: assignees))
            && (!unassigned || assignees.isEmpty)
    }
}

/// "Filter": segment, status, priority, category, organization, person,
/// grouping, hide closed.
struct TicketFilterMenu: View {
    let layout: TaskLayout

    @Environment(Workspace.self) private var workspace
    @AppStorage("tickets.grouping") private var grouping: Grouping = .status
    @AppStorage("tickets.hideClosed") private var hideClosed = true
    @AppStorage("tickets.segment") private var segment: TicketSegment = .mine
    @AppStorage("tickets.filter.statuses") private var statuses = ""
    @AppStorage("tickets.filter.priorities") private var priorities = ""
    @AppStorage("tickets.filter.categories") private var categories = ""
    @AppStorage("tickets.filter.orgs") private var orgs = ""
    @AppStorage("tickets.filter.people") private var people = ""
    @AppStorage("tickets.filter.unassigned") private var unassigned = false

    private var store: TicketStore { workspace.tickets }

    var body: some View {
        FittingScroll {
            VStack(alignment: .leading, spacing: 2) {
                PopupHeader(title: "Anzeigen")
                ForEach(TicketSegment.allCases, id: \.self) { option in
                    PopupRow(title: option.germanLabel, isSelected: store.segment == option) {
                        Image(systemName: option.icon).frame(width: 18)
                    } action: {
                        guard option != store.segment else { return }
                        segment = option
                        Task { await store.load(segment: option) }
                    }
                }

                divider
                PopupHeader(title: "Status")
                chips(TicketStatus.allCases.map { ($0.rawValue, $0.label) }, raw: $statuses)

                divider
                PopupHeader(title: "Priorität")
                chips(TaskPriority.ticketCases.reversed().map { ($0.rawValue, $0.label) }, raw: $priorities)

                divider
                PopupHeader(title: "Kategorie")
                chips(TicketCategory.allCases.map { ($0.rawValue, $0.label) }, raw: $categories)

                if orgOptions.count > 1 {
                    divider
                    PopupHeader(title: "Organisation")
                    ForEach(orgOptions, id: \.id) { org in
                        PopupRow(title: org.name, isSelected: StoredSet.decode(orgs).contains(org.id)) {
                            Circle().fill(Color(css: org.color)).frame(width: 8, height: 8).frame(width: 18)
                        } action: {
                            animate(Motion.snappy) { StoredSet.toggle(org.id, in: &orgs) }
                        }
                    }
                }

                divider
                PopupHeader(title: "Person")
                PopupRow(title: "Nicht zugewiesen", isSelected: unassigned) {
                    Image(systemName: "person.crop.circle.badge.questionmark").frame(width: 18)
                } action: {
                    animate(Motion.snappy) { unassigned.toggle() }
                }
                ForEach(peopleOptions, id: \.id) { person in
                    PopupRow(title: person.user.name, isSelected: StoredSet.decode(people).contains(person.id)) {
                        Avatar(user: person.user, size: 20).frame(width: 18)
                    } action: {
                        animate(Motion.snappy) { StoredSet.toggle(person.id, in: &people) }
                    }
                }

                divider
                PopupHeader(title: layout == .board ? "Spalten" : "Gruppieren")
                ForEach([Grouping.organization, .status, .priority, .category, .assignee], id: \.self) { option in
                    PopupRow(title: option.germanLabel, isSelected: grouping == option) {
                        Image(systemName: option.icon).frame(width: 18)
                    } action: {
                        animate(Motion.snappy) { grouping = option }
                    }
                }

                divider
                HStack {
                    Text("Erledigte ausblenden").font(.geist(14.5)).foregroundStyle(Palette.ink)
                    Spacer()
                    ToggleSwitch(isOn: $hideClosed.animation(Motion.snappy))
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 44)

                if hasFilters {
                    divider
                    PopupRow(title: "Filter zurücksetzen", tone: Palette.inkSoft) {
                        Image(systemName: "arrow.counterclockwise").frame(width: 18)
                    } action: {
                        animate(Motion.snappy) { reset() }
                    }
                }
            }
            .padding(6)
        }
    }

    private var divider: some View {
        Divider().overlay(Palette.hairline).padding(.vertical, 4)
    }

    private func chips(_ options: [(String, String)], raw: Binding<String>) -> some View {
        FlowLayout(spacing: 6) {
            ForEach(options, id: \.0) { option in
                let on = StoredSet.decode(raw.wrappedValue).contains(option.0)
                Button {
                    animate(Motion.snappy) { StoredSet.toggle(option.0, in: &raw.wrappedValue) }
                } label: {
                    Text(option.1)
                        .font(.geist(13, .medium))
                        .foregroundStyle(on ? Palette.surface : Palette.inkSoft)
                        .padding(.horizontal, 11)
                        .frame(height: 30)
                        .background(on ? Palette.ink : Palette.fill, in: .capsule)
                }
                .buttonStyle(.press)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private var orgOptions: [(id: String, name: String, color: String?)] {
        var seen: [String: (String, String?)] = [:]
        for ticket in store.tickets where seen[ticket.orgId] == nil {
            seen[ticket.orgId] = (ticket.orgName ?? ticket.orgSlug ?? ticket.orgId, ticket.orgColor)
        }
        return seen.map { ($0.key, $0.value.0, $0.value.1) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var peopleOptions: [(id: String, user: API.DisplayUser)] {
        let ids = Set(store.tickets.flatMap { $0.assignees ?? [] })
        return ids.compactMap { id in store.users[id].map { (id, $0) } }
            .sorted { $0.user.name.localizedStandardCompare($1.user.name) == .orderedAscending }
    }

    private var hasFilters: Bool {
        !statuses.isEmpty || !priorities.isEmpty || !categories.isEmpty || !orgs.isEmpty || !people.isEmpty || unassigned
    }

    private func reset() {
        statuses = ""
        priorities = ""
        categories = ""
        orgs = ""
        people = ""
        unassigned = false
    }
}

struct TicketSortMenu: View {
    @AppStorage("tickets.sort") private var sort: TicketSort = .urgency

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PopupHeader(title: "Sortieren")
            ForEach(TicketSort.allCases, id: \.self) { option in
                PopupRow(title: option.title, isSelected: sort == option) {
                    Image(systemName: option.icon).frame(width: 18)
                } action: {
                    animate(Motion.snappy) { sort = option }
                }
            }
        }
        .padding(6)
    }
}
