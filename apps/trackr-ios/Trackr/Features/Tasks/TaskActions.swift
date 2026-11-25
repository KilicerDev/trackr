import SwiftUI
import TrackrKit

/// What board, list and their menus may do — supplied by TasksScreen, which
/// owns the store calls and the error alert.
struct TaskActions {
    let setStatus: (TaskStatus, API.Task.ID) -> Void
    let reload: () async -> Void
}

/// Long-press menu on a card or row: move the task to another status.
struct TaskStatusMenu: View {
    let task: API.Task
    let actions: TaskActions

    var body: some View {
        Section("Status") {
            ForEach(TaskStatus.allCases) { status in
                Button {
                    actions.setStatus(status, task.id)
                } label: {
                    if status == task.taskStatus {
                        Label(status.label, systemImage: "checkmark")
                    } else {
                        Text(status.label)
                    }
                }
            }
        }
    }
}
