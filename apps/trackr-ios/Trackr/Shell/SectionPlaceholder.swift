import SwiftUI

/// Stand-in for sections that aren't built yet.
struct SectionPlaceholder: View {
    let section: AppSection

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(section.title, systemImage: section.systemImage)
            } description: {
                Text("Coming soon")
            }
            .navigationTitle(section.title)
            .navigationBarTitleDisplayMode(.inline)
            .shellToolbar()
        }
    }
}

#Preview {
    SectionPlaceholder(section: .tickets)
}
