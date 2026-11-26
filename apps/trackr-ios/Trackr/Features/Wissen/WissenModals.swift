//
//  The Wissen cards: "Neues Meeting", "Ins Wiki übernehmen" and naming a
//  new wiki page or folder. Built like the other modal cards (LogTimeModal).
//

import SwiftUI
import TrackrKit

// MARK: - Shared card chrome

private struct ModalCard<Content: View, Footer: View>: View {
    let kicker: String
    let close: () -> Void
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    @Environment(\.isWide) private var isWide

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(kicker).font(.geist(13)).foregroundStyle(Palette.secondary)
                    Spacer()
                    IconButton(systemImage: "xmark", size: 36, label: "Schließen", action: close)
                }
                content
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 20 : 18)
            .padding(.bottom, 20)

            HStack(spacing: 10) {
                Spacer()
                footer
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Palette.canvas.opacity(0.7))
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .frame(maxWidth: isWide ? 560 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
    }
}

// MARK: - Neues Meeting

struct NewMeetingModal: View {
    let request: NewMeetingRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @State private var title = ""
    @State private var projectID: String?
    @State private var day = Day.string(from: .now)
    @State private var templateID: String?
    @State private var menu: Menu?
    @State private var isSaving = false
    @FocusState private var titleFocused: Bool

    private enum Menu { case project, day, template }

    private var projects: [API.Project] {
        workspace.projects.projects
            .filter { [.active, .planned, .prospect].contains($0.projectStatus) || $0.id == projectID }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var project: API.Project? { projects.first { $0.id == projectID } }

    /// Projects of the latest meetings, newest first — the likely next one.
    private var recentProjectIDs: [String] {
        var seen: [String] = []
        for meeting in workspace.wissen.meetings.sorted(by: { ($0.meetingDate ?? "") > ($1.meetingDate ?? "") }) {
            if let id = meeting.projectId, !seen.contains(id) { seen.append(id) }
            if seen.count == 4 { break }
        }
        return seen
    }
    private var template: API.NoteTemplate? { workspace.wissen.templates.first { $0.id == templateID } }

    var body: some View {
        ModalCard(kicker: "Neues Meeting", close: close) {
            TextField(defaultTitle, text: $title)
                .font(.geist(30, .semibold)).tracking(-0.8)
                .foregroundStyle(Palette.ink)
                .focused($titleFocused)
                .submitLabel(.done)
            FlowLayout(spacing: 8) {
                Button { menu = .project } label: {
                    FieldChip(title: project?.name ?? "Projekt wählen", isSet: project != nil) {
                        Circle().fill(project.map { Color(css: $0.color) } ?? Palette.tertiary).frame(width: 8, height: 8)
                    }
                }
                .buttonStyle(.press)
                .popup(isPresented: binding(.project), width: 320) {
                    ProjectPicker(projects: projects, recent: recentProjectIDs, selected: projectID) { p in
                        menu = nil
                        animate { projectID = p.id }
                    }
                }

                Button { menu = .day } label: {
                    FieldChip(title: WissenFacts.meetingDay(day) ?? "Datum", isSet: true) {
                        Image(systemName: "calendar").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                    }
                }
                .buttonStyle(.press)
                .popup(isPresented: binding(.day), width: 300) {
                    CalendarPopup(day: day) { picked in
                        menu = nil
                        if let picked { animate { day = picked } }
                    }
                }

                Button { menu = .template } label: {
                    FieldChip(title: template?.name ?? "Vorlage", isSet: template != nil) {
                        Image(systemName: "doc.on.doc").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                    }
                }
                .buttonStyle(.press)
                .popup(isPresented: binding(.template), width: 280) {
                    let options: [API.NoteTemplate?] = [nil] + workspace.wissen.templates.map(Optional.some)
                    PopupList(title: "Vorlage", options: options, isSelected: { $0?.id == templateID },
                              label: { $0?.name ?? "Leer" }) { t in
                        Image(systemName: t.map { WissenFacts.symbol($0.icon) } ?? "doc")
                            .font(.system(size: 12, weight: .medium)).frame(width: 18)
                    } select: { t in
                        menu = nil
                        animate { templateID = t?.id }
                    }
                }
            }
        } footer: {
            SoftButton(title: "Abbrechen", height: 46, action: close)
            InkButton(title: "Anlegen", trailingIcon: "arrow.right", isBusy: isSaving, height: 46, action: save)
                .opacity(projectID == nil ? 0.5 : 1)
        }
        .onAppear {
            projectID = request.projectID
            titleFocused = request.projectID != nil
        }
        .task {
            do { try await workspace.wissen.loadTemplatesIfNeeded() } catch { /* templates are optional */ }
        }
    }

    private func binding(_ which: Menu) -> Binding<Bool> {
        Binding(get: { menu == which }, set: { if $0 { menu = which } else if menu == which { menu = nil } })
    }

    /// "Standup · Do 26. Nov", or just the day without a template.
    private var defaultTitle: String {
        let when = WissenFacts.meetingDay(day) ?? day
        return template.map { "\($0.name) · \(when)" } ?? when
    }

    private func close() {
        animate(Motion.panel) { shell.newMeeting = nil }
    }

    private func save() {
        guard let projectID else {
            animate { menu = .project }
            return
        }
        guard !isSaving, let date = Day.date(from: day) else { return }
        isSaving = true
        let typed = title.trimmingCharacters(in: .whitespaces)
        let name = typed.isEmpty ? defaultTitle : typed
        Task {
            defer { isSaving = false }
            do {
                let created = try await workspace.wissen.createMeeting(
                    title: name, projectID: projectID, day: date, taskID: request.taskID, templateID: templateID
                )
                close()
                shell.showDocument(.note(created.id))
            } catch {
                overlays.error(error)
            }
        }
    }
}

// MARK: - Ins Wiki übernehmen

struct PublishModal: View {
    let request: PublishRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @State private var folderID: String?
    @State private var folderMenu = false
    @State private var isSaving = false

