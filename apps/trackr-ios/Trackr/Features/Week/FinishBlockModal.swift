//
//  "Block abschließen" — a task session on the week grid is over. How long
//  was worked (logged on the task), then what happens with the rest, asked
//  every time: carry it to the next work day, keep it for later
//  ("Nicht eingeplant"), or the task is done (its later blocks go).
//

import SwiftUI
import TrackrKit

struct FinishBlockRequest: Identifiable, Equatable {
    let id = UUID()
    let blockID: String
}

struct FinishBlockModal: View {
    let request: FinishBlockRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide

    @State private var worked = 60
    @State private var rest: FinishRest = .carry
    @State private var restMinutes = 60
    @State private var busy = false

    private var store: WeekStore { workspace.week }
    private var block: API.ScheduleBlock? { store.blocks.first { $0.id == request.blockID } }
    private var task: API.Task? { block?.taskId.flatMap { workspace.tasks.task(id: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Block abschließen").font(.geist(13)).foregroundStyle(Palette.secondary)
                    Spacer()
                    IconButton(systemImage: "xmark", size: 36, label: "Schließen") { close() }
                }

                if let task {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.key).font(.geist(13, .medium)).foregroundStyle(Palette.secondary)
                        Text(task.title)
                            .font(.panelTitle).tracking(-0.5)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(3)
                    }
                }

                HStack(spacing: 12) {
                    Text("Gearbeitet").font(.geist(14)).foregroundStyle(Palette.secondary).frame(width: 96, alignment: .leading)
                    Stepper(value: $worked, in: 0 ... 12 * 60, step: 15) {
                        Text(Format.duration(minutes: worked)).font(.geist(17, .semibold)).foregroundStyle(Palette.ink).monospacedDigit()
                    }
                }
                Text(budgetLine)
                    .font(.geist(13)).foregroundStyle(Palette.secondary)
                    .contentTransition(.numericText())

