//
//  A dropdown for long lists (projects, organisations): a search field
//  focused on open, optional "recent" picks on top while it's empty, and a
//  list that scrolls within a fixed height — sized by all items, not the
//  matches, so the popup stays put while typing. Return takes the first match.
//

import SwiftUI

struct SearchPicker<Item: Identifiable, Leading: View>: View {
    let items: [Item]
    var recent: [Item] = []
    /// A first row for "none" (e.g. "Intern"), shown while not searching.
    var noneTitle: String?
    let isSelected: (Item?) -> Bool
    let title: (Item) -> String
    /// Extra text the search also looks at (a key, a slug).
    var searchText: (Item) -> String = { _ in "" }
    var placeholder = "Suchen"
    var emptyText = "Nichts gefunden"
    @ViewBuilder var leading: (Item) -> Leading
    let pick: (Item?) -> Void

    @State private var query = ""
    @FocusState private var focused: Bool

    /// Matches, best first: name starts with it, then a word in the name or
    /// the key does, then it's anywhere ("web" → Webim before Siweb).
    private var matches: [Item] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items }
        func rank(_ item: Item) -> Int? {
            let name = title(item), extra = searchText(item)
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .anchored]
            if name.range(of: q, options: options) != nil { return 0 }
            let words = name.split { !$0.isLetter && !$0.isNumber }
            if words.contains(where: { $0.range(of: q, options: options) != nil }) || extra.range(of: q, options: options) != nil { return 1 }
            if name.localizedStandardContains(q) || extra.localizedStandardContains(q) { return 2 }
            return nil
        }
        // Stable by rank: bucket in list order, then join the buckets.
        var buckets: [[Item]] = [[], [], []]
        for item in items {
            if let r = rank(item) { buckets[r].append(item) }
        }
        return buckets[0] + buckets[1] + buckets[2]
    }

    private var listHeight: CGFloat {
        let rows = items.count + recent.count + (noneTitle == nil ? 0 : 1)
        let headers = recent.isEmpty ? 0 : 2
        return min(300, CGFloat(rows) * 40 + CGFloat(headers) * 30 + 8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
                TextField(placeholder, text: $query)
                    .font(.geist(15))
                    .focused($focused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .onSubmit { if let first = matches.first { pick(first) } }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(Palette.tertiary)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("Suche leeren")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Palette.fill, in: .rect(cornerRadius: 12))
            .padding(8)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if query.isEmpty {
                        if let noneTitle {
                            PopupRow(title: noneTitle, isSelected: isSelected(nil)) {
                                Image(systemName: "minus").font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Palette.tertiary).frame(width: 18)
                            } action: { pick(nil) }
                        }
                        if !recent.isEmpty {
                            PopupHeader(title: "Zuletzt")
                            ForEach(recent) { row($0) }
                            PopupHeader(title: "Alle").padding(.top, 6)
                        }
                    }
                    ForEach(matches) { row($0) }
                    if matches.isEmpty {
                        Text(emptyText)
                            .font(.geist(14)).foregroundStyle(Palette.tertiary)
                            .padding(.horizontal, 10).padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.visible)
            .scrollDismissesKeyboard(.never)
            // Its full height when there's room; shrinks (and scrolls)
            // when the popup is capped near the window's edge.
            .frame(minHeight: 80, idealHeight: listHeight, maxHeight: listHeight)
        }
        .onAppear {
            // After the popup's entrance, or the field misses the focus.
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                focused = true
            }
        }
    }

    private func row(_ item: Item) -> some View {
        PopupRow(title: title(item), isSelected: isSelected(item)) {
            leading(item)
        } action: {
            pick(item)
        }
    }
}
