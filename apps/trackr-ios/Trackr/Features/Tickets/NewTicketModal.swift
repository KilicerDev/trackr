//
//  "Worum geht's?" — the new-ticket card, built like the new-task one:
//  organization chip on top, big subject, description, property chips
//  (priority, category, files).
//

import SwiftUI
import TrackrKit

struct NewTicketModal: View {
    let request: NewTicketRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    @AppStorage("tickets.new.lastOrg") private var lastOrg = ""

    @State private var subject = ""
    @State private var description = ""
    @State private var orgID: String?
    @State private var priority: TaskPriority = .medium
    @State private var category: TicketCategory = .general
    @State private var files: [UploadFile] = []
    @State private var isCreating = false
    @State private var shake = 0
    /// Cancelled or created: nothing to keep on the way out.
    @State private var isFinished = false
    @State private var isRestored = false

    @State private var menu: Menu?
    @FocusState private var focus: Field?

    private enum Field { case subject, description }
    private enum Menu { case org, priority, category }

    private static let draftKey = "ticket"

    private struct Draft {
        var subject, description: String
        var orgID: String?
        var priority: TaskPriority
        var category: TicketCategory
        var files: [UploadFile]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                topRow
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Worum geht's?", text: $subject, axis: .vertical)
                        .font(.panelTitle)
                        .tracking(-0.5)
                        .foregroundStyle(Palette.ink)
                        .focused($focus, equals: .subject)
                        .submitLabel(.next)
                        .onChange(of: subject) {
                            if subject.contains("\n") {
                                subject = subject.replacingOccurrences(of: "\n", with: "")
                                focus = .description
                            }
                        }
                        .keyframeAnimator(initialValue: 0.0, trigger: shake) { view, x in
                            view.offset(x: x)
                        } keyframes: { _ in
                            KeyframeTrack {
                                SpringKeyframe(-7, duration: 0.07)
                                SpringKeyframe(7, duration: 0.07)
                                SpringKeyframe(-4, duration: 0.07)
                                SpringKeyframe(0, duration: 0.1)
                            }
                        }
                    TextField("Was ist passiert? Schritte, Fehlermeldungen, Links…", text: $description, axis: .vertical)
                        .font(.body15)
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(isWide ? 3 ... 10 : 2 ... 6)
                        .focused($focus, equals: .description)
                }
                chips
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 20 : 18)
            .padding(.bottom, 20)

            footer
        }
        .frame(maxWidth: isWide ? 700 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.rim))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
        .onAppear(perform: setUp)
        .onDisappear(perform: keepDraft)
    }

    // MARK: - Parts

    private var topRow: some View {
        HStack(spacing: 10) {
            Button { menu = .org } label: {
                HStack(spacing: 7) {
                    Circle().fill(Color(css: org?.color)).frame(width: 8, height: 8)
                    Text(org?.name ?? "Organisation wählen")
                        .font(.geist(14, .semibold))
                        .foregroundStyle(org == nil ? Palette.secondary : Palette.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.secondary)
                }
                .padding(.horizontal, 13)
                .frame(height: 36)
                .background(Palette.fill, in: .capsule)
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.org), width: 280) {
                PopupList(title: "Organisation", options: orgs, isSelected: { $0.id == orgID }, label: \.name) { org in
                    Circle().fill(Color(css: org.color)).frame(width: 8, height: 8).frame(width: 18)
                } select: { org in
                    menu = nil
                    animate { orgID = org.id }
                }
            }

            Text("Neues Ticket").font(.geist(13)).foregroundStyle(Palette.secondary)
            Spacer()
            IconButton(systemImage: "xmark", size: 36, label: "Schließen") { close() }
        }
    }

    private var chips: some View {
        FlowLayout(spacing: 8) {
            Button { menu = .priority } label: {
                FieldChip(title: priority.label, isSet: true) { PriorityBars(priority: priority) }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.priority), width: 220) {
                PopupList(title: "Priorität", options: TaskPriority.ticketCases.reversed(), isSelected: { $0 == priority },
                          label: \.label) { PriorityBars(priority: $0).frame(width: 18) } select: { p in
                    menu = nil
                    animate { priority = p }
                }
            }

            Button { menu = .category } label: {
                FieldChip(title: category.label, isSet: true) {
                    Image(systemName: category.icon).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.category), width: 240) {
                PopupList(title: "Kategorie", options: TicketCategory.allCases, isSelected: { $0 == category }, label: \.label) { c in
                    Image(systemName: c.icon).font(.system(size: 12, weight: .medium)).frame(width: 18)
                } select: { c in
                    menu = nil
                    animate { category = c }
                }
            }

            FilePickerButton(pick: { picked in animate { files += picked } }) {
                FieldChip(title: files.isEmpty ? "Dateien" : Format.count(files.count, "Datei", "Dateien"), isSet: !files.isEmpty, showsChevron: false) {
                    Image(systemName: "paperclip").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(files.isEmpty ? Palette.secondary : Palette.ink)
                }
            }

            ForEach(files) { file in
                Button {
                    animate { files.removeAll { $0.id == file.id } }
                } label: {
                    Pill(text: file.name, trailingIcon: "xmark")
                        .frame(maxWidth: 220)
                }
                .buttonStyle(.press)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: files)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if isRestored { DraftRestoredNote(clear: clearDraft) }
            Spacer()
            SoftButton(title: "Abbrechen", height: 46) { cancel() }
            InkButton(title: "Ticket erstellen", trailingIcon: "arrow.right", isBusy: isCreating, height: 46) { create() }
                .opacity(canCreate ? 1 : 0.5)
                .animation(Motion.snappy, value: canCreate)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Palette.canvas.opacity(0.7), in: .rect) // square: the card clips the bottom corners
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    // MARK: - Data

    private var orgs: [API.Me.Org] {
        (workspace.me?.orgs ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var org: API.Me.Org? { orgs.first { $0.id == orgID } }

    private var canCreate: Bool {
        !isCreating && orgID != nil && !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func binding(_ which: Menu) -> Binding<Bool> {
        Binding(get: { menu == which }, set: { if $0 { menu = which } else if menu == which { menu = nil } })
    }

    // MARK: - Actions

    private func setUp() {
        resetFields()
        if let draft = shell.drafts.take(Draft.self, for: Self.draftKey) {
            subject = draft.subject
            description = draft.description
            orgID = draft.orgID
            priority = draft.priority
            category = draft.category
            files = draft.files
            isRestored = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            focus = .subject
        }
    }

    /// The fresh form for this opening (the request's presets applied).
    private func resetFields() {
        subject = ""
        description = ""
        orgID = request.orgID
            ?? orgs.first { $0.id == lastOrg }?.id
            ?? (orgs.count == 1 ? orgs.first?.id : nil)
        priority = request.priority.flatMap { TaskPriority.ticketCases.contains($0) ? $0 : nil } ?? .medium
        category = request.category ?? .general
        files = []
    }

    private func keepDraft() {
        let typed = !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty
        guard !isFinished, typed else { return }
        shell.drafts.stash(Draft(subject: subject, description: description, orgID: orgID, priority: priority,
                                 category: category, files: files), for: Self.draftKey)
    }

    private func clearDraft() {
        animate(Motion.snappy) {
            resetFields()
            isRestored = false
        }
        focus = .subject
    }

    /// "Abbrechen": closes and forgets what was typed.
    private func cancel() {
        isFinished = true
        close()
    }

    private func close() {
        focus = nil
        animate(Motion.panel) { shell.newTicket = nil }
    }

    private func create() {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            shake += 1
            focus = .subject
            return
        }
        guard let orgID else {
            menu = .org
            return
        }
        guard !isCreating else { return }
        isCreating = true
        lastOrg = orgID
        let draft = NewTicket(
            orgId: orgID, subject: trimmed,
            description: description.isEmpty ? nil : description,
            priority: priority, category: category
        )
        Task {
            defer { isCreating = false }
            do {
                let created = try await workspace.tickets.create(draft, files: files)
                isFinished = true
                focus = nil
                animate(Motion.panel) {
                    shell.newTicket = nil
                    shell.selectedTicketID = created.id
                }
                overlays.toast("\(created.displayId) erstellt", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}
