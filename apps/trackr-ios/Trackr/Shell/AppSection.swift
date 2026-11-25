import SwiftUI
import TrackrKit

/// Top-level destinations. The single source for title, icon, grouping and
/// visibility — the shell renders whatever this enum says.
enum AppSection: String, CaseIterable, Identifiable {
    // Declaration order = display order.
    case inbox, tickets, tasks, projects
    case myWeek, notes, wiki, chat
    case settings, search

    enum Group {
        /// Top of the sidebar; the iPhone tab bar shows these directly.
        case primary
        /// Grouped under "Workspace" in the sidebar; behind "More" on iPhone.
        case workspace
        /// Search — rendered with the system search role, not as a list entry.
        case utility
    }

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .inbox: "Inbox"
        case .tickets: "Tickets"
        case .tasks: "Tasks"
        case .projects: "Projects"
        case .myWeek: "My Week"
        case .notes: "Notes"
        case .wiki: "Wiki"
        case .chat: "Chat"
        case .settings: "Settings"
        case .search: "Search"
        }
    }

    var systemImage: String {
        switch self {
        case .inbox: "tray"
        case .tickets: "lifepreserver"
        case .tasks: "checklist"
        case .projects: "square.stack.3d.up"
        case .myWeek: "calendar"
        case .notes: "note.text"
        case .wiki: "book.closed"
        case .chat: "bubble.left.and.bubble.right"
        case .settings: "gearshape"
        case .search: "magnifyingglass"
        }
    }

    var group: Group {
        switch self {
        case .inbox, .tickets, .tasks, .projects: .primary
        case .myWeek, .notes, .wiki, .chat, .settings: .workspace
        case .search: .utility
        }
    }

    /// Server capabilities decide what a user may see. Until /me has loaded
    /// everything is shown, so the shell doesn't flicker on launch.
    func isVisible(for surfaces: API.Me.Surfaces?) -> Bool {
        guard let surfaces else { return true }
        return switch self {
        case .tickets: surfaces.tickets
        case .tasks, .myWeek: surfaces.tasks
        case .projects: surfaces.projects
        case .notes: surfaces.notes
        case .wiki: surfaces.wiki
        case .chat: surfaces.chat
        case .inbox, .settings, .search: true
        }
    }
}
