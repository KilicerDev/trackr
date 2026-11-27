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
        case .notes: "Wissen"
        case .settings: "Einstellungen"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .tasks: "checklist"
        case .tickets: "ticket"
        case .week: "calendar"
        case .chat: "bubble.left"
        case .projects: "folder"
        case .notes: "books.vertical"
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
    var title: String?
    /// The note (meeting) it comes from; the task lists that meeting.
    var sourceNoteID: String?
}

/// "Offene To-dos als Aufgaben" for a note: the to-dos found, and what ticks
/// and links them in the open editor once the tasks exist.
struct TodoTasksRequest: Identifiable, Equatable {
    let id = UUID()
    let noteID: String
    var projectKey: String?
    let todos: [EditorCommands.Todo]
    let complete: @MainActor ([EditorCommands.TodoLink]) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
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

/// A document in "Wissen": a note (quick or meeting) or a wiki page.
enum DocumentRef: Hashable {
    case note(String)
    case wiki(String)

    var id: String {
        switch self {
        case .note(let id), .wiki(let id): id
        }
    }
}

/// What "Neues Meeting" starts with (a project's notes tab presets it).
struct NewMeetingRequest: Identifiable, Equatable {
    let id = UUID()
    var projectID: String?
    var taskID: String?
}

/// "Ins Wiki übernehmen" for one of my notes.
struct PublishRequest: Identifiable, Equatable {
    let id = UUID()
    let noteID: String
}

/// A name to type: a new wiki page or folder (in `folderID`).
struct NameRequest: Identifiable, Equatable {
    enum Purpose: Equatable { case newWikiPage, newWikiFolder }
    let id = UUID()
    let purpose: Purpose
    var folderID: String?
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
    var todoTasks: TodoTasksRequest?
    /// "Wiederholen" for a task.
    var repeatEditor: RepeatRequest?
    /// "Abschließen" for a task block on the week grid.
    var finishBlock: FinishBlockRequest?
    var newTicket: NewTicketRequest?
    /// "+ Block" / editing an own block on the week grid.
    var blockEditor: BlockEditorRequest?
    /// The project open in the Projects section (nil = the list).
    var openProjectID: String?
    /// "Zeit buchen" in a project.
    var logTime: LogTimeRequest?
    /// The document open in "Wissen" (nil = the list).
    var openDocument: DocumentRef?
    /// Just created: the document screen focuses its empty title.
    var freshDocument: DocumentRef?
    var newMeeting: NewMeetingRequest?
    var publish: PublishRequest?
    var nameRequest: NameRequest?
    /// An image attachment in the full-window viewer.
    var lightbox: API.Attachment?
    /// A downloaded file in Quick Look.
    var quickLook: URL?
    /// Create forms closed by accident (see DraftShelf).
    @ObservationIgnored let drafts = DraftShelf()
    var isAddingWorkspace = false
    /// "Neues Projekt".
    var isCreatingProject = false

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

    /// Opens a document in Wissen from anywhere (a project's meetings, a new note).
    func showDocument(_ ref: DocumentRef) {
        animate(Motion.panel) {
            if section != .notes {
                section = .notes
                search = ""
                isSearching = false
            }
            openDocument = ref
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

    /// Jumps to a ticket from elsewhere (a `!` reference in a comment).
    func showTicket(_ id: String) {
        animate(Motion.panel) {
            section = .tickets
            search = ""
            isSearching = false
            selectedTicketID = id
        }
    }

    /// Opens a project's screen from elsewhere (a `!` reference).
    func showProject(_ id: String) {
        animate(Motion.panel) {
            section = .projects
            search = ""
            isSearching = false
            selectedTaskID = nil
            openProjectID = id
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
            // Same for an open document in Wissen.
            if section == .notes, openDocument != nil {
                animate(Motion.panel) { openDocument = nil }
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
