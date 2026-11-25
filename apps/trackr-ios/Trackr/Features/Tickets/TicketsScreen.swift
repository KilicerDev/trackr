//
//  Tickets — board/list like Tasks: columns by organization (default) ×
//  rows by status, closed statuses folded. Selecting a ticket opens the
//  conversation (TicketDetail) in the inspector.
//

import SwiftUI
import TrackrKit

struct TicketsScreen: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.horizontalSizeClass) private var sizeClass

    private let settings = BoardSettings(key: "tickets", columns: .organization)
    @State private var search = ""
    @State private var folds = FoldState()
    @SceneStorage("tickets.selection") private var selection: API.Ticket.ID?
    @State private var editError: String?
    /// Ticket a task is being created from. On iPad the form is presented
    /// from here (from inside the inspector it'd be capped to its width);
    /// on iPhone TicketDetail presents it over itself.
    @State private var creatingTaskFrom: API.Ticket.ID?

    private var store: TicketStore { workspace.tickets }

    var body: some View {
        InspectorStack(selection: $selection, isCompact: sizeClass == .compact) {
            let tickets = store.tickets.filter { $0.matches(search: search) }
            let titles = GroupTitles(users: store.users, organizationNames: store.organizationNames)
            Group {
                switch settings.layout {
                case .board:
                    BoardView(items: tickets, columns: settings.columns, rows: settings.rows, titles: titles,
                              folds: $folds, selection: $selection, reload: { await reload() }) { ticket, showStatus, isSelected in
                        TicketCard(ticket: ticket, users: store.users, showStatus: showStatus, isSelected: isSelected)
                    } menu: { statusMenu(for: $0) }
                case .list:
                    GroupedList(items: tickets, grouping: settings.listGroup, titles: titles,
                                folds: $folds, selection: $selection, reload: { await reload() }) { ticket in
                        TicketRow(ticket: ticket, users: store.users)
                    } swipe: { resolveAction(for: $0) } menu: { statusMenu(for: $0) }
                }
            }
            .overlay {
                LoadStateOverlay(state: store.state, isEmpty: tickets.isEmpty, search: search,
                                 noun: "Tickets", emptyImage: "lifepreserver", retry: { await reload() })
            }
            .navigationTitle("Tickets")
            // The section is obvious from the tab/sidebar; the bar keeps only
            // its controls, so they can share the row with the tab bar.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            // The navigation container's background shows behind the bar, so
            // the header has the board's grey instead of a white band. (With
            // the iPad's top tab bar, the strip behind that bar belongs to the
            // system tab container and stays white — no API colors it.)
            .containerBackground(Color(.systemGroupedBackground), for: .navigation)
            .searchable(text: $search, prompt: "Search tickets")
            .searchToolbarBehavior(.minimize)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    BoardOptionsMenu(settings: settings, columnOptions: API.Ticket.columnGroupings,
                                     rowOptions: API.Ticket.rowGroupings) {
                        Picker("Show", selection: segmentBinding) {
                            Text("For Me").tag(TicketSegment.mine)
                            Text("Watched").tag(TicketSegment.watched)
                            Text("All Tickets").tag(TicketSegment.all)
                        }
                        .pickerStyle(.menu)
                    }
                }
            }
            .task { if store.state == .idle { await store.load() } }
        } detail: { id in
            if store.ticket(id: id) != nil { TicketDetail(ticketID: id) { creatingTaskFrom = id } }
        }
        .errorAlert("Couldn't Update Ticket", message: $editError)
        .sheet(item: Binding(get: { creatingTaskFrom.flatMap(store.ticket(id:)) },
                             set: { if $0 == nil { creatingTaskFrom = nil } })) { ticket in
            TicketTaskForm(ticket: ticket)
        }
    }

    // MARK: - Actions

    /// Pull to refresh / "Try Again": the list plus any directory that
    /// failed earlier (project names, assignable people).
    private func reload() async {
        async let directories: Void = workspace.loadDirectoriesIfNeeded()
        await store.load()
        await directories
    }

    private func statusMenu(for ticket: API.Ticket) -> some View {
        ChoiceMenu(title: "Status", options: TicketStatus.allCases, current: ticket.ticketStatus, label: \.label) {
            setStatus($0, ticket)
        }
    }

    private func resolveAction(for ticket: API.Ticket) -> some View {
        let isClosed = ticket.ticketStatus.isClosed
        return Button(isClosed ? "Reopen" : "Resolve", systemImage: isClosed ? "arrow.uturn.backward" : "checkmark") {
            setStatus(isClosed ? .open : .resolved, ticket)
        }
        .tint(isClosed ? .gray : TicketStatus.resolved.color)
    }

    private func setStatus(_ status: TicketStatus, _ ticket: API.Ticket) {
        Task {
            do { try await store.setStatus(status, for: ticket.id) }
            catch { editError = error.localizedDescription }
        }
    }

    private var segmentBinding: Binding<TicketSegment> {
        Binding(get: { store.segment }, set: { segment in Task { await store.load(segment: segment) } })
    }
}