    private var store: WissenStore { workspace.wissen }
    private var note: API.NoteItem? { store.quickNotes.first { $0.id == request.noteID } }
    private var subNotes: Int { max(0, store.subtree(ofNote: request.noteID).count - 1) }
    private var folder: API.WikiNode? { store.wiki.first { $0.id == folderID } }

    var body: some View {
        ModalCard(kicker: "Ins Wiki übernehmen", close: close) {
            Text(WissenFacts.displayTitle(note?.title ?? ""))
                .font(.geist(28, .semibold)).tracking(-0.7)
                .foregroundStyle(Palette.ink)
                .lineLimit(2)

            VStack(alignment: .leading, spacing: 10) {
                fact("doc.on.doc", "Wird zu einer Wiki-Seite – mit demselben Inhalt, denselben Dateien und demselben Verlauf.")
                fact("person.3", "Das ganze Team kann sie dort sehen und bearbeiten.")
                fact("tray.and.arrow.up", "Sie verschwindet aus deinen Notizen.")
                if subNotes > 0 {
                    fact("folder", "\(Format.count(subNotes, "Unternotiz kommt", "Unternotizen kommen")) mit: Die Notiz wird zu einem gleichnamigen Ordner.")
                }
            }

            Button { folderMenu = true } label: {
                FieldChip(title: folder?.title ?? "Oberste Ebene", isSet: true) {
                    Image(systemName: folder == nil ? "books.vertical" : "folder")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: $folderMenu, width: 300) {
                FittingScroll {
                    VStack(alignment: .leading, spacing: 2) {
                        PopupHeader(title: "Ordner im Wiki")
                        PopupRow(title: "Oberste Ebene", isSelected: folderID == nil) {
                            Image(systemName: "books.vertical").font(.system(size: 12, weight: .medium)).frame(width: 18)
                        } action: {
                            folderMenu = false
                            animate { folderID = nil }
                        }
                        ForEach(store.wikiFolders, id: \.folder.id) { entry in
                            PopupRow(title: entry.folder.title, isSelected: folderID == entry.folder.id) {
                                Image(systemName: "folder").font(.system(size: 12, weight: .medium)).frame(width: 18)
                                    .padding(.leading, CGFloat(entry.depth) * 14)
                            } action: {
                                folderMenu = false
                                animate { folderID = entry.folder.id }
                            }
                        }
                    }
                    .padding(6)
                }
            }
        } footer: {
            SoftButton(title: "Abbrechen", height: 46, action: close)
            InkButton(title: "Übernehmen", trailingIcon: "arrow.right", isBusy: isSaving, height: 46, action: publish)
        }
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.inkSoft)
                .frame(width: 26, height: 26)
                .background(Palette.fill, in: .circle)
            Text(text)
                .font(.geist(14.5))
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
        }
    }

