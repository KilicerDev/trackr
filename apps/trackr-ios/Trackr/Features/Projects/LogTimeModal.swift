//
//  "Zeit buchen" — log time on one of a project's tasks after the fact:
//  task, day, duration, note. Built like the other cards.
//

import SwiftUI
import TrackrKit

struct LogTimeModal: View {
    let request: LogTimeRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide

    @State private var taskID: String?
    @State private var day = Day.string(from: .now)
    @State private var minutes = 60
    @State private var note = ""
    @State private var isSaving = false
    @State private var menu: Menu?

    private enum Menu { case task, day, duration }

    private var tasks: [API.Task] {
        let all = workspace.projectDetails.tasks(of: request.projectID)
        return ProjectFacts.openTasks(all) + all.filter { $0.taskStatus.isClosed }
    }

    private var task: API.Task? { taskID.flatMap { id in tasks.first { $0.id == id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Zeit buchen").font(.geist(13)).foregroundStyle(Palette.secondary)
                    Spacer()
                    IconButton(systemImage: "xmark", size: 36, label: "Schließen") { close() }
                }
                Text(Format.duration(minutes: minutes))
                    .font(.geist(44, .semibold)).tracking(-1)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(minutes)))
                    .foregroundStyle(Palette.ink)
                FlowLayout(spacing: 8) {
                    Button { menu = .task } label: {
                        FieldChip(title: task?.title ?? "Aufgabe wählen", isSet: task != nil) {
                            StatusGlyph(status: task?.taskStatus ?? .todo)
                        }
                    }
                    .buttonStyle(.press)
                    .popup(isPresented: binding(.task), width: 320) {
                        PopupList(title: "Aufgabe", options: tasks, isSelected: { $0.id == taskID }, label: \.title) { t in
                            StatusGlyph(status: t.taskStatus).frame(width: 18)
                        } select: { t in
                            menu = nil
                            animate { taskID = t.id }
                        }
                    }

                    Button { menu = .day } label: {
                        FieldChip(title: "\(WeekFacts.weekday(day)) \(Format.day(day) ?? "")", isSet: true) {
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

                    Button { menu = .duration } label: {
                        FieldChip(title: "Dauer", isSet: true) {
                            Image(systemName: "clock").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                        }
                    }
                    .buttonStyle(.press)
                    .popup(isPresented: binding(.duration), width: 290) {
                        DurationPopup(title: "Dauer", minutes: minutes, allowsClear: false) { picked in
                            menu = nil
                            if let picked { animate { minutes = max(picked, 5) } }
                        }
                    }
                }
                TextField("Notiz, z. B. „Schnitt Szene 1–3“", text: $note)
                    .font(.body15)
                    .foregroundStyle(Palette.inkSoft)
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 20 : 18)
            .padding(.bottom, 20)

            HStack(spacing: 10) {
                Spacer()
                SoftButton(title: "Abbrechen", height: 46) { close() }
                InkButton(title: "Buchen", trailingIcon: "arrow.right", isBusy: isSaving, height: 46) { save() }
                    .opacity(task == nil ? 0.5 : 1)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Palette.canvas.opacity(0.7), in: .rect) // square: the card clips the bottom corners
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .frame(maxWidth: isWide ? 560 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
        .onAppear {
            taskID = request.taskID
                ?? workspace.timer.running.flatMap { r in tasks.first { $0.id == r.taskID }?.id }
                ?? ProjectFacts.openTasks(tasks).first?.id
        }
    }

    private func binding(_ which: Menu) -> Binding<Bool> {
        Binding(get: { menu == which }, set: { if $0 { menu = which } else if menu == which { menu = nil } })
    }

    private func close() {
        animate(Motion.panel) { shell.logTime = nil }
    }

    private func save() {
        guard let task else { menu = .task; return }
        guard !isSaving else { return }
        isSaving = true
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { isSaving = false }
            do {
                try await workspace.tasks.logTime(on: task.id, minutes: minutes, day: day, note: text.isEmpty ? nil : text)
                await workspace.projectDetails.load(request.projectID)
                close()
                overlays.toast("\(Format.duration(minutes: minutes)) auf \(task.key) gebucht", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}
