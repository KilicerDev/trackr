//
//  Meine Woche — plan tasks into time. Wide windows: the header (capacity,
//  Heute, ‹ ›, + Block), the Mon–Fri grid and "Nicht eingeplant" on the
//  right to drag from. Phones: a day strip, the unplanned tasks as a row
//  of cards, one day's grid below.
//

import SwiftUI
import TrackrKit

struct WeekScreen: View {
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide
    @State private var drag = WeekDrag()
    /// Phones: the one day shown.
    @State private var day = Day.string(from: .now)

    private var store: WeekStore { workspace.week }

    var body: some View {
        VStack(alignment: .leading, spacing: isWide ? 20 : 12) {
            header
                .padding(.horizontal, isWide ? 8 : 16)
                .padding(.trailing, isWide ? 16 : 0)

            if isWide {
                HStack(alignment: .top, spacing: 18) {
                    WeekGrid(dates: visibleDates)
                        .background(Palette.surface)
                        .clipShape(.rect(cornerRadius: Radius.board))
                        .overlay(RoundedRectangle(cornerRadius: Radius.board).strokeBorder(Palette.hairline))
                        .overlay { stateOverlay }
                    UnplannedPanel(layout: .column, targetDay: targetDay)
                        .frame(width: 290)
                }
                .padding(.trailing, 24)
                .padding(.bottom, 24)
            } else {
                DayStrip(dates: visibleDates, selection: $day)
                    .padding(.horizontal, 16)
                UnplannedPanel(layout: .row, targetDay: day)
                WeekGrid(dates: [day], scrolls: true)
                    .background(Palette.surface)
                    .clipShape(.rect(cornerRadius: Radius.board))
                    .overlay(RoundedRectangle(cornerRadius: Radius.board).strokeBorder(Palette.hairline))
                    .overlay { stateOverlay }
                    .padding(.horizontal, 16)
                    .padding(.bottom, dockClearance)
            }
        }
        .overlay(alignment: .topLeading) { ghost }
        .coordinateSpace(.named(weekSpace))
        .environment(drag)
        .task {
            if store.state == .idle { await store.load() }
            if workspace.tasks.state == .idle { await workspace.tasks.load() }
        }
        .onChange(of: store.start) {
            if !store.dates.contains(day) { day = store.dates.first ?? day }
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        if isWide {
            HStack(alignment: .center, spacing: 10) {
                ScreenHeader(title: "Meine Woche", subtitle: subtitle)
                Spacer(minLength: 12)
                CapacityPill()
                navigation
                InkButton(title: "Block", leadingIcon: "plus", height: 46) { newBlock() }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        ScreenHeader(title: "Meine Woche")
                        Spacer(minLength: 8)
                        CapacityPill(isCompact: true).fixedSize()
                    }
                    Text(subtitle).font(.geist(15)).foregroundStyle(Palette.secondary)
                }
                HStack(spacing: 8) {
                    navigation
                    Spacer(minLength: 0)
                    Button(action: newBlock) {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Palette.surface)
                            .frame(width: 44, height: 44)
                            .background(Palette.ink, in: .circle)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("Block anlegen")
                }
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            SoftButton(title: "Heute", height: 44) { go(to: Day.string(from: .now)) }
                .fixedSize()
            IconButton(systemImage: "chevron.left", size: 44, label: "Vorige Woche") { shift(by: -7) }
            IconButton(systemImage: "chevron.right", size: 44, label: "Nächste Woche") { shift(by: 7) }
        }
    }

    /// "KW 48 · 23. – 27. November · 9 Aufgaben eingeplant, 4 offen".
    private var subtitle: String {
        let taskIDs = Set(store.blocks.compactMap(\.taskId))
        let open = taskIDs.filter { id in !(workspace.tasks.task(id: id)?.taskStatus.isClosed ?? false) }.count
        var line = WeekFacts.title(dates: visibleDates)
        if !taskIDs.isEmpty {
            line += " · \(Format.count(taskIDs.count, "Aufgabe", "Aufgaben")) eingeplant, \(open) offen"
        }
        return line
    }

    // MARK: - Content

    /// Mon–Fri, plus the weekend when something is planned there.
    private var visibleDates: [String] {
        let dates = store.dates
        guard dates.count == 7 else { return dates }
        let weekend = dates.suffix(2).filter { !store.blocks(on: $0).isEmpty }
        return Array(dates.prefix(5)) + (weekend.isEmpty ? [] : Array(dates.suffix(2)))
    }

    /// Where "Einplanen" puts a task on wide windows: today if it's in the
    /// shown week, else the week's Monday.
    private var targetDay: String {
        let today = Day.string(from: .now)
        return store.dates.contains(today) ? today : (store.dates.first ?? today)
    }

