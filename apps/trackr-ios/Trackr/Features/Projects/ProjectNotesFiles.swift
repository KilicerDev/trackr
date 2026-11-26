import SwiftUI
import TrackrKit

// MARK: - Notizen

/// Meeting notes linked to the project: list and the open one (read-only;
/// notes are edited on the web).
struct ProjectNotesTab: View {
    let data: API.ProjectWorkspace
    let tasks: [API.Task]

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    @State private var selected: String?

    var body: some View {
        let current = selected ?? data.meetings.first?.id
        Group {
            if isWide {
                HStack(alignment: .top, spacing: 14) {
                    list(current).frame(width: 360)
                    detail(current)
                }
            } else {
                VStack(spacing: 14) {
                    list(current)
                    detail(current)
                }
            }
        }
    }

    private func list(_ current: String?) -> some View {
        VStack(spacing: 8) {
            if data.meetings.isEmpty {
                Text("Noch keine Meeting-Notizen zu diesem Projekt.")
                    .font(.geist(14)).foregroundStyle(Palette.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
            ForEach(Array(data.meetings.enumerated()), id: \.element.id) { index, meeting in
                let isOn = meeting.id == current
                Button {
                    animate(Motion.snappy) { selected = meeting.id }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.inkSoft)
                            .frame(width: 40, height: 40)
                            .background(Palette.fill, in: .rect(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(meeting.title).font(.geist(15, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                            Text(meetingLine(meeting)).font(.geist(12.5)).foregroundStyle(Palette.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                    }
                    .padding(12)
                    .background(isOn ? Palette.lime.opacity(0.18) : Palette.raised, in: .rect(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isOn ? Palette.limeDeep : Palette.hairline, lineWidth: isOn ? 1.5 : 1))
                    .contentShape(.rect)
                }
                .buttonStyle(.pressSoft)
                .staggeredAppear(index)
            }
            HStack {
                Button {
                    overlays.toast("Meeting-Notizen legst du vorerst im Web an")
                } label: {
                    Label("Neue Notiz", systemImage: "plus")
                        .font(.geist(14, .semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(Palette.fill, in: .capsule)
                        .opacity(0.45)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Neue Notiz, noch nicht verfügbar")
                Spacer()
            }
            .padding(.top, 4)
        }
        .padding(12)
        .projectCard("Meeting-Notizen") {
            Text("\(data.meetings.count)").font(.geist(13)).foregroundStyle(Palette.secondary)
        }
    }

    private func meetingLine(_ meeting: API.ProjectWorkspace.Meeting) -> String {
        var parts: [String] = []
        if let date = Timestamp.date(from: meeting.meetingDate) {
            parts.append("\(WeekFacts.weekday(Day.string(from: date))) \(Format.day(date))")
        }
        if !meeting.taskIds.isEmpty { parts.append(Format.count(meeting.taskIds.count, "Aufgabe", "Aufgaben")) }
        return parts.isEmpty ? "Ohne Datum" : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func detail(_ current: String?) -> some View {
        if let current, let meeting = data.meetings.first(where: { $0.id == current }) {
            NoteDetailCard(meeting: meeting, tasks: tasks.filter { meeting.taskIds.contains($0.id) })
                .id(current)
                .transition(.opacity)
        }
    }
}

struct NoteDetailCard: View {
    let meeting: API.ProjectWorkspace.Meeting
    let tasks: [API.Task]

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @State private var failed = false

    var body: some View {
        let note = workspace.projectDetails.notes[meeting.id]
        VStack(alignment: .leading, spacing: 16) {
            if let updated = Timestamp.date(from: note?.updatedAt ?? meeting.updatedAt) {
                Text("Zuletzt bearbeitet \(TicketFacts.relative(updated) ?? "")")
                    .font(.geist(12.5)).foregroundStyle(Palette.secondary)
            }
            if let note {
                Text(NoteHTML.render(note.bodyHtml))
                    .font(.body15)
                    .foregroundStyle(Palette.inkSoft)
                    .tint(Palette.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if failed {
                Text("Notiz konnte nicht geladen werden.").font(.geist(14)).foregroundStyle(Palette.tertiary)
            } else {
                BusyDots().padding(.vertical, 20)
            }
            if !tasks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Aufgaben aus dieser Notiz").font(.label14).foregroundStyle(Palette.ink)
                    ForEach(tasks) { task in
                        Button {
                            animate(Motion.panel) { shell.selectedTaskID = task.id }
                        } label: {
                            HStack(spacing: 10) {
                                StatusGlyph(status: task.taskStatus)
                                Text(task.title).font(.geist(14.5, .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(task.key).font(.geist(12.5)).foregroundStyle(Palette.secondary)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                            .background(Palette.fill.opacity(0.8), in: .rect(cornerRadius: 14))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.pressSoft)
                    }
                }
            }
        }
        .padding(18)
        .projectCard(meeting.title) {
            if let date = Timestamp.date(from: meeting.meetingDate) {
                Text("\(WeekFacts.weekday(Day.string(from: date))) \(Format.day(date)) · \(WeekFacts.clock(WeekFacts.nowMinute(date)))")
                    .font(.geist(13)).foregroundStyle(Palette.secondary)
            }
        }
        .task(id: meeting.id) {
            do { try await workspace.projectDetails.loadNote(meeting.id) }
            catch { failed = true }
        }
    }
}

/// The note's stored HTML as styled text (headings bold, lists as "•").
enum NoteHTML {
    static func render(_ html: String) -> AttributedString {
        var text = html
        // Lists and blocks into lines the plain renderer keeps.
        let swaps: [(String, String)] = [
            ("<li>", "• "), ("</li>", "\n"), ("</p>", "\n\n"), ("<br>", "\n"), ("<br/>", "\n"), ("<br />", "\n"),
            ("</h1>", "\n\n"), ("</h2>", "\n\n"), ("</h3>", "\n\n"), ("</ul>", "\n"), ("</ol>", "\n")
        ]
        for (from, to) in swaps { text = text.replacingOccurrences(of: from, with: to) }
        // Headings to **bold**, then drop the remaining tags.
        text = text.replacingOccurrences(of: "<h[1-3][^>]*>", with: "**", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\*\\*([^*\\n]+)\\n", with: "**$1**\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<(strong|b)>", with: "**", options: .regularExpression)
        text = text.replacingOccurrences(of: "</(strong|b)>", with: "**", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, char) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " ")] {
            text = text.replacingOccurrences(of: entity, with: char)
        }
        text = text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return AttributedString("Diese Notiz ist leer.") }
        return (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

// MARK: - Dateien

struct ProjectFilesTab: View {
    let projectID: String
    let data: API.ProjectWorkspace
    let tasks: [API.Task]

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    @State private var kind: FileKind?
    @State private var taskMenu = false
    @State private var pickerMenu = false
    @State private var uploadTask: API.Task?
    @State private var uploading = 0
    @State private var opening: String?

    enum FileKind: String, CaseIterable, Identifiable {
        case video, document, image, sheet, other
        var id: Self { self }

        var title: String {
            switch self {
            case .video: "Videos"
            case .document: "Dokumente"
            case .image: "Bilder"
            case .sheet: "Tabellen"
            case .other: "Sonstiges"
            }
        }

        static func of(_ file: API.ProjectFile) -> FileKind {
            let name = file.filename.lowercased()
            if file.mimeType.hasPrefix("video/") { return .video }
            if file.mimeType.hasPrefix("image/") { return .image }
            if [".xls", ".xlsx", ".csv", ".numbers"].contains(where: name.hasSuffix) { return .sheet }
            if file.mimeType == "application/pdf" || file.mimeType.hasPrefix("text/")
                || [".doc", ".docx", ".pages", ".md", ".key", ".ppt", ".pptx"].contains(where: name.hasSuffix) { return .document }
            return .other
        }
    }

    private var store: ProjectDetailStore { workspace.projectDetails }

    var body: some View {
        let all = store.files[projectID]?.files ?? []
        let shown = kind.map { k in all.filter { FileKind.of($0) == k } } ?? all
        let size = all.reduce(0) { $0 + $1.sizeBytes }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        chip(nil, "Alle", all.count)
                        ForEach(FileKind.allCases) { k in
                            let count = all.count { FileKind.of($0) == k }
                            if count > 0 { chip(k, k.title, count) }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                uploadButton
            }
            .padding(14)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            if all.isEmpty {
                Text(store.files[projectID] == nil ? "Lädt…" : "Noch keine Dateien – lade welche an eine Aufgabe hoch.")
                    .font(.geist(14)).foregroundStyle(Palette.tertiary).padding(18)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, file in
                row(file)
                    .overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 18) }
                    }
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: kind)
        .animation(Motion.respecting(Motion.snappy), value: all.map(\.id))
        .projectCard("Dateien") {
            Text("\(all.count) · \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))")
                .font(.geist(13)).foregroundStyle(Palette.secondary)
        }
        .task { await reload() }
    }

    private var uploadButton: some View {
        Button { taskMenu = true } label: {
            HStack(spacing: 6) {
                if uploading > 0 { BusyDots(color: Palette.surface) } else {
                    Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                    Text("Hochladen").font(.geist(14, .semibold))
                }
            }
            .foregroundStyle(Palette.surface)
            .padding(.horizontal, 16)
            .frame(height: 38)
            .background(Palette.ink, in: .capsule)
        }
        .buttonStyle(.press)
        .disabled(uploading > 0)
        .popup(isPresented: $taskMenu, edge: .trailing, width: 300) {
            PopupList(title: "An Aufgabe anhängen", options: ProjectFacts.openTasks(tasks) + tasks.filter { $0.taskStatus.isClosed },
                      isSelected: { _ in false }, label: \.title) { task in
                StatusGlyph(status: task.taskStatus).frame(width: 18)
            } select: { task in
                taskMenu = false
                uploadTask = task
                Task {
                    // The task list closes first; then the picker menu opens.
                    try? await Task.sleep(for: .milliseconds(250))
                    pickerMenu = true
                }
            }
        }
        .filePicker(isPresented: $pickerMenu, edge: .trailing) { files in upload(files) }
    }

    private func chip(_ value: FileKind?, _ title: String, _ count: Int) -> some View {
        let isOn = kind == value
        return Button {
            animate(Motion.snappy) { kind = value }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder").font(.system(size: 11, weight: .medium))
                Text(title).font(.geist(13.5, .semibold))
                Text("\(count)").font(.geist(12.5)).opacity(0.6)
            }
            .foregroundStyle(isOn ? Palette.surface : Palette.inkSoft)
            .padding(.horizontal, 13)
            .frame(height: 36)
            .background(isOn ? Palette.ink : Palette.fill, in: .capsule)
        }
        .buttonStyle(.press)
    }

    private func row(_ file: API.ProjectFile) -> some View {
        let users = store.files[projectID]?.users ?? [:]
        let uploader = file.uploadedBy.flatMap { users[$0] }
        return Button { open(file) } label: {
            HStack(spacing: 14) {
                badge(file)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.filename).font(.geist(14.5, .medium)).foregroundStyle(Palette.ink).lineLimit(1).truncationMode(.middle)
                    Text(detail(file)).font(.geist(12.5)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if isWide, let uploader {
                    Text(uploader.name.split(separator: " ").first.map(String.init) ?? "")
                        .font(.geist(13.5)).foregroundStyle(Palette.inkSoft)
                }
                if opening == file.id { BusyDots() } else { Avatar(user: uploader, size: 28) }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 58)
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
    }

    private func badge(_ file: API.ProjectFile) -> some View {
        let ext = (file.filename as NSString).pathExtension.uppercased()
        let tone: Color = switch FileKind.of(file) {
        case .video: Color(hex: 0xDCE6F3)
        case .document: Palette.dangerSoft
        case .image: Color(hex: 0xF3E6B8)
        case .sheet: Color(hex: 0xD6EFE2)
        case .other: Palette.fill
        }
        return Text(ext.isEmpty ? "DATEI" : String(ext.prefix(4)))
            .font(.geist(10.5, .bold))
            .foregroundStyle(Palette.inkSoft)
            .frame(width: 42, height: 42)
            .background(tone, in: .rect(cornerRadius: 10))
    }

    private func detail(_ file: API.ProjectFile) -> String {
        var parts = [ByteCountFormatter.string(fromByteCount: Int64(file.sizeBytes), countStyle: .file)]
        if let title = file.taskTitle { parts.append(title) }
        if let when = TicketFacts.relative(Timestamp.date(from: file.createdAt)) { parts.append(when) }
        return parts.joined(separator: " · ")
    }

    private func open(_ file: API.ProjectFile) {
        let attachment = file.attachment
        if attachment.isImage {
            animate(Motion.panel) { shell.lightbox = attachment }
            return
        }
        opening = file.id
        Task {
            defer { opening = nil }
            do { shell.quickLook = try await AttachmentCache.shared.fileURL(for: attachment, client: workspace.client) }
            catch { overlays.error(error) }
        }
    }

    private func upload(_ files: [UploadFile]) {
        guard let task = uploadTask else { return }
        uploading += files.count
        Task {
            defer { uploading = 0 }
            do {
                try await workspace.tasks.attach(files, to: task.id)
                await reload()
                await store.load(projectID)
                overlays.toast(files.count == 1 ? "Datei an \(task.key) hochgeladen" : "\(files.count) Dateien an \(task.key) hochgeladen",
                               tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }

    private func reload() async {
        do { try await store.loadFiles(projectID) }
        catch where error.isCancellation {}
        catch { overlays.error(error) }
    }
}
