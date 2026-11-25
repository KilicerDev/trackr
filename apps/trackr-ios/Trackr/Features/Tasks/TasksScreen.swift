//
//  Tasks: list + detail. The reference feature — later sections follow the
//  same shape:
//    <Name>Screen   owns the selection, puts list + detail in ListDetailSplit
//    <Name>List     reads the workspace store, filters, triggers loads
//    <Name>Row      one list row, no logic
//    <Name>Detail   one item, edits go through the store
//

import SwiftUI
import TrackrKit

struct TasksScreen: View {
    @Environment(Workspace.self) private var workspace
    @State private var selection: API.Task.ID?

    var body: some View {
        ListDetailSplit {
            TaskList(selection: $selection)
        } detail: {
            if let selection, workspace.tasks.task(id: selection) != nil {
                TaskDetail(taskID: selection)
                    .id(selection)
            } else {
                ContentUnavailableView("No Task Selected", systemImage: "checklist")
            }
        }
    }
}
