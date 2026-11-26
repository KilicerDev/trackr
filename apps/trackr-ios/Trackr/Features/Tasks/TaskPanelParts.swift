import SwiftUI
import TrackrKit

// MARK: - Checklist

/// Items with animated checks, an inline "add" field at the bottom.
struct TaskChecklist: View {
    let items: [API.ChecklistEntry]
    let canEdit: Bool
    let change: ([API.ChecklistEntry]) -> Void

    @State private var draft = ""
    @FocusState private var adding: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !items.isEmpty {
                HStack {
                    Text("Checkliste").font(.label14).foregroundStyle(Palette.ink)
                    Text("\(items.count { $0.done }) / \(items.count)")
                        .font(.geist(13)).monospacedDigit().foregroundStyle(Palette.secondary)
                        .contentTransition(.numericText(value: Double(items.count { $0.done })))
                }
                .padding(.bottom, 2)

                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(spacing: 12) {
                        Button {
                            var next = items
                            next[index].done.toggle()
                            change(next)
                        } label: {
                            HStack(spacing: 12) {
                                CheckCircle(isOn: item.done, size: 20)
                                Text(item.text)
                                    .font(.body15)
                                    .foregroundStyle(item.done ? Palette.secondary : Palette.ink)
                                    .strikethrough(item.done, color: Palette.tertiary)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.pressSoft)
                        .disabled(!canEdit)
                        .sensoryFeedback(.success, trigger: item.done) { _, done in done }

                        if canEdit {
                            Button {
                                var next = items
                                next.remove(at: index)
                                animate { change(next) }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Palette.tertiary)
                                    .frame(width: 28, height: 28)
                                    .contentShape(.circle)
                            }
                            .buttonStyle(.press)
                            .accessibilityLabel("Eintrag entfernen")
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 42)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            if canEdit {
                HStack(spacing: 12) {
                    Circle()
                        .strokeBorder(Palette.tertiary, lineWidth: 1.5)
                        .frame(width: 20, height: 20)
                    TextField("Checklisten-Eintrag hinzufügen…", text: $draft)
                        .font(.body15)
                        .foregroundStyle(Palette.ink)
                        .focused($adding)
                        .submitLabel(.done)
                        .onSubmit(add)
                    if !draft.isEmpty {
                        Button(action: add) {
                            Image(systemName: "return")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Palette.limeInk)
                                .frame(width: 30, height: 30)
                                .background(Palette.lime, in: .circle)
                        }
                        .buttonStyle(.press)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(Palette.fill.opacity(0.75), in: .rect(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(adding ? Palette.ink.opacity(0.5) : .clear, lineWidth: 1.2))
                .animation(Motion.snappy, value: adding)
                .animation(Motion.snappy, value: draft.isEmpty)
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: items)
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        change(items + [API.ChecklistEntry(text: text)])
        adding = true // keep typing the next one
    }
}

// MARK: - Activity

struct TaskActivityList: View {
    let task: API.Task
    let user: (String) -> API.DisplayUser?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Aktivität").font(.label14).foregroundStyle(Palette.ink).padding(.bottom, 6)
            ForEach(Array(TaskFacts.activity(task).enumerated()), id: \.element.id) { index, item in
                row(item)
                    .staggeredAppear(index)
            }
        }
    }

    @ViewBuilder
    private func row(_ item: TaskFacts.Activity) -> some View {
        switch item {
        case let .time(userID, day, minutes, entries):
            line(date: Format.day(day) ?? "") {
                Avatar(user: user(userID), size: 24)
            } content: {
                let amount = Text(Format.duration(minutes: minutes)).font(.geist(14.5, .semibold)).foregroundStyle(Palette.ink)
                let rest = Text(entries > 1 ? " erfasst, \(entries) Einträge" : " erfasst").font(.geist(14.5)).foregroundStyle(Palette.inkSoft)
                Text("\(amount)\(rest)")
            }
        case let .comment(comment, _):
            line(date: Format.day(Timestamp.date(from: comment.createdAt) ?? Day.date(from: comment.date) ?? .now)) {
                Avatar(user: user(comment.user), size: 24)
            } content: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(user(comment.user)?.name ?? "Unbekannt").font(.geist(14, .semibold)).foregroundStyle(Palette.ink)
                    Text(RichBody.attributed(comment.text, size: 14.5) { user($0)?.name })
                        .font(.geist(14.5))
                        .foregroundStyle(Palette.inkSoft)
                        .tint(Palette.ink)
                        .textSelection(.enabled)
                    if let files = comment.files, !files.isEmpty {
                        AttachmentGrid(attachments: files, tileSize: 64).padding(.top, 4)
                    }
                }
            }
        case let .created(day):
            line(date: Format.day(Timestamp.date(from: day) ?? Day.date(from: day) ?? .now)) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().strokeBorder(Palette.hairline))
            } content: {
                Text("Aufgabe erstellt").font(.geist(14.5)).foregroundStyle(Palette.inkSoft)
            }
        }
    }

    private func line<Lead: View, Content: View>(
        date: String, @ViewBuilder lead: () -> Lead, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            lead()
            content().frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
            Text(date).font(.geist(13)).foregroundStyle(Palette.secondary).padding(.top, 3)
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Composer

/// Who `@` can reach and what `!` may reference in a composer — both come
/// from the server's scoping (detail `mentionUsers`, permission-checked
/// search), mirroring the web composer on the same surface.
struct MentionScope {
    var users: [API.MentionUser]
    /// Empty turns the `!` picker off.
    var refTypes: [API.RefType]
    /// Keeps `!` to one org's tickets (customer-visible threads).
    var refOrgId: String?
}

/// "Kommentar schreiben…" with the lime send button. With `internalNote`
/// (tickets, staff only) a lock inside the field flips reply ↔ internal
/// note; a note turns the field amber so it's never sent by mistake.
/// With `mentions`, `@` and `!` at the caret open a picker above the field;
/// picks show as `@Name` / `WEB-12` and are sent as the web's tokens.
struct CommentComposer: View {
    var placeholder = "Kommentar schreiben…"
    var internalNote: Binding<Bool>?
    var mentions: MentionScope?
    /// Text and picked files; files alone send "Anhang: name".
    let send: (String, [UploadFile]) async throws -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @State private var text = ""
    @State private var selection: TextSelection?
    @State private var picks = MentionDraft()
    @State private var refResults: [API.RefCandidate] = []
    @State private var files: [UploadFile] = []
    @State private var isSending = false
    @FocusState private var focused: Bool

    private var canSend: Bool {
        !isSending && (!files.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var isNote: Bool { internalNote?.wrappedValue ?? false }

    /// One-line field height; matches the send button.
    private static let fieldHeight: CGFloat = 50

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if hasSuggestions {
                suggestions.transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !files.isEmpty {
                StagedFiles(files: $files)
                    .padding(.horizontal, 4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            row
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .background {
            LinearGradient(colors: [Palette.raised.opacity(0), Palette.raised], startPoint: .top,
                           endPoint: .init(x: 0.5, y: files.isEmpty ? 0.3 : 0.16))
        }
        .animation(Motion.snappy, value: isNote)
        .animation(Motion.respecting(Motion.snappy), value: files.isEmpty)
        .animation(Motion.respecting(Motion.snappy), value: hasSuggestions)
        .onChange(of: text) { picks.prune(text) }
        .task(id: refSearch) { await searchRefs() }
    }

    // MARK: Mentions

    /// UTF-16 caret offset; the end when the field hasn't reported one.
    private var caret: Int {
        let length = text.utf16.count
        guard let selection, case .selection(let range) = selection.indices,
              range.upperBound <= text.endIndex else { return length }
        return min(max(range.upperBound.utf16Offset(in: text), 0), length)
    }

    private var query: MentionDraft.Query? {
        guard focused, let mentions, let query = MentionDraft.query(in: text, caret: caret) else { return nil }
        if query.kind == .ref, mentions.refTypes.isEmpty { return nil }
        return query
    }

    /// An internal note only reaches staff, so only staff are offered.
    private var userSuggestions: [API.MentionUser] {
        guard let query, query.kind == .mention, let mentions else { return [] }
        let pool = isNote ? mentions.users.filter(\.isInternal) : mentions.users
        let needle = query.text
        let matches = needle.isEmpty ? pool : pool.filter {
            $0.name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        return Array(matches.prefix(6))
    }

    private var refSuggestions: [API.RefCandidate] {
        query?.kind == .ref ? Array(refResults.prefix(6)) : []
    }

    private var hasSuggestions: Bool { !userSuggestions.isEmpty || !refSuggestions.isEmpty }

    /// The `!` query to search for (nil = no picker open).
    private var refSearch: String? {
        guard let query, query.kind == .ref else { return nil }
        return query.text
    }

    private func searchRefs() async {
        guard let search = refSearch, let mentions else { refResults = []; return }
        try? await Task.sleep(for: .milliseconds(search.isEmpty ? 0 : 180))
        guard !Task.isCancelled else { return }
        do {
            let found = try await workspace.client.refCandidates(query: search, types: mentions.refTypes, orgId: mentions.refOrgId)
            guard !Task.isCancelled else { return }
            refResults = found
        } catch {
            if !Task.isCancelled { refResults = [] }
        }
    }

    private var suggestions: some View {
        VStack(spacing: 0) {
            ForEach(userSuggestions) { user in
                suggestionRow { pick(user) } label: {
                    Avatar(user: API.DisplayUser(name: user.name, color: user.color), size: 24)
                    Text(user.name).font(.geist(14.5, .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                }
            }
            ForEach(refSuggestions) { ref in
                suggestionRow { pick(ref) } label: {
                    Image(systemName: Self.icon(ref.refType))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 24)
                    Text(ref.displayId ?? "").font(.geist(13, .medium)).monospacedDigit().foregroundStyle(Palette.secondary)
                    Text(ref.title).font(.geist(14.5)).foregroundStyle(Palette.ink).lineLimit(1)
                }
            }
        }
        .padding(6)
        .background(Palette.raised, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.hairline))
        .shadow(color: .black.opacity(0.08), radius: 18, y: 6)
        .animation(Motion.respecting(Motion.snappy), value: userSuggestions.map(\.id) + refSuggestions.map(\.id))
    }

    private func suggestionRow<Label: View>(
        action: @escaping () -> Void, @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                label()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 42)
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
    }

    private static func icon(_ type: API.RefType?) -> String {
        switch type {
        case .ticket: "tray"
        case .task: "checkmark.circle"
        case .project: "folder"
        case nil: "number"
        }
    }

    private func pick(_ user: API.MentionUser) {
        guard let query else { return }
        place(picks.insertMention(user, replacing: query.range, in: text))
    }

    private func pick(_ ref: API.RefCandidate) {
        guard let query, let inserted = picks.insertRef(ref, replacing: query.range, in: text) else { return }
        place(inserted)
    }

    private func place(_ inserted: (text: String, caret: Int)) {
        text = inserted.text
        selection = TextSelection(insertionPoint: String.Index(utf16Offset: inserted.caret, in: inserted.text))
        refResults = []
    }

    private var row: some View {
        HStack(alignment: .bottom, spacing: 10) {
            HStack(alignment: .bottom, spacing: 2) {
                TextField(isNote ? "Interne Notiz (nur fürs Team)…" : placeholder, text: $text, selection: $selection, axis: .vertical)
                    .font(.body15)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1 ... 5)
                    .focused($focused)
                    .padding(.vertical, 14)
                    .frame(minHeight: Self.fieldHeight)
                // Centered on the one-line field; stays in the last row
                // when the text grows.
                FilePickerButton(edge: .trailing, pick: { picked in animate { files += picked } }) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(files.isEmpty ? Palette.secondary : Palette.ink)
                        .frame(width: 38, height: 38)
                        .contentShape(.circle)
                }
                .frame(height: Self.fieldHeight)
                .accessibilityLabel("Datei anhängen")
                if let internalNote { lock(internalNote).frame(height: Self.fieldHeight) }
            }
            .padding(.leading, 18)
            .padding(.trailing, 6)
            .background(isNote ? Palette.note : Palette.fill, in: .rect(cornerRadius: 24))

            Button(action: submit) {
                Group {
                    if isSending {
                        BusyDots(color: Palette.limeInk)
                    } else {
                        Image(systemName: "arrow.right").font(.system(size: 16, weight: .semibold))
                    }
                }
                .foregroundStyle(Palette.limeInk)
                .frame(width: 50, height: 50)
                .background(Palette.lime, in: .circle)
                .scaleEffect(canSend || isSending ? 1 : 0.88)
                .opacity(canSend || isSending ? 1 : 0.55)
            }
            .buttonStyle(.press)
            .disabled(!canSend)
            .animation(Motion.pop, value: canSend)
            .accessibilityLabel(isNote ? "Notiz speichern" : "Senden")
        }
    }

    /// Open lock = reply to the customer, closed = internal note.
    private func lock(_ isOn: Binding<Bool>) -> some View {
        Button {
            animate(Motion.pop) { isOn.wrappedValue.toggle() }
        } label: {
            Image(systemName: isOn.wrappedValue ? "lock.fill" : "lock.open")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isOn.wrappedValue ? Palette.noteInk : Palette.secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 38, height: 38)
                .background(isOn.wrappedValue ? Palette.noteInk.opacity(0.1) : .clear, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.press)
        .sensoryFeedback(.impact(weight: .light), trigger: isOn.wrappedValue)
        .accessibilityLabel(isOn.wrappedValue ? "Interne Notiz – tippen für Antwort an den Kunden" : "Antwort an den Kunden – tippen für interne Notiz")
    }

    private func submit() {
        let typed = picks.serialized(text).trimmingCharacters(in: .whitespacesAndNewlines)
        // The server wants text; files alone say what they are.
        let body = typed.isEmpty ? "Anhang: " + files.map(\.name).joined(separator: ", ") : typed
        guard canSend else { return }
        isSending = true
        let sending = files
        Task {
            defer { isSending = false }
            do {
                try await send(body, sending)
                animate {
                    text = ""
                    files = []
                }
                picks.reset()
            } catch {
                overlays.error(error)
            }
        }
    }
}
