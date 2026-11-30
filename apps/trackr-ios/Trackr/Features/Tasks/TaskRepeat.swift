//
//  "Wiederholen": a task's repeat series (web parity: the Inspector's Repeat
//  row). The series is its own record — a template snapshot of the task plus
//  a schedule — so it has its own endpoint, not a task field. The row shows
//  it; the card sets it up, edits, pauses or stops it.
//

import SwiftUI
import TrackrKit

/// What "Wiederholen" opens for.
struct RepeatRequest: Identifiable, Equatable {
    let id = UUID()
    let taskID: String
}

// MARK: - Words

enum RepeatFacts {
    static let weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    private static let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August",
                                 "September", "Oktober", "November", "Dezember"]

    static func label(_ freq: API.RecurrenceRule.Freq) -> String {
        switch freq {
        case .daily: "Täglich"
        case .weekly: "Wöchentlich"
        case .monthly: "Monatlich"
        case .yearly: "Jährlich"
        }
    }

    static func unit(_ freq: API.RecurrenceRule.Freq) -> String {
        switch freq {
        case .daily: "Tage"
        case .weekly: "Wochen"
        case .monthly: "Monate"
        case .yearly: "Jahre"
        }
    }

    /// ISO weekday (1 = Monday) of a "yyyy-MM-dd" day.
    static func isoWeekday(_ day: String) -> Int {
        guard let date = Day.date(from: day) else { return 1 }
        return (Calendar(identifier: .gregorian).component(.weekday, from: date) + 5) % 7 + 1
    }

    /// "Wöchentlich · Mo, Do", "Alle 2 Monate · am 15.", "Jährlich · 3. März".
    static func describe(_ s: API.RecurrenceSchedule) -> String {
        let r = s.rule
        var parts = [r.interval > 1 ? "Alle \(r.interval) \(unit(r.freq))" : label(r.freq)]
        switch r.freq {
        case .weekly:
            let days = (r.weekdays?.isEmpty == false ? r.weekdays! : [isoWeekday(s.startsOn)]).sorted()
            parts.append(days.map { weekdays[($0 - 1) % 7] }.joined(separator: ", "))
        case .monthly:
            parts.append("am \(r.monthDay ?? Int(s.startsOn.suffix(2)) ?? 1).")
        case .yearly:
            let pieces = s.startsOn.split(separator: "-").compactMap { Int($0) }
            if pieces.count == 3 { parts.append("\(pieces[2]). \(months[(pieces[1] - 1) % 12])") }
        case .daily:
            break
        }
        return parts.joined(separator: " · ")
    }

    static let dueChoices: [Int?] = [nil, 0, 1, 2, 3, 5, 7, 14]

    static func dueLabel(_ offset: Int?) -> String {
        switch offset {
        case nil: "Kein Fälligkeitsdatum"
        case 0?: "Am Tag der Erstellung"
        case 1?: "1 Tag nach der Erstellung"
        case let n?: "\(n) Tage nach der Erstellung"
        }
    }

    static func pausedReason(_ reason: String?) -> String? {
        switch reason {
        case "owner_missing": "Automatisch pausiert: Die Person, die sie eingerichtet hat, hat kein Konto mehr. Fortsetzen, um sie zu übernehmen."
        case "no_permission": "Automatisch pausiert: Die Person, die sie eingerichtet hat, darf hier keine Aufgaben mehr erstellen. Fortsetzen, um sie zu übernehmen."
        case "project_archived": "Automatisch pausiert, weil das Projekt archiviert ist."
        default: nil
        }
    }
}

// MARK: - Row

/// The panel's "Wiederholen" value: the series in words, or "Keine".
struct RepeatValue: View {
    let taskID: String
    let canEdit: Bool

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell

