import SwiftUI
import TrackrKit

/// Top-level destinations: the rail on wide windows, the dock on phones.
enum AppSection: String, CaseIterable, Identifiable {
    case home, tasks, tickets, week, chat, projects, notes, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .home: "Übersicht"
        case .tasks: "Tasks"
        case .tickets: "Tickets"
        case .week: "Meine Woche"
        case .chat: "Chat"
        case .projects: "Projekte"
        case .notes: "Notizen"
        case .settings: "Einstellungen"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .tasks: "checkmark.square"
        case .tickets: "tray"
        case .week: "calendar"
        case .chat: "bubble.left"
        case .projects: "folder"
        case .notes: "doc.text"
        case .settings: "gearshape"
        }
    }

    /// Server capabilities decide what a user may see; until /me loaded
    /// everything shows, so the rail doesn't flicker on launch.
    func isVisible(for surfaces: API.Me.Surfaces?) -> Bool {
        guard let surfaces else { return true }
        return switch self {
        case .tasks, .week: surfaces.tasks
        case .tickets: surfaces.tickets
        case .projects: surfaces.projects
        case .notes: surfaces.notes
        case .chat: surfaces.chat
        case .home, .settings: true
        }
    }
}

/// What a "new task" modal starts with (a column's project or status).
struct NewTaskRequest: Identifiable, Equatable {
    let id = UUID()
    var projectKey: String?
    var status: TaskStatus?
}

/// What a "new ticket" modal starts with (a column's organization,
/// priority or category).
struct NewTicketRequest: Identifiable, Equatable {
    let id = UUID()
    var orgID: String?
    var priority: TaskPriority?
    var category: TicketCategory?
}

/// What "Zeit buchen" starts with.
struct LogTimeRequest: Identifiable, Equatable {
    let id = UUID()
    var projectID: String
    var taskID: String?
}

/// Window-wide UI state: section, search, the open task, modals.
@Observable @MainActor
final class ShellModel {
    var section: AppSection = .tasks
    var search = ""
    var isSearching = false
    /// The task in the detail panel (Tasks section).
    var selectedTaskID: String?
    /// The ticket in the detail panel (Tickets section).
    var selectedTicketID: String?
    var newTask: NewTaskRequest?
    var newTicket: NewTicketRequest?
    /// "+ Block" / editing an own block on the week grid.
    var blockEditor: BlockEditorRequest?
    /// The project open in the Projects section (nil = the list).
    var openProjectID: String?
    /// "Zeit buchen" in a project.
    var logTime: LogTimeRequest?
    /// An image attachment in the full-window viewer.
    var lightbox: API.Attachment?
    /// A downloaded file in Quick Look.
    var quickLook: URL?
    var isAddingWorkspace = false

    /// Whatever the current section shows in the detail panel.
    var panelItem: PanelItem? {
        switch section {
        case .tasks, .week, .projects: selectedTaskID.map(PanelItem.task)
        case .tickets: selectedTicketID.map(PanelItem.ticket)
        default: nil
        }
    }

    func closePanel() {
        animate(Motion.panel) {
            switch section {
            case .tasks, .week, .projects: selectedTaskID = nil
            case .tickets: selectedTicketID = nil
            default: break
            }
        }
    }

    /// Jumps to a task from elsewhere (a ticket's linked task).
    func showTask(_ id: String) {
        animate(Motion.panel) {
            section = .tasks
            search = ""
            isSearching = false
            selectedTaskID = id
        }
    }

    func open(_ section: AppSection) {
        guard section != self.section else {
            // Tapping Projects again leaves an open project for the list.
            if section == .projects, openProjectID != nil {
                animate(Motion.panel) {
                    openProjectID = nil
                    selectedTaskID = nil
                }
            }
            return
        }
        animate(Motion.snappy) {
            self.section = section
            search = ""
            isSearching = false
        }
    }
}

enum PanelItem: Hashable {
    case task(String)
    case ticket(String)
}

extension EnvironmentValues {
    /// Wide window (iPad, unfolded Duo): rail, side panel, centered modals.
    @Entry var isWide = false
}