    private func close() {
        animate(Motion.panel) { shell.publish = nil }
    }

    private func publish() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let result = try await store.publishNote(request.noteID, toFolder: folderID)
                close()
                shell.showDocument(.wiki(result.pageId))
                overlays.toast("Ins Wiki übernommen", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}

// MARK: - Name a new wiki page or folder

struct NameModal: View {
    let request: NameRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @State private var name = ""
    @State private var isSaving = false
    @FocusState private var focused: Bool

    private var isFolder: Bool { request.purpose == .newWikiFolder }
    private var folderTitle: String? { workspace.wissen.wiki.first { $0.id == request.folderID }?.title }

    var body: some View {
        ModalCard(kicker: isFolder ? "Neuer Ordner" : "Neue Seite", close: close) {
            TextField(isFolder ? "Name des Ordners" : "Titel der Seite", text: $name)
                .font(.geist(28, .semibold)).tracking(-0.7)
                .foregroundStyle(Palette.ink)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(save)
            Text(folderTitle.map { "Im Ordner „\($0)“" } ?? "Auf oberster Ebene im Wiki")
                .font(.geist(13.5))
                .foregroundStyle(Palette.secondary)
        } footer: {
            SoftButton(title: "Abbrechen", height: 46, action: close)
            InkButton(title: "Anlegen", trailingIcon: "arrow.right", isBusy: isSaving, height: 46, action: save)
                .opacity(trimmed.isEmpty ? 0.5 : 1)
        }
        .onAppear { focused = true }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    private func close() {
        animate(Motion.panel) { shell.nameRequest = nil }
    }

    private func save() {
        guard !trimmed.isEmpty, !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let created = try await workspace.wissen.createWikiPage(title: trimmed, in: request.folderID, isFolder: isFolder)
                close()
                if !isFolder { shell.showDocument(.wiki(created.id)) }
                else { overlays.toast("Ordner angelegt", tone: .success) }
            } catch {
                overlays.error(error)
            }
        }
    }
}

// MARK: - Project picker

/// Many projects: a search field (focused at once), the recently used ones
/// on top while it's empty, and a list that scrolls within a fixed height so
/// it never runs off the screen. Return picks the first match.
private struct ProjectPicker: View {
    let projects: [API.Project]
    let recent: [String]
    let selected: String?
    let pick: (API.Project) -> Void

    @State private var query = ""
    @FocusState private var focused: Bool

    private var matches: [API.Project] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return projects }
        return projects.filter { $0.name.localizedStandardContains(q) || $0.key.localizedStandardContains(q) }
    }

    private var recentProjects: [API.Project] {
        recent.compactMap { id in projects.first { $0.id == id } }
    }

    private var listHeight: CGFloat {
        let rows = projects.count + recentProjects.count
        let headers = recentProjects.isEmpty ? 0 : 2
        return min(300, CGFloat(rows) * 40 + CGFloat(headers) * 30 + 8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
                TextField("Projekt suchen", text: $query)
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
                    if query.isEmpty, !recentProjects.isEmpty {
                        PopupHeader(title: "Zuletzt")
                        ForEach(recentProjects) { row($0) }
                        PopupHeader(title: "Alle Projekte").padding(.top, 6)
                    }
                    ForEach(matches) { row($0) }
                    if matches.isEmpty {
                        Text("Kein Projekt gefunden")
                            .font(.geist(14)).foregroundStyle(Palette.tertiary)
                            .padding(.horizontal, 10).padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.visible)
            .scrollDismissesKeyboard(.never)
            // Sized by everything there is, not by the matches, so the popup
            // stays put while typing (it would jump above/below the button).
            .frame(height: listHeight)
        }
        .onAppear {
            // After the popup's entrance, or the field misses the focus.
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                focused = true
            }
        }
    }

    private func row(_ p: API.Project) -> some View {
        PopupRow(title: p.name, isSelected: p.id == selected) {
            Circle().fill(Color(css: p.color)).frame(width: 8, height: 8).frame(width: 18)
        } action: {
            pick(p)
        }
    }
}
