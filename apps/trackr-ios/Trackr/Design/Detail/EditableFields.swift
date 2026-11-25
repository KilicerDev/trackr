//
//  In-place editing for the detail panel (task, ticket): tap and type, like
//  Reminders. Each field shows plain text when the user may not edit, and
//  calls `save` once with the final value — on Return or when focus leaves —
//  never per keystroke. Values are laid out for PropertyRow (leading-aligned,
//  neutral text — never accent-coloured).
//

import SwiftUI
import TrackrKit

/// The large title, editable in place. Return (or leaving the field) saves;
/// an empty title is refused and the old one comes back.
struct EditableTitle: View {
    let text: String
    let isEnabled: Bool
    let save: (String) -> Void

    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isEnabled {
                TextField("Title", text: $draft, axis: .vertical)
                    .focused($isFocused)
                    .submitLabel(.done)
                    // A vertical field inserts Return as a newline: treat it
                    // as "done" instead (titles are one paragraph).
                    .onChange(of: draft) {
                        if draft.contains("\n") {
                            draft = draft.replacingOccurrences(of: "\n", with: "")
                            isFocused = false
                        }
                    }
                    .onChange(of: isFocused) { if !isFocused { commit() } }
            } else {
                Text(text).textSelection(.enabled)
            }
        }
        .font(.title2.weight(.bold))
        .onAppear { draft = text }
        .onChange(of: text) { if !isFocused { draft = text } }
    }

    private func commit() {
        let next = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if next.isEmpty || next == text {
            draft = text
        } else {
            save(next)
        }
    }
}

/// Description text: rendered markdown; tap to edit the source, Done saves.
struct EditableDescription: View {
    let text: String
    let isEnabled: Bool
    let save: (String) -> Void

    @State private var draft = ""
    @State private var isEditing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        if isEditing {
            VStack(alignment: .trailing, spacing: 8) {
                TextField("Add a description…", text: $draft, axis: .vertical)
                    .lineLimit(3 ... 20)
                    .focused($isFocused)
                Button("Done") { isFocused = false }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .onChange(of: isFocused) { if !isFocused { finish() } }
        } else {
            Group {
                if text.isEmpty {
                    Text("Add a description…").foregroundStyle(.tertiary)
                } else {
                    MarkdownText(text)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onTapGesture {
                guard isEnabled else { return }
                draft = text
                isEditing = true
                isFocused = true
            }
        }
    }

    private func finish() {
        isEditing = false
        let next = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if next != text { save(next) }
    }
}

/// Assignees value: avatars + names that open a native menu of the people
/// who may be assigned; it stays open while picking several.
///
/// Checkmarks change instantly (local draft); the save follows shortly
/// after the last tap — saving per tap changed the names (the menu's source)
/// while it was open and the system rebuilt the menu each time.
struct AssigneesMenu: View {
    let selected: [String]
    let candidates: [API.PickerUser]
    let user: (String) -> API.DisplayUser?
    let isEnabled: Bool
    let save: ([String]) -> Void

    @State private var draft: [String]?
    @State private var pendingSave: Task<Void, Never>?

    private static let saveDelay: Duration = .milliseconds(1200)

    var body: some View {
        Menu {
            ForEach(candidates) { candidate in
                Toggle(candidate.name, isOn: Binding(
                    get: { (draft ?? selected).contains(candidate.id) },
                    set: { toggle(candidate.id, on: $0) }
                ))
            }
        } label: {
            if selected.isEmpty {
                Text(isEnabled ? "Add" : "None").foregroundStyle(.secondary)
            } else {
                PeopleLine(users: selected.map(user)).foregroundStyle(.primary)
            }
        }
        .menuActionDismissBehavior(.disabled)
        .tint(.primary)
        .disabled(!isEnabled || candidates.isEmpty)
    }

    private func toggle(_ id: String, on: Bool) {
        let current = draft ?? selected
        draft = on ? current + [id] : current.filter { $0 != id }
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled, let draft else { return }
            if draft != selected { save(draft) }
            self.draft = nil
        }
    }
}

/// Tag chips (neutral grey) with "+" to add one; long-press a tag to remove it.
struct EditableTags: View {
    let tags: [String]
    let isEnabled: Bool
    let save: ([String]) -> Void

    @State private var isAdding = false
    @State private var newTag = ""

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                TagChips(tags: [tag], size: .neutral)
                    .contextMenu {
                        if isEnabled {
                            Button("Remove Tag", systemImage: "minus.circle", role: .destructive) {
                                save(tags.filter { $0 != tag })
                            }
                        }
                    }
            }
            if isEnabled {
                Button {
                    newTag = ""
                    isAdding = true
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color(.systemGray6), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add Tag")
            } else if tags.isEmpty {
                Text("None").foregroundStyle(.secondary)
            }
        }
        .alert("Add Tag", isPresented: $isAdding) {
            TextField("Tag", text: $newTag)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let tag = newTag.trimmingCharacters(in: .whitespaces).lowercased()
                if !tag.isEmpty, !tags.contains(tag) { save(tags + [tag]) }
            }
        }
    }
}

