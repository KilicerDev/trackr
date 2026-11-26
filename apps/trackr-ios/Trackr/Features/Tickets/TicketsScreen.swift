//
//  Tickets — same frame as Tasks: header with the List/Board switch,
//  filters and "Neues Ticket"; the board (columns, default: status) or
//  the grouped list below. The open ticket shows in TicketPanel.
//

import SwiftUI
import TrackrKit

struct TicketsScreen: View {
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide

    @AppStorage("tickets.layout") private var layout: TaskLayout = .board
    @AppStorage("tickets.grouping") private var grouping: Grouping = .status
    @AppStorage("tickets.hideClosed") private var hideClosed = true
    @AppStorage("tickets.segment") private var segment: TicketSegment = .mine
    @AppStorage("tickets.sort") private var sort: TicketSort = .urgency
    @AppStorage("tickets.filter.statuses") private var statuses = ""
    @AppStorage("tickets.filter.priorities") private var priorities = ""
    @AppStorage("tickets.filter.categories") private var categories = ""
    @AppStorage("tickets.filter.orgs") private var orgs = ""
    @AppStorage("tickets.filter.people") private var people = ""
    @AppStorage("tickets.filter.unassigned") private var unassigned = false
    @State private var sortMenu = false

    @State private var filterMenu = false

    private var store: TicketStore { workspace.tickets }

