import SwiftUI

/// The list/detail container every section uses inside the shell.
///
/// The shell's tab sidebar already has its own toggle, so this split keeps
/// the list column pinned and drops its own sidebar button — otherwise iPad
/// shows two toggles, one of them hidden under the floating tab bar.
/// On compact width it collapses to a plain navigation stack.
struct ListDetailSplit<List: View, Detail: View>: View {
    @ViewBuilder var list: List
    @ViewBuilder var detail: Detail

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            list
                .toolbar(removing: .sidebarToggle)
                // Wider than the 320pt default so rows keep one meta line.
                .navigationSplitViewColumnWidth(min: 340, ideal: 400, max: 480)
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
    }
}
