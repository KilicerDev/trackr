//
//  "Neues Projekt": name (the key follows it until you edit the key),
//  description, color, status, the client organisation and a template
//  (authored on the web) whose starter tasks seed the project. Built like the
//  other cards; the server checks `project.create` and that the key is free.
//

import SwiftUI
import TrackrKit

struct NewProjectModal: View {
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide

    @State private var name = ""
    @State private var key = ""
    @State private var keyEdited = false
    @State private var description = ""
    @State private var color = Self.palette[6]
    @State private var status: ProjectStatus = .active
    @State private var orgID: String?
    @State private var templateID: String?
    @State private var menu: Menu?
    @State private var isSaving = false
    /// Cancelled or created: nothing to keep on the way out.
    @State private var isFinished = false
    @State private var isRestored = false
    @FocusState private var field: Field?

    private enum Menu { case status, org, template }
    private enum Field { case name, key, description }

    private static let draftKey = "project"

    private struct Draft {
        var name, key, description, color: String
        var keyEdited: Bool
        var status: ProjectStatus
        var orgID: String?
        var templateID: String?
    }

    /// The web's palette for projects.
    static let palette = ["#ef7a6d", "#e07a5f", "#f0a85c", "#e9c46a", "#7fc8a9",
                          "#5fb3c2", "#7a9cf0", "#9b8cf0", "#c08bd6", "#d97cae"]
    private static let statuses: [ProjectStatus] = [.prospect, .planned, .active, .paused, .completed, .cancelled]