/// Checklist value: items (tap the circle to tick, edit text in place,
/// long-press to delete) and "+ Add item". Saves the whole list per change.
struct EditableChecklist: View {
    let items: [API.ChecklistEntry]
    let isEnabled: Bool
    let save: ([API.ChecklistEntry]) -> Void

    @State private var newItem = ""
    @FocusState private var isAddingFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                ChecklistItemRow(item: item, isEnabled: isEnabled) { change in
                    var next = items
                    switch change {
                    case .toggle: next[index].done.toggle()
                    case .rename(let text): next[index].text = text
                    case .delete: next.remove(at: index)
                    }
                    save(next)
                }
            }
            if isEnabled {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                    TextField("Add item", text: $newItem)
                        .focused($isAddingFocused)
                        .submitLabel(.done)
                        .onSubmit(add)
                }
            } else if items.isEmpty {
                Text("None").foregroundStyle(.secondary)
            }
        }
    }

    private func add() {
        let text = newItem.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        save(items + [API.ChecklistEntry(text: text)])
        newItem = ""
        isAddingFocused = true // keep going, like Reminders
    }
}

private struct ChecklistItemRow: View {
    enum Change { case toggle, rename(String), delete }

    let item: API.ChecklistEntry
    let isEnabled: Bool
    let change: (Change) -> Void

    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { change(.toggle) } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.done ? TaskStatus.done.color : .secondary)
                    .frame(width: 22)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityLabel(item.done ? "Mark not done" : "Mark done")

            // Done items read as struck-through text (a text field can't
            // strike); untick one to edit it.
            if isEnabled && !item.done {
                TextField("Item", text: $draft)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .onChange(of: isFocused) { if !isFocused { commit() } }
            } else {
                Text(item.text)
                    .strikethrough(item.done, color: .secondary)
                    .foregroundStyle(item.done ? .secondary : .primary)
            }
        }
        .contextMenu {
            if isEnabled {
                Button("Delete", systemImage: "trash", role: .destructive) { change(.delete) }
            }
        }
        .onAppear { draft = item.text }
        .onChange(of: item.text) { if !isFocused { draft = item.text } }
    }

    /// Clearing an item's text deletes it.
    private func commit() {
        let next = draft.trimmingCharacters(in: .whitespaces)
        if next.isEmpty {
            change(.delete)
        } else if next != item.text {
            change(.rename(next))
        }
    }
}

/// A day value ("Due", "Planned"): compact date picker and ✕ to clear;
/// "Add" when unset. `urgency` tints the read-only due date by closeness.
struct DateValue: View {
    let day: String?
    var urgency: (isClosed: Bool, enabled: Bool) = (false, false)
    let isEnabled: Bool
    let save: (FieldChange<String>) -> Void

    var body: some View {
        if !isEnabled {
            if day == nil {
                Text("None").foregroundStyle(.secondary)
            } else if urgency.enabled {
                DueLabel(day: day, isClosed: urgency.isClosed)
            } else if let date = Day.date(from: day) {
                Text(date, format: .dateTime.day().month(.abbreviated))
            }
        } else if let date = Day.date(from: day) {
            HStack(spacing: 6) {
                DatePicker("Date", selection: Binding(
                    get: { date },
                    set: { save(.set(Day.string(from: $0))) }
                ), displayedComponents: .date)
                .labelsHidden()
                Button { save(.clear) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        } else {
            Button("Add") { save(.set(Day.string(from: .now))) }
                .foregroundStyle(.secondary) // neutral, not the accent
        }
    }
}

/// Estimate value with common durations.
struct EstimateValue: View {
    let minutes: Int?
    let isEnabled: Bool
    let save: (FieldChange<Int>) -> Void

    private static let options = [30, 60, 120, 180, 240, 480, 960, 1440]

    var body: some View {
        Menu {
            Button("None") { save(.clear) }
            ForEach(Self.options, id: \.self) { option in
                Button(Self.label(option)) { save(.set(option)) }
            }
        } label: {
            Text(minutes.map(Self.label) ?? (isEnabled ? "Add" : "None"))
                .font(minutes == nil ? .body : .mono(.body))
                .foregroundStyle(minutes == nil ? .secondary : .primary)
        }
        // A Menu tints its label with the accent — keep it neutral.
        .tint(.primary)
        .disabled(!isEnabled)
    }

    private static func label(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

/// Wraps its children onto new lines (tags).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let isFirst = rows[rows.count - 1].indices.isEmpty
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += isFirst ? size.width : size.width + spacing
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}