    var body: some View {
        let tickets = visibleTickets
        // The organization only tells tickets apart when there's more than one.
        let showsOrganization = grouping != .organization && Set(tickets.map(\.orgId)).count > 1
        VStack(alignment: .leading, spacing: isWide ? 20 : 14) {
            header(tickets)
                .padding(.horizontal, isWide ? 8 : 16)
                .padding(.trailing, isWide ? 16 : 0)

            ZStack {
                switch layout {
                case .board:
                    Board(
                        buckets: Bucket.make(tickets, by: grouping, titles: Self.titles(workspace), order: sort.order),
                        reload: reload,
                        addTitle: "Ticket hinzufügen",
                        add: canCreate ? { newTicket($0) } : nil,
                        isSelected: { shell.selectedTicketID == $0.id },
                        select: { ticket in
                            animate(Motion.panel) {
                                shell.selectedTicketID = shell.selectedTicketID == ticket.id ? nil : ticket.id
                            }
                        }
                    ) { ticket, isSelected in
                        TicketCard(ticket: ticket, isSelected: isSelected, showsOrganization: showsOrganization)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
                case .list:
                    TicketListView(tickets: tickets, grouping: grouping, sort: sort, showsOrganization: showsOrganization, reload: reload, add: canCreate ? { newTicket($0) } : nil)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
                stateOverlay(isEmpty: tickets.isEmpty)
            }
            .animation(Motion.respecting(Motion.snappy), value: layout)
            .padding(.trailing, isWide ? 24 : 0)
            .padding(.bottom, isWide ? 24 : 0)
        }
        .task { if store.state == .idle { await store.load(segment: segment) } }
    }

    // MARK: - Header

    @ViewBuilder
    private func header(_ tickets: [API.Ticket]) -> some View {
        let subtitle = TicketFacts.headline(tickets).text
        if isWide {
            HStack(alignment: .center, spacing: 12) {
                ScreenHeader(title: "Tickets", subtitle: subtitle)
                Spacer(minLength: 12)
                controls
                if canCreate {
                    InkButton(title: "Neues Ticket", leadingIcon: "plus", height: 46) { newTicket() }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center) {
                        ScreenHeader(title: "Tickets")
                        Spacer(minLength: 8)
                        WaitingPill(count: TicketFacts.headline(store.tickets).waiting).fixedSize()
                    }
                    Text(subtitle)
                        .font(.geist(15))
                        .foregroundStyle(Palette.secondary)
                        .contentTransition(.numericText())
                }
                HStack(spacing: 8) {
                    controls
                    Spacer(minLength: 0)
                    if canCreate {
                        Button { newTicket() } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Palette.surface)
                                .frame(width: 44, height: 44)
                                .background(Palette.ink, in: .circle)
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Neues Ticket")
                    }
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            SegmentedSwitch(options: [TaskLayout.list, .board], selection: $layout) { $0 == .list ? "List" : "Board" }
                .fixedSize()

            IconButton(systemImage: "arrow.up.arrow.down", size: 44, isActive: sortMenu || sort != .urgency,
                       label: "Sortieren: \(sort.title)") { sortMenu.toggle() }
                .popup(isPresented: $sortMenu, edge: isWide ? .trailing : .leading, width: 250) { TicketSortMenu() }

            Button { filterMenu.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .padding(.leading, 12)
                    Text("\(activeFilterCount)")
                        .font(.geist(13, .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(activeFilterCount)))
                        .foregroundStyle(Palette.limeInk)
                        .frame(minWidth: 32, minHeight: 32)
                        .background(Palette.lime, in: .capsule)
                }
                .padding(.trailing, 6)
                .frame(height: 44)
                .background(filterMenu ? Palette.fillPressed : Palette.fill, in: .capsule)
            }
            .buttonStyle(.press)
            .fixedSize()
            .accessibilityLabel("Filter, \(activeFilterCount) aktiv")
            .popup(isPresented: $filterMenu, edge: isWide ? .trailing : .leading, width: 290) { filterMenuContent }
        }
    }

    private var filterMenuContent: some View {
        TicketFilterMenu(layout: layout)
    }

    // MARK: - States

    @ViewBuilder
    private func stateOverlay(isEmpty: Bool) -> some View {
        if isEmpty {
            switch store.state {
            case .idle, .loading:
                LoadingBoard()
            case .failed(let message):
                EmptyState(icon: "wifi.exclamationmark", title: "Keine Verbindung", message: message,
                           action: ("Erneut versuchen", { Task { await reload() } }))
            case .loaded:
                if !shell.search.isEmpty {
                    EmptyState(icon: "magnifyingglass", title: "Nichts gefunden",
                               message: "Kein Ticket passt zu „\(shell.search)“.")
                } else {
                    EmptyState(icon: "tray", title: "Posteingang leer",
                               message: "Keine offenen Tickets hier.",
                               action: canCreate ? ("Neues Ticket", { newTicket() }) : nil)
                }
            }
        }
    }

    // MARK: - Data

    private var visibleTickets: [API.Ticket] {
        let filters = filterState
        return store.tickets.filter { ticket in
            ticket.matches(search: shell.search) && !(hideClosed && ticket.ticketStatus.isClosed)
                && filters.matches(ticket)
        }
    }

    private var filterState: TicketFilterState {
        TicketFilterState(statuses: StoredSet.decode(statuses), priorities: StoredSet.decode(priorities),
                          categories: StoredSet.decode(categories), orgs: StoredSet.decode(orgs),
                          people: StoredSet.decode(people), unassigned: unassigned)
    }

    /// A narrowed segment, hidden closed tickets and each filter count.
    private var activeFilterCount: Int {
        (store.segment == .all ? 0 : 1) + (hideClosed ? 1 : 0) + filterState.count
    }

    private var canCreate: Bool {
        !(workspace.me?.orgs ?? []).isEmpty && (workspace.me?.capabilities.quickCreate.ticket ?? true)
    }

    private func newTicket(_ kind: GroupKind? = nil) {
        var request = NewTicketRequest()
        switch kind {
        case .organization(let id): request.orgID = id
        case .priority(let priority): request.priority = priority
        case .category(let category): request.category = category
        default: break
        }
        animate(Motion.panel) { shell.newTicket = request }
    }

    private func reload() async {
        await store.load()
    }

    static func titles(_ workspace: Workspace) -> GroupTitles {
        var names = workspace.tickets.organizationNames
        for org in workspace.me?.orgs ?? [] where names[org.id] == nil { names[org.id] = org.name }
        return GroupTitles(users: workspace.tickets.users, organizationNames: names)
    }
}

/// "2 warten auf Antwort" — the tickets counterpart of the today pill.
struct WaitingPill: View {
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Text("\(count)")
                .font(.geist(12.5, .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(count)))
                .foregroundStyle(count > 0 ? Palette.dangerInk : Palette.limeInk)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(count > 0 ? Palette.dangerSoft : Palette.lime, in: .capsule)
            Text(count == 1 ? "wartet auf Antwort" : "warten auf Antwort")
                .font(.geist(13))
                .foregroundStyle(Palette.inkSoft)
                .padding(.trailing, 6)
        }
        .padding(4)
        .background(Palette.fill.opacity(0.9), in: .capsule)
        .animation(Motion.pop, value: count)
    }
}

extension TicketSegment {
    var germanLabel: String {
        switch self {
        case .mine: "Meine Tickets"
        case .watched: "Beobachtet"
        case .all: "Alle Tickets"
        }
    }

    var icon: String {
        switch self {
        case .mine: "person"
        case .watched: "pin"
        case .all: "person.2"
        }
    }
}
