import SwiftUI
import TrackrKit

/// The task form prefilled from a ticket ("Create Task"). The server carries
/// the checklist and attachments over and leaves an internal note on the
/// ticket; afterwards only the ticket and the new task are refetched.
struct TicketTaskForm: View {
    let ticket: API.Ticket

    @Environment(Workspace.self) private var workspace

    var body: some View {
        TaskFormSheet(
            sourceTicket: SourceTicket(key: ticket.key, organization: ticket.orgName),
            initial: TaskDraft(
                title: ticket.subject,
                description: ticket.description ?? "",
                type: ticket.ticketCategory == .technicalIssue ? .bug
                    : ticket.ticketCategory == .featureRequest ? .feature : .task,
                priority: ticket.ticketPriority,
                assignees: ticket.assignees ?? []
            ),
            candidates: { _ in workspace.tickets.details[ticket.id]?.assignableUsers ?? [] }
        ) { draft in
            guard let projectKey = draft.projectKey else { return }
            let created = try await workspace.tickets.createTask(from: ticket.id, TaskFromTicket(
                title: draft.title, projectKey: projectKey,
                description: draft.description.isEmpty ? nil : draft.description,
                priority: draft.priority, type: draft.type,
                assigneeIds: draft.assignees.isEmpty ? nil : draft.assignees
            ))
            try? await workspace.tasks.refreshDetail(id: created.id)
        }
    }
}