    @ViewBuilder
    private var stateOverlay: some View {
        if store.blocks.isEmpty {
            switch store.state {
            case .failed(let message) where message == WeekStore.serverTooOld:
                EmptyState(icon: "arrow.up.circle", title: "Server-Update nötig", message: message)
                    .background(Palette.raised.opacity(0.9), in: .rect(cornerRadius: 24))
            case .failed(let message):
                EmptyState(icon: "wifi.exclamationmark", title: "Keine Verbindung", message: message,
                           action: ("Erneut versuchen", { Task { await store.load() } }))
                    .background(Palette.raised.opacity(0.9), in: .rect(cornerRadius: 24))
            case .idle, .loading:
                BusyDots()
            case .loaded:
                EmptyView()
            }
        }
    }

    /// The card under the finger while dragging.
    @ViewBuilder
    private var ghost: some View {
        if let payload = drag.payload {
            Group {
                switch payload {
                case .block(let block):
                    WeekBlockCard(block: block)
                case .task(let task, _):
                    UnplannedCard(task: task)
                }
            }
            .frame(width: drag.cardSize.width, height: drag.cardSize.height)
            .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
            .rotationEffect(.degrees(1.5))
            .offset(x: drag.location.x - drag.grab.width, y: drag.location.y - drag.grab.height)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    // MARK: - Actions

    private func shift(by days: Int) {
        guard let monday = Day.date(from: store.start),
              let next = Calendar.current.date(byAdding: .day, value: days, to: monday) else { return }
        go(to: Day.string(from: next))
    }

    private func go(to date: String) {
        day = date
        Task { await store.load(containing: date) }
    }

    private func newBlock() {
        let date = isWide ? targetDay : day
        let now = WeekFacts.nowMinute()
        let start = date == Day.string(from: .now) ? min(max(Int((Double(now) / 15).rounded(.up)) * 15, 8 * 60), 20 * 60) : 12 * 60
        animate(Motion.panel) { shell.blockEditor = BlockEditorRequest(date: date, start: start) }
    }
}

/// "Kapazität ▬▬▬ 20h 15m / 40h".
struct CapacityPill: View {
    var isCompact = false
    @Environment(Workspace.self) private var workspace

    var body: some View {
        let store = workspace.week
        let booked = store.bookedMinutes
        let capacity = max(store.capacityMinutes, 1)
        HStack(spacing: 10) {
            if !isCompact {
                Text("Kapazität").font(.geist(13.5)).foregroundStyle(Palette.secondary)
            }
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.cardBorder)
                Capsule()
                    .fill(booked > capacity ? Palette.overrun : Palette.lime)
                    .frame(width: (isCompact ? 44 : 110) * min(CGFloat(booked) / CGFloat(capacity), 1))
            }
            .frame(width: isCompact ? 44 : 110, height: 6)
            HStack(spacing: 3) {
                Text(Format.duration(minutes: booked)).font(.geist(13.5, .semibold)).foregroundStyle(Palette.ink)
                Text("/ \(Format.duration(minutes: store.capacityMinutes))").font(.geist(13.5)).foregroundStyle(Palette.secondary)
            }
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(booked)))
        }
        .padding(.horizontal, 14)
        .frame(height: isCompact ? 34 : 44)
        .background(Palette.fill.opacity(0.9), in: .capsule)
        .animation(Motion.respecting(Motion.snappy), value: booked)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Kapazität \(Format.duration(minutes: booked)) von \(Format.duration(minutes: store.capacityMinutes))")
    }
}

/// Phones: Mo–Fr pills with their load; the chosen day in ink.
struct DayStrip: View {
    let dates: [String]
    @Binding var selection: String
    @Environment(Workspace.self) private var workspace
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 6) {
            ForEach(dates, id: \.self) { date in
                let isOn = date == selection
                let booked = workspace.week.bookedMinutes(on: date)
                let capacity = max(workspace.week.capacity.minutesPerDay, 1)
                Button {
                    animate(Motion.snappy) { selection = date }
                } label: {
                    VStack(spacing: 5) {
                        Text(WeekFacts.weekday(date)).font(.geist(12))
                        Text(WeekFacts.dayNumber(date)).font(.geist(16, .semibold))
                        ZStack(alignment: .leading) {
                            Capsule().fill(isOn ? Palette.surface.opacity(0.2) : Palette.cardBorder)
                            Capsule().fill(Palette.lime).frame(width: 26 * min(CGFloat(booked) / CGFloat(capacity), 1))
                        }
                        .frame(width: 26, height: 3)
                    }
                    .foregroundStyle(isOn ? Palette.surface : Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background {
                        if isOn {
                            RoundedRectangle(cornerRadius: 16).fill(Palette.ink)
                                .matchedGeometryEffect(id: "day", in: namespace)
                        } else if date == Day.string(from: .now) {
                            RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.ink.opacity(0.25))
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}
