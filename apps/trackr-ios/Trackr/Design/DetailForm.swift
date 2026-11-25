import SwiftUI

/// The Form for an item's detail in the inspector: the iPad panel keeps its
/// system material — the same as the sidebar on the other side — and the
/// sections sit on it as solid cards (white in light mode), so they stand
/// out instead of washing into the glass. (InspectorStack puts the grouped
/// grey behind it in the iPhone sheet, which is white itself.) A row's own
/// `listRowBackground` (e.g. a tinted internal note) still wins.
struct DetailForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form {
            // Modifiers on a Group apply to each section inside it.
            Group { content() }
                .listRowBackground(Color(.secondarySystemGroupedBackground))
        }
        .scrollContentBackground(.hidden)
    }
}
