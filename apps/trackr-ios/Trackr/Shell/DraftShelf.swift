//
//  Unfinished create forms kept across an accidental close (web parity:
//  stores/composer-drafts). Tapping the backdrop or the close button
//  stashes what was typed; opening the same form again restores it with
//  "Entwurf wiederhergestellt · Verwerfen". "Abbrechen", "Verwerfen" and a
//  successful create drop it. In memory only — gone when the app quits.
//

import SwiftUI

@MainActor
final class DraftShelf {
    private var items: [String: Any] = [:]

    func stash<Draft>(_ draft: Draft, for key: String) {
        items[key] = draft
    }

    /// The stashed draft for `key`, removed from the shelf.
    func take<Draft>(_: Draft.Type, for key: String) -> Draft? {
        items.removeValue(forKey: key) as? Draft
    }
}

/// The quiet note at the start of a create card's footer after a restore.
struct DraftRestoredNote: View {
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.secondary)
            Text("Entwurf wiederhergestellt")
                .font(.geist(13))
                .foregroundStyle(Palette.secondary)
                .lineLimit(1)
            Button("Verwerfen", action: clear)
                .font(.geist(13, .medium))
                .foregroundStyle(Palette.ink)
                .buttonStyle(.press)
        }
        .transition(.opacity)
    }
}
