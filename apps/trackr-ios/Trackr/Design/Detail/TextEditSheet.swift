import SwiftUI

/// Sheet for editing a longer text (e.g. a ticket's description), with
/// Cancel / Save. Save is offered only when something changed.
struct TextEditSheet: View {
    let title: LocalizedStringKey
    let text: String
    let save: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $draft)
                .focused($isFocused)
                .padding(.horizontal, 12)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            save(draft.trimmingCharacters(in: .whitespacesAndNewlines))
                            dismiss()
                        }
                        .disabled(draft == text)
                    }
                }
        }
        .onAppear {
            draft = text
            isFocused = true
        }
    }
}
