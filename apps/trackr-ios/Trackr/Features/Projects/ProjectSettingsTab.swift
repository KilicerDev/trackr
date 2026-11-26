import SwiftUI
import TrackrKit

/// Allgemein (name, key, color, organization, status, description),
/// Mitglieder (roles, add, remove) and archiving — what the caller may do.
struct ProjectSettingsTab: View {
    let projectID: String
    let data: API.ProjectWorkspace

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    @State private var name = ""
    @State private var description = ""
    @State private var addMenu = false
    @State private var archiveConfirm = false
    @FocusState private var focus: Field?

    private enum Field { case name, description }

    private var store: ProjectDetailStore { workspace.projectDetails }
    private var canEdit: Bool { data.permissions.canEdit }

    var body: some View {
        VStack(spacing: 14) {
            if isWide {
                HStack(alignment: .top, spacing: 14) {
                    general
                    members.frame(maxWidth: 420)
                }
            } else {
                general
                members
            }
            if data.permissions.canArchive, data.project.projectStatus != .archived {
                archiveBox
            }
        }
        .onAppear {
            name = data.project.name
            description = data.project.description ?? ""
        }
        .onChange(of: focus) { old, _ in commit(old) }
    }

    // MARK: - Allgemein

    private var general: some View {
        VStack(spacing: 0) {
            row("Name") {
                field(TextField("Projektname", text: $name).focused($focus, equals: .name).submitLabel(.done)
                    .onSubmit { focus = nil })
            }
            divider
            row("Kürzel") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(data.project.key).font(.body15).foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(Palette.fill.opacity(0.6), in: .rect(cornerRadius: 12))
                    Text("\(data.project.key)-1, \(data.project.key)-2 … · lässt sich nicht ändern")
                        .font(.geist(12)).foregroundStyle(Palette.secondary)
                }
            }
            divider
            row("Farbe") {
                HStack(spacing: 10) {
                    ForEach(ProjectFacts.colors, id: \.self) { hex in
                        let isOn = data.project.color.lowercased() == hex
                        Button { save(ProjectPatch(color: hex)) } label: {
                            Circle().fill(Color(css: hex)).frame(width: 26, height: 26)
                                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: isOn ? 2 : 0).padding(-4))
                        }
                        .buttonStyle(.press)
                        .disabled(!canEdit)
                    }
                }
                .animation(Motion.snappy, value: data.project.color)
            }
            divider
            row("Organisation") {
                Text(data.project.orgName ?? "Intern").font(.body15).foregroundStyle(Palette.ink)
            }
            divider
            row("Status") {
                HStack(spacing: 6) {
                    ForEach([ProjectStatus.active, .paused, .completed], id: \.self) { status in
                        let isOn = data.project.projectStatus == status
                        Button { save(ProjectPatch(status: status)) } label: {
                            Text(ProjectFacts.statusLabel(status))
                                .font(.geist(13.5, .semibold))
                                .foregroundStyle(isOn ? Palette.surface : Palette.inkSoft)
                                .padding(.horizontal, 13).frame(height: 34)
                                .background(isOn ? Palette.ink : Palette.fill, in: .capsule)
                        }
                        .buttonStyle(.press)
                        .disabled(!canEdit)
                    }
                }
                .animation(Motion.snappy, value: data.project.status)
            }
            divider
            row("Beschreibung") {
                field(TextField("Worum geht es?", text: $description, axis: .vertical)
                    .lineLimit(2 ... 6)
                    .focused($focus, equals: .description))
            }
        }
        .padding(.vertical, 6)
        .disabled(!canEdit)
        .projectCard("Allgemein")
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        Group {
            if isWide {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(label).font(.geist(14)).foregroundStyle(Palette.inkSoft).frame(width: 130, alignment: .leading)
                    content().frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(label).font(.geist(13)).foregroundStyle(Palette.secondary)
                    content()
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func field<F: View>(_ view: F) -> some View {
        view
            .font(.body15)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 40)
            .background(Palette.raised, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.cardBorder))
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 18)
    }

    // MARK: - Mitglieder

    private var members: some View {
        let me = workspace.me?.user.id
        let manage = data.permissions.canManageMembers
        return VStack(spacing: 0) {
            ForEach(Array(data.members.enumerated()), id: \.element.id) { index, member in
                HStack(spacing: 12) {
                    Avatar(user: data.users[member.id] ?? API.DisplayUser(name: member.name, color: ""), size: 30)
                    Text(member.name).font(.geist(14.5, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    if member.id == me { Text("(du)").font(.geist(13)).foregroundStyle(Palette.secondary) }
                    Spacer(minLength: 8)
                    MemberRoleMenu(projectID: projectID, member: member, canManage: manage, isMe: member.id == me)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 54)
                .overlay(alignment: .top) {
                    if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 18) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if manage {
                HStack {
                    Button { addMenu = true } label: {
                        Label("Mitglied hinzufügen", systemImage: "plus")
                            .font(.geist(14, .semibold)).foregroundStyle(Palette.ink)
                            .padding(.horizontal, 14).frame(height: 38)
                            .background(Palette.fill, in: .capsule)
                    }
                    .buttonStyle(.press)
                    .popup(isPresented: $addMenu, width: 290) { addList }
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
        }
        .padding(.vertical, 4)
        .animation(Motion.respecting(Motion.snappy), value: data.members.map(\.id))
        .projectCard("Mitglieder") {
            Text("\(data.members.count)").font(.geist(13)).foregroundStyle(Palette.secondary)
        }
    }

    private var addList: some View {
        let ids = Set(data.members.map(\.id))
        let options = data.candidates.filter { !ids.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return CappedHeight(max: 340) {
            FittingScroll {
                VStack(alignment: .leading, spacing: 2) {
                    PopupHeader(title: "Mitglied hinzufügen")
                    if options.isEmpty {
                        Text("Alle sind schon dabei.").font(.meta).foregroundStyle(Palette.tertiary).padding(10)
                    }
                    ForEach(options) { person in
                        PopupRow(title: person.name) {
                            Avatar(user: API.DisplayUser(name: person.name, color: person.color), size: 24)
                        } action: {
                            addMenu = false
                            Task {
                                do {
                                    try await store.addMember(projectID, userID: person.id)
                                    overlays.toast("\(person.name) hinzugefügt", tone: .success)
                                } catch { overlays.error(error) }
                            }
                        }
                    }
                }
                .padding(6)
            }
        }
    }

    // MARK: - Archivieren

    private var archiveBox: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Projekt archivieren").font(.geist(15, .semibold)).foregroundStyle(Palette.ink)
                Text("Aufgaben, Zeiten und Dateien bleiben erhalten; das Projekt verschwindet aus Übersicht und Planung.")
                    .font(.geist(13)).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 8)
            Button { archiveConfirm = true } label: {
                Text("Archivieren")
                    .font(.geist(14, .semibold)).foregroundStyle(Palette.danger)
                    .padding(.horizontal, 16).frame(height: 40)
                    .overlay(Capsule().strokeBorder(Palette.danger.opacity(0.6)))
            }
            .buttonStyle(.press)
            .popup(isPresented: $archiveConfirm, edge: .trailing, width: 260) {
                VStack(alignment: .leading, spacing: 2) {
                    PopupHeader(title: "\(data.project.name) archivieren?")
                    PopupRow(title: "Ja, archivieren", tone: Palette.danger) {
                        Image(systemName: "archivebox").foregroundStyle(Palette.danger).frame(width: 18)
                    } action: {
                        archiveConfirm = false
                        Task {
                            do {
                                try await store.archive(projectID)
                                overlays.toast("Projekt archiviert", tone: .success)
                            } catch { overlays.error(error) }
                        }
                    }
                    PopupRow(title: "Abbrechen") { archiveConfirm = false }
                }
                .padding(6)
            }
        }
        .padding(18)
        .background(Palette.raised, in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.hairline))
    }

    // MARK: - Saving

    private func commit(_ field: Field?) {
        switch field {
        case .name:
            let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !new.isEmpty else { name = data.project.name; return }
            if new != data.project.name { save(ProjectPatch(name: new)) }
        case .description:
            let new = description.trimmingCharacters(in: .whitespacesAndNewlines)
            if new != (data.project.description ?? "") { save(ProjectPatch(description: new)) }
        case nil:
            break
        }
    }

    private func save(_ patch: ProjectPatch) {
        Task {
            do { try await store.update(projectID, patch) }
            catch {
                overlays.error(error)
                name = data.project.name
                description = data.project.description ?? ""
            }
        }
    }
}

/// "Leitung ⌄" — role and removal for one member.
struct MemberRoleMenu: View {
    let projectID: String
    let member: API.ProjectWorkspace.Member
    let canManage: Bool
    let isMe: Bool

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @State private var menu = false

    var body: some View {
        Button { menu = true } label: {
            HStack(spacing: 5) {
                Text(ProjectFacts.roleLabel(member.role)).font(.geist(13.5, .medium))
                if canManage { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) }
            }
            .foregroundStyle(Palette.inkSoft)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Palette.fill, in: .capsule)
        }
        .buttonStyle(.press)
        .disabled(!canManage)
        .popup(isPresented: $menu, edge: .trailing, width: 240) {
            VStack(alignment: .leading, spacing: 2) {
                PopupHeader(title: "Rolle")
                ForEach(["project.manager", "project.member", "project.viewer"], id: \.self) { role in
                    PopupRow(title: ProjectFacts.roleLabel(role), isSelected: member.role == role) {
                        menu = false
                        guard role != member.role else { return }
                        Task {
                            do { try await workspace.projectDetails.setRole(projectID, userID: member.id, role: role) }
                            catch { overlays.error(error) }
                        }
                    }
                }
                Divider().overlay(Palette.hairline).padding(.vertical, 4)
                PopupRow(title: isMe ? "Projekt verlassen" : "Entfernen", tone: Palette.danger) {
                    Image(systemName: "person.badge.minus").foregroundStyle(Palette.danger).frame(width: 18)
                } action: {
                    menu = false
                    Task {
                        do {
                            try await workspace.projectDetails.removeMember(projectID, userID: member.id)
                            overlays.toast("\(member.name) entfernt", tone: .success)
                        } catch { overlays.error(error) }
                    }
                }
            }
            .padding(6)
        }
    }
}
