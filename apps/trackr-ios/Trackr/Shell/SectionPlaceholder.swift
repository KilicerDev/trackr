import SwiftUI

/// Stand-in for sections that aren't built yet. Already list/detail shaped,
/// so the column behavior (sidebar + list + detail on iPad 13", a single
/// stack on iPhone) can be checked on every device before features exist.
struct SectionPlaceholder: View {
    let section: AppSection

    var body: some View {
        ListDetailSplit {
            ContentUnavailableView {
                Label(section.title, systemImage: section.systemImage)
            } description: {
                Text("Coming soon")
            }
            .navigationTitle(section.title)
        } detail: {
            ContentUnavailableView("Nothing selected", systemImage: "square.dashed")
        }
    }
}

#Preview {
    SectionPlaceholder(section: .tickets)
}