    private var orgs: [API.Me.Org] {
        (workspace.me?.orgs ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var org: API.Me.Org? { orgs.first { $0.id == orgID } }
    private var templates: [API.ProjectTemplate] { workspace.projects.templates }
    private var template: API.ProjectTemplate? { templates.first { $0.id == templateID } }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var canSave: Bool { !trimmedName.isEmpty && !key.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Neues Projekt").font(.geist(13)).foregroundStyle(Palette.secondary)
                    Spacer()
                    IconButton(systemImage: "xmark", size: 36, label: "Schließen") { close() }
                }

                HStack(alignment: .center, spacing: 14) {
                    Text(String(trimmedName.first ?? "P").uppercased())
                        .font(.geist(20, .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 52, height: 52)
                        .background(Color(css: color).opacity(0.45), in: .rect(cornerRadius: 14))
                        .animation(Motion.respecting(Motion.snappy), value: color)
                    TextField("Name des Projekts", text: $name)
                        .font(.geist(isWide ? 30 : 26, .semibold)).tracking(-0.7)
                        .foregroundStyle(Palette.ink)
                        .focused($field, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { field = .description }
                }

                HStack(spacing: 10) {
                    Text("Key").font(.geist(13, .medium)).foregroundStyle(Palette.secondary)
                    TextField("KEY", text: $key)
                        .font(.geistMono(15, .semibold))
                        .foregroundStyle(Palette.ink)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($field, equals: .key)
                        .frame(width: 84)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(Palette.fill, in: .capsule)
                        .onChange(of: key) {
                            let normalized = ProjectKey.normalize(key)
                            if normalized != key { key = normalized }
                            if field == .key { keyEdited = true }
                        }
                    Text(key.isEmpty ? "Aufgaben heißen dann z. B. KEY-1" : "Aufgaben heißen dann \(key)-1, \(key)-2 …")
                        .font(.geist(12.5)).foregroundStyle(Palette.tertiary)
                        .lineLimit(1)
                }

                TextField("Worum geht es? (optional)", text: $description, axis: .vertical)
                    .font(.body15)
                    .foregroundStyle(Palette.inkSoft)
                    .lineLimit(1 ... 4)
                    .focused($field, equals: .description)

                colorRow

                FlowLayout(spacing: 8) {
                    Button { menu = .status } label: {
                        FieldChip(title: ProjectFacts.statusLabel(status), isSet: true) {
                            Circle().fill(status == .active ? Palette.limeDeep : Palette.tertiary).frame(width: 8, height: 8)
                        }
                    }
                    .buttonStyle(.press)
                    .popup(isPresented: binding(.status), width: 240) {
                        PopupList(title: "Status", options: Self.statuses, isSelected: { $0 == status },
                                  label: ProjectFacts.statusLabel) { _ in EmptyView() } select: { picked in
                            menu = nil
                            animate { status = picked }
                        }
                    }

                    Button { menu = .org } label: {
                        FieldChip(title: org?.name ?? "Intern", isSet: true) {
                            Image(systemName: org == nil ? "building.2" : "building.2.fill")
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                        }
                    }
                    .buttonStyle(.press)
                    .popup(isPresented: binding(.org), width: 320) {
                        SearchPicker(
                            items: orgs,
                            noneTitle: "Intern (keine Organisation)",
                            isSelected: { $0?.id == orgID },
                            title: \.name,
                            searchText: \.slug,
                            placeholder: "Organisation suchen",
                            emptyText: "Keine Organisation gefunden"
                        ) { o in
                            Circle().fill(Color(css: o.color)).frame(width: 8, height: 8).frame(width: 18)
                        } pick: { picked in
                            menu = nil
                            animate { orgID = picked?.id }
                        }
                    }

                    Button { menu = .template } label: {
                        FieldChip(title: template?.name ?? "Vorlage", isSet: template != nil) {
                            if let template {
                                RoundedRectangle(cornerRadius: 3).fill(Color(css: template.color)).frame(width: 10, height: 10)
                            } else {
                                Image(systemName: "square.stack.3d.up")
                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
                            }
                        }
                    }
                    .buttonStyle(.press)
                    .popup(isPresented: binding(.template), width: 320) {
                        SearchPicker(
                            items: templates,
                            noneTitle: "Ohne Vorlage",
                            isSelected: { $0?.id == templateID },
                            title: { "\($0.name) · \(Format.count($0.taskCount, "Aufgabe", "Aufgaben"))" },
                            searchText: { $0.description ?? "" },
                            placeholder: "Vorlage suchen",
                            emptyText: "Keine Vorlagen – Vorlagen legst du im Web an"
                        ) { t in
                            RoundedRectangle(cornerRadius: 3).fill(Color(css: t.color)).frame(width: 10, height: 10).frame(width: 18)
                        } pick: { picked in
                            menu = nil
                            animate { templateID = picked?.id }
                        }
                    }
                }
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 20 : 18)
            .padding(.bottom, 20)

            HStack(spacing: 10) {
                if isRestored { DraftRestoredNote(clear: clearDraft) }
                Spacer()
                SoftButton(title: "Abbrechen", height: 46) { cancel() }
                InkButton(title: "Anlegen", trailingIcon: "arrow.right", isBusy: isSaving, height: 46) { save() }
                    .opacity(canSave ? 1 : 0.5)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Palette.canvas.opacity(0.7), in: .rect) // square: the card clips the bottom corners
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .frame(maxWidth: isWide ? 580 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
        .onChange(of: name) { if !keyEdited { key = ProjectKey.suggest(from: name) } }
        .onAppear {
            if let draft = shell.drafts.take(Draft.self, for: Self.draftKey) {
                name = draft.name
                key = draft.key
                keyEdited = draft.keyEdited
                description = draft.description
                color = draft.color
                status = draft.status
                orgID = draft.orgID
                templateID = draft.templateID
                isRestored = true
            }
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                field = .name
            }
        }
        .onDisappear(perform: keepDraft)
        .task { await workspace.projects.loadTemplates() }
    }

    /// Wraps on narrow phones instead of pushing the card wider than the screen.
    private var colorRow: some View {
        FlowLayout(spacing: 4) {
            ForEach(Self.palette, id: \.self) { hex in
                let isOn = hex == color
                Button { animate(Motion.snappy) { color = hex } } label: {
                    Circle()
                        .fill(Color(css: hex))
                        .frame(width: 22, height: 22)
                        .padding(4)
                        .overlay(Circle().strokeBorder(isOn ? Palette.ink : .clear, lineWidth: 2))
                        .contentShape(.circle)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Farbe \(hex)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func binding(_ which: Menu) -> Binding<Bool> {
        Binding(get: { menu == which }, set: { if $0 { menu = which } else if menu == which { menu = nil } })
    }

    private func keepDraft() {
        let typed = !trimmedName.isEmpty || !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !isFinished, typed else { return }
        shell.drafts.stash(Draft(name: name, key: key, description: description, color: color,
                                 keyEdited: keyEdited, status: status, orgID: orgID,
                                 templateID: templateID), for: Self.draftKey)
    }

    private func clearDraft() {
        animate(Motion.snappy) {
            name = ""
            key = ""
            keyEdited = false
            description = ""
            color = Self.palette[6]
            status = .active
            orgID = nil
            templateID = nil
            isRestored = false
        }
        field = .name
    }

    /// "Abbrechen": closes and forgets what was typed.
    private func cancel() {
        isFinished = true
        close()
    }

    private func close() {
        animate(Motion.panel) { shell.isCreatingProject = false }
    }

    private func save() {
        guard canSave else {
            field = trimmedName.isEmpty ? .name : .key
            return
        }
        guard !isSaving else { return }
        isSaving = true
        let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = API.NewProject(
            name: trimmedName, key: key, description: description.isEmpty ? nil : description,
            color: color, status: status, orgId: orgID, templateId: templateID
        )
        Task {
            defer { isSaving = false }
            do {
                let project = try await workspace.projects.create(request)
                isFinished = true
                close()
                animate(Motion.panel) {
                    shell.section = .projects
                    shell.openProjectID = project.id
                }
                let seeded = template.map { " mit \(Format.count($0.taskCount, "Aufgabe", "Aufgaben"))" } ?? ""
                overlays.toast("Projekt \(project.key) angelegt\(seeded)", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}
