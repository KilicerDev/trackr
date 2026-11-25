import SwiftUI

/// A titled group of choices for a context menu, the current one checked —
/// e.g. "Status" on a card's long-press menu.
struct ChoiceMenu<Value: Identifiable & Equatable>: View {
    let title: LocalizedStringKey
    let options: [Value]
    let current: Value
    let label: (Value) -> String
    let select: (Value) -> Void

    var body: some View {
        Section(title) {
            ForEach(options) { option in
                Button { select(option) } label: {
                    if option == current {
                        Label(label(option), systemImage: "checkmark")
                    } else {
                        Text(label(option))
                    }
                }
            }
        }
    }
}