    var body: some View {
        let looked = workspace.tasks.recurrences[taskID]
        let series = looked ?? nil
        Button {
            animate(Motion.panel) { shell.repeatEditor = RepeatRequest(taskID: taskID) }
        } label: {
            HStack(spacing: 8) {
                if let series {
                    Image(systemName: "repeat")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(series.paused ? Palette.tertiary : Palette.ink)
                    Text(RepeatFacts.describe(series.schedule))
                        .font(.body15)
                        .foregroundStyle(series.paused || series.nextRunAt == nil ? Palette.secondary : Palette.ink)
                        .lineLimit(1)
                    if series.paused || series.nextRunAt == nil {
                        Pill(text: series.paused ? "Pausiert" : "Beendet", size: .small)
                    }
                } else {
                    Text(looked == nil ? "…" : "Keine Wiederholung")
                        .font(.body15).foregroundStyle(Palette.tertiary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
        .disabled(!canEdit && series == nil)
        .task(id: taskID) {
            try? await workspace.tasks.loadRecurrence(for: taskID)
        }
    }
}

// MARK: - Card

struct RepeatModal: View {
    let request: RepeatRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide

    @State private var freq: API.RecurrenceRule.Freq = .weekly
    @State private var interval = 1
    @State private var weekdays: Set<Int> = []
    @State private var monthDay = 1
    @State private var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
    @State private var startsOn = Day.string(from: .now)
    @State private var endsOn: String?
    @State private var dueOffset: Int?
    @State private var refreshTemplate = false
    @State private var stage: Stage = .main
    @State private var busy = false

    private enum Stage { case main, starts, ends, confirmStop }

    private var store: TaskStore { workspace.tasks }
    private var series: API.RecurrenceSeries? { store.recurrences[request.taskID] ?? nil }
    private var task: API.Task? { store.task(id: request.taskID) }
    private var canEdit: Bool { store.details[request.taskID]?.canEdit ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: "repeat").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Wiederholen").font(.geist(15, .semibold)).foregroundStyle(Palette.ink)
                    Spacer()
                    IconButton(systemImage: "xmark", size: 36, label: "Schließen") { close() }
                }

                switch stage {
                case .main: form
                case .starts:
                    calendar(title: "Beginnt", day: startsOn) { picked in
                        if let picked { startsOn = picked }
                    }
                case .ends:
                    calendar(title: "Endet", day: endsOn) { endsOn = $0 }
                case .confirmStop: confirmStop
                }
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 18 : 16)
            .padding(.bottom, 18)
            .animation(Motion.respecting(Motion.snappy), value: stage)

            if stage == .main, canEdit { footer }
        }
        .frame(maxWidth: isWide ? 520 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.rim))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
        .onAppear(perform: seed)
    }

    // MARK: - Form

    @ViewBuilder
    private var form: some View {
        Text(RepeatFacts.describe(schedule))
            .font(.panelTitle).tracking(-0.5)
            .foregroundStyle(Palette.ink)
            .contentTransition(.interpolate)

        ViewThatFits(in: .horizontal) {
            SegmentedSwitch(options: API.RecurrenceRule.Freq.allCases, selection: freqBinding, title: RepeatFacts.label)
            SegmentedSwitch(options: API.RecurrenceRule.Freq.allCases, selection: freqBinding) {
                switch $0 { case .daily: "Tag"; case .weekly: "Woche"; case .monthly: "Monat"; case .yearly: "Jahr" }
            }
        }
        .disabled(!canEdit)

        VStack(spacing: 2) {
            row("Alle") {
                Stepper(value: $interval, in: 1 ... API.RecurrenceRule.maxInterval(freq)) {
                    Text("\(interval) \(RepeatFacts.unit(freq))").font(.body15).foregroundStyle(Palette.ink).monospacedDigit()
                }
                .disabled(!canEdit)
            }
            if freq == .weekly {
                row("Am") { weekdayPicker }
            }
            if freq == .monthly {
                row("Tag im Monat") {
                    Stepper(value: $monthDay, in: 1 ... 31) {
                        Text("\(monthDay).").font(.body15).foregroundStyle(Palette.ink).monospacedDigit()
                    }
                    .disabled(!canEdit)
                }
            }
            row("Uhrzeit") {
                DatePicker("Uhrzeit", selection: $time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .disabled(!canEdit)
            }
            row("Beginnt") {
                valueButton(Format.day(startsOn, withYear: true) ?? startsOn) { stage = .starts }
            }
            row("Endet") {
                valueButton(Format.day(endsOn, withYear: true) ?? "Nie", isSet: endsOn != nil) { stage = .ends }
            }
            row("Fällig") {
                Menu {
                    ForEach(RepeatFacts.dueChoices, id: \.self) { offset in
                        Button(RepeatFacts.dueLabel(offset)) { dueOffset = offset }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(RepeatFacts.dueLabel(dueOffset)).font(.body15).foregroundStyle(Palette.ink).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.secondary)
                    }
                }
                .tint(.primary)
                .disabled(!canEdit)
            }
        }

        if let series {
            VStack(alignment: .leading, spacing: 6) {
                if let reason = RepeatFacts.pausedReason(series.pausedReason) {
                    Text(reason).font(.geist(13)).foregroundStyle(Palette.secondary)
                } else if series.paused {
                    Text("Pausiert – es entstehen keine neuen Aufgaben.").font(.geist(13)).foregroundStyle(Palette.secondary)
                } else if let next = Timestamp.date(from: series.nextRunAt) {
                    Text("Nächste: \(Format.day(next, withYear: true))").font(.geist(13)).foregroundStyle(Palette.secondary)
                } else {
                    Text("Beendet – vor dem Enddatum entstehen keine neuen Kopien.").font(.geist(13)).foregroundStyle(Palette.secondary)
                }
                if canEdit {
                    HStack(spacing: 10) {
                        ToggleSwitch(isOn: $refreshTemplate)
                        Text("Diese Aufgabe als Vorlage verwenden").font(.geist(13.5)).foregroundStyle(Palette.inkSoft)
                    }
                }
            }
        } else {
            Text("Neue Aufgaben übernehmen Titel, Beschreibung, Checkliste, Zuständige, Priorität, Tags und Schätzung dieser Aufgabe im aktuellen Stand.")
                .font(.geist(13)).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var weekdayPicker: some View {
        HStack(spacing: 4) {
            ForEach(1 ... 7, id: \.self) { day in
                let isOn = weekdays.contains(day)
                Button {
                    animate(Motion.snappy) {
                        // A weekly rule always keeps at least one day.
                        if isOn { if weekdays.count > 1 { weekdays.remove(day) } } else { weekdays.insert(day) }
                    }
                } label: {
                    Text(RepeatFacts.weekdays[day - 1])
                        .font(.geist(12.5, .medium))
                        .foregroundStyle(isOn ? Palette.surface : Palette.inkSoft)
                        .frame(width: 32, height: 32)
                        .background(isOn ? Palette.ink : Palette.fill, in: .circle)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .disabled(!canEdit)
    }

    private func row<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.geist(14)).foregroundStyle(Palette.secondary).frame(width: 96, alignment: .leading)
            value()
            Spacer(minLength: 0)
        }
        .frame(minHeight: 40)
    }

    private func valueButton(_ title: String, isSet: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body15).foregroundStyle(isSet ? Palette.ink : Palette.secondary)
        }
        .buttonStyle(.pressSoft)
        .disabled(!canEdit)
    }

    private func calendar(title: String, day: String?, pick: @escaping (String?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { stage = .main } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    Text(title)
                }
                .font(.geist(13.5, .medium)).foregroundStyle(Palette.secondary)
            }
            .buttonStyle(.press)
            CalendarPopup(day: day) { picked in
                pick(picked)
                stage = .main
            }
        }
    }

    private var confirmStop: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Wiederholung dieser Aufgabe beenden?").font(.geist(17, .semibold)).foregroundStyle(Palette.ink)
            Text("Es werden keine neuen Aufgaben mehr erstellt. Bereits erstellte Aufgaben bleiben erhalten.")
                .font(.geist(14)).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer()
                SoftButton(title: "Abbrechen", height: 44) { stage = .main }
                Button(action: stop) {
                    Group {
                        if busy { BusyDots(color: .white) } else { Text("Beenden").font(.geist(15, .semibold)) }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(height: 44)
                    .background(Palette.danger, in: .capsule)
                }
                .buttonStyle(.press)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let series {
                SoftButton(title: series.paused ? "Fortsetzen" : "Pausieren", height: 46) { setPaused(!series.paused) }
                IconButton(systemImage: "stop.circle", size: 46, label: "Wiederholung beenden") { stage = .confirmStop }
            }
            Spacer()
            InkButton(title: series == nil ? "Wiederholen" : "Speichern", trailingIcon: "arrow.right", isBusy: busy, height: 46) { save() }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Palette.canvas.opacity(0.7), in: .rect) // square: the card clips the bottom corners
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    // MARK: - Data

    private var freqBinding: Binding<API.RecurrenceRule.Freq> {
        Binding(get: { freq }, set: { picked in
            freq = picked
            interval = min(interval, API.RecurrenceRule.maxInterval(picked))
        })
    }

    private var timeString: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return String(format: "%02d:%02d", c.hour ?? 9, c.minute ?? 0)
    }

    private var schedule: API.RecurrenceSchedule {
        API.RecurrenceSchedule(
            rule: API.RecurrenceRule(
                freq: freq, interval: interval,
                weekdays: freq == .weekly ? weekdays.sorted() : nil,
                monthDay: freq == .monthly ? monthDay : nil
            ),
            time: timeString,
            timezone: series?.schedule.timezone ?? TimeZone.current.identifier,
            startsOn: startsOn,
            endsOn: endsOn
        )
    }

    /// The form from the series, or sensible defaults for a new one: weekly on
    /// today's weekday at 09:00, due the day it's made when the task has a due date.
    private func seed() {
        guard let s = series?.schedule else {
            weekdays = [RepeatFacts.isoWeekday(startsOn)]
            monthDay = Int(startsOn.suffix(2)) ?? 1
            dueOffset = task?.due == nil ? nil : 0
            return
        }
        freq = s.rule.freq
        interval = s.rule.interval
        weekdays = Set(s.rule.weekdays ?? [RepeatFacts.isoWeekday(s.startsOn)])
        monthDay = s.rule.monthDay ?? Int(s.startsOn.suffix(2)) ?? 1
        let hm = s.time.split(separator: ":").compactMap { Int($0) }
        if hm.count == 2 { time = Calendar.current.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: .now) ?? time }
        startsOn = s.startsOn
        endsOn = s.endsOn
        dueOffset = series?.dueOffsetDays
    }

    // MARK: - Actions

    private func close() {
        animate(Motion.panel) { shell.repeatEditor = nil }
    }

    private func save() {
        guard !busy else { return }
        if let endsOn, endsOn < startsOn {
            overlays.toast("Das Ende liegt vor dem Beginn")
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await store.setRecurrence(for: request.taskID, schedule: schedule,
                                              dueOffsetDays: dueOffset, refreshTemplate: refreshTemplate)
                overlays.toast("Wiederholung gespeichert", tone: .success)
                close()
            } catch {
                overlays.error(error)
            }
        }
    }

    private func setPaused(_ paused: Bool) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await store.setRecurrencePaused(paused, for: request.taskID) }
            catch { overlays.error(error) }
        }
    }

    private func stop() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await store.stopRecurrence(for: request.taskID)
                overlays.toast("Wiederholung beendet", tone: .success)
                close()
            } catch {
                overlays.error(error)
            }
        }
    }
}
