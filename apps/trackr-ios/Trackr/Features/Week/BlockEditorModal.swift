//
//  "+ Block" — a meeting, lunch or focus time of your own on the week
//  grid; also edits and deletes one. Built like the new-task card: kind
//  switch on top, big title, then day / time / length / place chips.
//

import SwiftUI
import TrackrKit

/// What the block editor opens with: an existing block, or a day and time.
struct BlockEditorRequest: Identifiable, Equatable {
    let id = UUID()
    var block: API.ScheduleBlock?
    var date: String = Day.string(from: .now)
    var start: Int = 12 * 60
}

struct BlockEditorModal: View {
    let request: BlockEditorRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide

    @State private var kind: ScheduleBlockKind = .event
    @State private var title = ""
    @State private var location = ""
    @State private var date = ""
    @State private var start = 12 * 60
    @State private var duration = 60
    @State private var isSaving = false
    @State private var shake = 0
    @State private var menu: Menu?
    @FocusState private var focus: Field?

    private enum Field { case title, location }
    private enum Menu { case day, time, length }

    private var isEditing: Bool { request.block != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    SegmentedSwitch(options: [ScheduleBlockKind.event, .break, .focus], selection: $kind) { kind in
                        switch kind {
                        case .event: "Termin"
                        case .break: "Pause"
                        default: "Fokus"
                        }
                    }
                    .fixedSize()
                    Spacer()
                    IconButton(systemImage: "xmark", size: 36, label: "Schließen") { close() }
                }

                TextField(placeholder, text: $title)
                    .font(.panelTitle)
                    .tracking(-0.5)
                    .foregroundStyle(Palette.ink)
                    .focused($focus, equals: .title)
                    .submitLabel(.done)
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

                if kind == .event {
                    HStack(spacing: 8) {
                        Image(systemName: "mappin.and.ellipse").font(.system(size: 13)).foregroundStyle(Palette.tertiary)
                        TextField("Ort oder Link (z. B. Teams)", text: $location)
                            .font(.body15)
                            .foregroundStyle(Palette.inkSoft)
                            .focused($focus, equals: .location)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                chips
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 20 : 18)
            .padding(.bottom, 20)
            .animation(Motion.respecting(Motion.snappy), value: kind)

            footer
        }
        .frame(maxWidth: isWide ? 620 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.rim))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
        .onAppear(perform: setUp)
        .onChange(of: kind) { old, new in
            // Swap the suggested title along with the kind, never a typed one.
            if title.isEmpty || title == defaultTitle(old) { title = defaultTitle(new) }
        }
    }

    // MARK: - Parts

    private var chips: some View {
        FlowLayout(spacing: 8) {
            Button { menu = .day } label: {
                FieldChip(title: "\(WeekFacts.weekday(date)) \(Format.day(date) ?? "")", isSet: true) {
                    Image(systemName: "calendar").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.day), width: 300) {
                CalendarPopup(day: date) { day in
                    menu = nil
                    if let day { animate { date = day } }
                }
            }

            Button { menu = .time } label: {
                FieldChip(title: WeekFacts.timeRange(start, start + duration), isSet: true) {
                    Image(systemName: "clock").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.time), width: 300) {
                TimePopup(minute: start, latest: 24 * 60 - duration) { minute in
                    animate { start = minute }
                }
            }

            Button { menu = .length } label: {
                FieldChip(title: Format.duration(minutes: duration), isSet: true) {
                    Image(systemName: "hourglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.length), width: 290) {
                DurationPopup(title: "Länge", minutes: duration, allowsClear: false) { minutes in
                    menu = nil
                    if let minutes { animate { duration = min(max(minutes, 15), 24 * 60 - start) } }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if isEditing {
                Button(action: delete) {
                    Label("Löschen", systemImage: "trash")
                        .font(.geist(14.5, .medium))
                        .foregroundStyle(Palette.danger)
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                }
                .buttonStyle(.press)
            }
            Spacer()
            SoftButton(title: "Abbrechen", height: 46) { close() }
            InkButton(title: isEditing ? "Speichern" : "Block anlegen", trailingIcon: "arrow.right", isBusy: isSaving, height: 46) { save() }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Palette.canvas.opacity(0.7), in: .rect) // square: the card clips the bottom corners
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    // MARK: - Data

    private var placeholder: String {
        switch kind {
        case .event: "Worum geht's?"
        case .break: "Mittag"
        default: "Fokus · keine Meetings"
        }
    }

    private func defaultTitle(_ kind: ScheduleBlockKind) -> String {
        switch kind {
        case .break: "Mittag"
        case .focus: "Fokus · keine Meetings"
        default: ""
        }
    }

    private func binding(_ which: Menu) -> Binding<Bool> {
        Binding(get: { menu == which }, set: { if $0 { menu = which } else if menu == which { menu = nil } })
    }

    // MARK: - Actions

    private func setUp() {
        if let block = request.block {
            kind = block.kind == .task ? .event : block.kind
            title = block.title ?? ""
            location = block.location ?? ""
            date = block.date
            start = block.startMinute
            duration = block.durationMinutes
        } else {
            kind = .event
            date = request.date
            start = request.start
            duration = 60
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                focus = .title
            }
        }
    }

    private func close() {
        focus = nil
        animate(Motion.panel) { shell.blockEditor = nil }
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            shake += 1
            focus = .title
            return
        }
        guard !isSaving else { return }
        isSaving = true
        let place = kind == .event ? location.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        Task {
            defer { isSaving = false }
            do {
                if let block = request.block {
                    try await workspace.week.update(block.id, ScheduleBlockPatch(
                        date: date, startMinute: start, durationMinutes: duration, title: name, location: place
                    ))
                } else {
                    if !workspace.week.dates.contains(date) { await workspace.week.load(containing: date) }
                    try await workspace.week.create(NewScheduleBlock(
                        kind: kind, title: name, location: place.isEmpty ? nil : place,
                        date: date, startMinute: start, durationMinutes: duration
                    ))
                }
                close()
            } catch {
                overlays.error(error)
            }
        }
    }

    private func delete() {
        guard let block = request.block else { return }
        Task {
            do {
                try await workspace.week.delete(block.id)
                close()
                overlays.toast("Block gelöscht", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}

/// Start time: hour chips and the quarter.
struct TimePopup: View {
    let minute: Int
    let latest: Int
    let select: (Int) -> Void

    @State private var hour = 12
    @State private var quarter = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PopupHeader(title: "Beginn")
            FlowLayout(spacing: 6) {
                ForEach(0 ... 23, id: \.self) { h in
                    let isOn = h == hour
                    Button {
                        animate(Motion.snappy) { hour = h }
                        emit()
                    } label: {
                        Text(String(format: "%02d", h))
                            .font(.geist(14, isOn ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isOn ? Palette.surface : Palette.ink)
                            .frame(width: 44, height: 34)
                            .background(isOn ? Palette.ink : Palette.fill, in: .rect(cornerRadius: 10))
                    }
                    .buttonStyle(.press)
                }
            }
            SegmentedSwitch(options: [0, 15, 30, 45], selection: $quarter) { ":\(String(format: "%02d", $0))" }
                .fixedSize()
                .onChange(of: quarter) { emit() }
        }
        .padding(10)
        .onAppear {
            hour = minute / 60
            quarter = (minute % 60) / 15 * 15
        }
    }

    private func emit() {
        select(min(hour * 60 + quarter, latest))
    }
}