                Text("Und der Rest?").font(.label14).foregroundStyle(Palette.ink).padding(.top, 4)
                VStack(spacing: 8) {
                    option(.carry, icon: "arrow.turn.down.right",
                           title: "Rest am \(nextWorkdayLabel) planen",
                           detail: "Ein Block über \(Format.duration(minutes: restMinutes)) am nächsten Arbeitstag, im ersten freien Platz.")
                    if rest == .carry {
                        HStack(spacing: 12) {
                            Text("Rest").font(.geist(14)).foregroundStyle(Palette.secondary).frame(width: 84, alignment: .leading)
                            Stepper(value: $restMinutes, in: 15 ... 12 * 60, step: 15) {
                                Text(Format.duration(minutes: restMinutes)).font(.body15).foregroundStyle(Palette.ink).monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 14)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    option(.pool, icon: "tray",
                           title: "Rest später planen",
                           detail: "Die Aufgabe kommt zu „Nicht eingeplant“ – ziehe sie auf einen Tag, wenn du es weißt.")
                    option(.done, icon: "checkmark.circle",
                           title: "Aufgabe ist erledigt",
                           detail: "Setzt sie auf Done; spätere Blöcke werden entfernt.")
                }
                .animation(Motion.respecting(Motion.snappy), value: rest)
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 18 : 16)
            .padding(.bottom, 20)

            HStack(spacing: 10) {
                Spacer()
                SoftButton(title: "Abbrechen", height: 46) { close() }
                InkButton(title: "Abschließen", trailingIcon: "checkmark", isBusy: busy, height: 46) { finish() }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Palette.canvas.opacity(0.7), in: .rect) // square: the card clips the bottom corners
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .frame(maxWidth: isWide ? 560 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.rim))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
        .onAppear(perform: seed)
        .onChange(of: worked) { restMinutes = suggestedRest ?? restMinutes }
    }

    // MARK: - Parts

    private func option(_ value: FinishRest, icon: String, title: String, detail: String) -> some View {
        let isOn = rest == value
        return Button {
            animate(Motion.snappy) { rest = value }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isOn ? Palette.ink : Palette.tertiary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
                        Text(title).font(.geist(15, .semibold)).foregroundStyle(Palette.ink)
                    }
                    Text(detail).font(.geist(13)).foregroundStyle(Palette.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(isOn ? Palette.fill : Palette.surface, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? Palette.ink.opacity(0.85) : Palette.hairline, lineWidth: isOn ? 1.5 : 1))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.pressSoft)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Data

    /// Logged before this block.
    private var loggedBefore: Int { task?.loggedMinutes ?? 0 }

    /// This task's other open blocks after this one (already planned rest).
    private var plannedLater: Int {
        guard let block else { return 0 }
        return store.blocks
            .filter { other in
                other.id != block.id && other.taskId == block.taskId && !other.isFinished
                    && (other.date > block.date || (other.date == block.date && other.startMinute > block.startMinute))
            }
            .reduce(0) { $0 + $1.durationMinutes }
    }

    /// Estimate minus logged (incl. this block) minus what's already planned
    /// later; nil without an estimate.
    private var suggestedRest: Int? {
        guard let estimate = task?.estimate else { return nil }
        let left = estimate - loggedBefore - worked - plannedLater
        return left > 0 ? max(15, Int((Double(left) / 15).rounded(.up)) * 15) : 0
    }

    /// "Geschätzt 4h · erfasst 1h + 2h · später geplant 1h".
    private var budgetLine: String {
        var parts: [String] = []
        if let estimate = task?.estimate { parts.append("Geschätzt \(Format.duration(minutes: estimate))") }
        parts.append("erfasst \(Format.duration(minutes: loggedBefore + worked))")
        if plannedLater > 0 { parts.append("später geplant \(Format.duration(minutes: plannedLater))") }
        if let rest = suggestedRest { parts.append(rest > 0 ? "offen \(Format.duration(minutes: rest))" : "nichts mehr offen") }
        return parts.joined(separator: " · ")
    }

    private var nextWorkdayLabel: String {
        guard let block, let start = Day.date(from: block.date) else { return "nächsten Arbeitstag" }
        let calendar = Calendar.current
        var day = start
        for _ in 0 ..< 14 {
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            let iso = (calendar.component(.weekday, from: day) + 5) % 7 + 1
            if store.capacity.workDays.contains(iso) { break }
        }
        let names = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
        let iso = (calendar.component(.weekday, from: day) + 5) % 7 + 1
        return "\(names[iso - 1]), \(Format.day(day))"
    }

    /// Worked = the block as planned; the rest from the estimate. Nothing
    /// left of the estimate → "done" is the likely answer; no estimate → carry
    /// an hour (editable).
    private func seed() {
        guard let block else { return }
        worked = block.durationMinutes
        if let suggested = suggestedRest {
            if suggested > 0 {
                rest = .carry
                restMinutes = suggested
            } else {
                rest = .done
            }
        } else {
            rest = .carry
            restMinutes = 60
        }
    }

    // MARK: - Actions

    private func close() {
        animate(Motion.panel) { shell.finishBlock = nil }
    }

    private func finish() {
        guard !busy else { return }
        busy = true
        let choice = rest
        Task {
            defer { busy = false }
            do {
                try await store.finish(request.blockID, minutes: worked, rest: choice,
                                       restMinutes: choice == .carry ? restMinutes : nil)
                let logged = worked > 0 ? "\(Format.duration(minutes: worked)) erfasst" : "Abgeschlossen"
                let tail = switch choice {
                case .carry: " · Rest am \(nextWorkdayLabel)"
                case .pool: " · Rest unter „Nicht eingeplant“"
                case .done: " · Aufgabe erledigt"
                }
                overlays.toast(logged + tail, tone: .success)
                close()
            } catch {
                overlays.error(error)
            }
        }
    }
}
