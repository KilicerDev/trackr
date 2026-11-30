//
//  The time grid (the whole day, scrolling): hour axis, a header per day (date, booked / capacity,
//  a load bar), the day columns with their blocks, the red "now" line and,
//  while something is dragged, a dashed preview where it would land.
//
//  Blocks: tap opens (task → panel, own block → editor); long-press lifts
//  it to drag to another time or day, or — released in place — shows its
//  menu (open, finish, split, timer, take off); the grip at the bottom resizes.
//  A finished block (session over, time logged) stays as a muted record.
//

import SwiftUI
import TrackrKit

struct WeekGrid: View {
    let dates: [String]
    /// Phones: one day in a scroll view with a fixed hour height.
    var scrolls = false

    @Environment(Workspace.self) private var workspace
    @Environment(WeekDrag.self) private var drag

    static let axisWidth: CGFloat = 52
    static let headerHeight: CGFloat = 64

    private var store: WeekStore { workspace.week }

    /// The whole day; the grid scrolls.
    private let hours = 0 ... 23
    @State private var position = ScrollPosition(idType: String.self)
    @State private var offset: CGFloat = 0
    @State private var maxOffset: CGFloat = 0
    /// The visible part of the grid, in `weekSpace` (auto-scroll edges).
    @State private var viewport: CGRect = .zero

    var body: some View {
        VStack(spacing: 0) {
            // Phones pick the day in the strip above, which shows its load.
            if !scrolls { headers }

            GeometryReader { geo in
                // Wide: about eleven hours in view; phones: a fixed hour.
                let hourHeight = scrolls ? 60 : max(48, (geo.size.height - 20) / 11)
                ScrollView {
                    grid(hourHeight: hourHeight)
                        .padding(.vertical, 10)
                }
                .scrollPosition($position)
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: [CGFloat].self) { scroll in
                    [scroll.contentOffset.y, scroll.contentSize.height - scroll.containerSize.height]
                } action: { _, values in
                    offset = values[0]
                    maxOffset = max(0, values[1])
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(weekSpace)) } action: { viewport = $0 }
            }
        }
        .task {
            // After the first layout, or scrollTo has nothing to aim at.
            try? await Task.sleep(for: .milliseconds(80))
            scrollToStart(animated: false)
        }
        .onChange(of: dates) { scrollToStart(animated: true) }
        .task(id: drag.isDragging) { await autoScroll() }
    }

    /// Today: an hour before now; other days: the first block, else 07:00.
    private func scrollToStart(animated: Bool) {
        let first: Int
        if dates.contains(Day.string(from: .now)) {
            first = WeekFacts.nowMinute() / 60 - 1
        } else {
            first = dates.flatMap { store.blocks(on: $0) }.map { $0.startMinute / 60 }.min() ?? 7
        }
        let id = "hour-\(min(max(first, hours.lowerBound), hours.upperBound))"
        if animated {
            animate(Motion.snappy) { position.scrollTo(id: id, anchor: .top) }
        } else {
            position.scrollTo(id: id, anchor: .top)
        }
    }

    /// While something is dragged near the top or bottom edge, scroll that
    /// way — faster the closer it gets — and re-aim the drop preview.
    private func autoScroll() async {
        let edge: CGFloat = 60
        while !Task.isCancelled, drag.isDragging {
            let y = drag.location.y
            var step: CGFloat = 0
            if y < viewport.minY + edge {
                step = -min(max((viewport.minY + edge - y) / 4, 3), 22)
            } else if y > viewport.maxY - edge {
                step = min(max((y - (viewport.maxY - edge)) / 4, 3), 22)
            }
            if step != 0 {
                let next = min(max(offset + step, 0), maxOffset)
                if next != offset {
                    position.scrollTo(y: next)
                    drag.move(to: drag.location)
                }
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private var headers: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.axisWidth)
            ForEach(dates, id: \.self) { date in
                DayHeader(date: date)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: Self.headerHeight)
        .background(Palette.band)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    private func grid(hourHeight: CGFloat) -> some View {
        let height = CGFloat(hours.count) * hourHeight
        return HStack(alignment: .top, spacing: 0) {
            // Hour labels sit on their line; one real row per hour so
            // scrollTo("hour-N") finds it.
            VStack(spacing: 0) {
                ForEach(Array(hours), id: \.self) { hour in
                    Text(String(format: "%02d:00", hour))
                        .font(.geist(11.5))
                        .monospacedDigit()
                        .foregroundStyle(Palette.tertiary)
                        .offset(y: -7)
                        .frame(maxWidth: .infinity, minHeight: hourHeight, maxHeight: hourHeight, alignment: .topLeading)
                        .id("hour-\(hour)")
                }
            }
            .frame(width: Self.axisWidth - 8, height: height, alignment: .topLeading)
            .padding(.leading, 8)

            ZStack(alignment: .topLeading) {
                // Hour lines.
                ForEach(Array(hours), id: \.self) { hour in
                    Rectangle()
                        .fill(Palette.hairline.opacity(0.8))
                        .frame(height: 1)
                        .offset(y: CGFloat(hour - hours.lowerBound) * hourHeight)
                }
                HStack(spacing: 0) {
                    ForEach(dates, id: \.self) { date in
                        DayColumn(date: date, hours: hours, hourHeight: hourHeight)
                            .frame(maxWidth: .infinity)
                            .overlay(alignment: .leading) { Rectangle().fill(Palette.hairline).frame(width: 1) }
                    }
                }
            }
            .frame(height: height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(weekSpace)) } action: { frame in
                drag.geometry = WeekGridGeometry(frame: frame, dates: dates, startHour: hours.lowerBound,
                                                 endHour: hours.upperBound + 1, hourHeight: hourHeight)
            }
            .onChange(of: dates) {
                drag.geometry.dates = dates
            }
        }
    }
}

/// "Mo 23 · 2h 30m / 8h" and the load bar; today in ink.
struct DayHeader: View {
    let date: String

    @Environment(Workspace.self) private var workspace

    var body: some View {
        let store = workspace.week
        let isToday = date == Day.string(from: .now)
        let booked = store.bookedMinutes(on: date)
        let weekday = Calendar.current.component(.weekday, from: Day.date(from: date) ?? .now)
        let iso = (weekday + 5) % 7 + 1
        let capacity = store.capacity.workDays.contains(iso) ? store.capacity.minutesPerDay : 0

        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(WeekFacts.weekday(date)).font(.geist(13.5))
                Text(WeekFacts.dayNumber(date)).font(.geist(17, .semibold))
                Spacer(minLength: 4)
                Text(capacity > 0 ? "\(Format.duration(minutes: booked)) / \(Format.duration(minutes: capacity))" : Format.duration(minutes: booked))
                    .font(.geist(11.5, .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText(value: Double(booked)))
            }
            .foregroundStyle(isToday ? Palette.surface : Palette.ink)

            GeometryReader { geo in
                let share = capacity > 0 ? min(Double(booked) / Double(capacity), 1) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(isToday ? Palette.surface.opacity(0.18) : Palette.cardBorder)
                    Capsule()
                        .fill(booked > capacity && capacity > 0 ? Palette.overrun : Palette.lime)
                        .frame(width: geo.size.width * share)
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
        .background(isToday ? Palette.ink : .clear)
        .animation(Motion.respecting(Motion.snappy), value: booked)
    }
}

/// One day's blocks, laid out in lanes where they overlap.
struct DayColumn: View {
    let date: String
    let hours: ClosedRange<Int>
    let hourHeight: CGFloat

    @Environment(Workspace.self) private var workspace
    @Environment(WeekDrag.self) private var drag

    var body: some View {
        let blocks = workspace.week.blocks(on: date)
        let lanes = WeekLanes.place(blocks)
        let isToday = date == Day.string(from: .now)
        let geometry = WeekGridGeometry(startHour: hours.lowerBound, endHour: hours.upperBound + 1, hourHeight: hourHeight)

        GeometryReader { geo in
            let inner = geo.size.width - 8
            ZStack(alignment: .topLeading) {
                if isToday { Palette.band.opacity(0.35) }

                ForEach(blocks) { block in
                    let place = lanes[block.id] ?? .init(lane: 0, lanes: 1)
                    let laneWidth = inner / CGFloat(place.lanes)
                    let shown = drag.resizing?.id == block.id ? drag.resizing!.duration : block.durationMinutes
                    GridBlock(block: block, size: CGSize(width: laneWidth - 3, height: max(geometry.height(for: shown) - 3, 20)))
                        .offset(x: 4 + CGFloat(place.lane) * laneWidth, y: geometry.y(for: block.startMinute) + 1.5)
                        .zIndex(drag.payload?.blockID == block.id ? 0 : 1)
                }

                if let target = drag.target, target.date == date {
                    DropPreview(slot: target)
                        .frame(width: inner, height: max(geometry.height(for: target.duration), 20))
                        .offset(x: 4, y: geometry.y(for: target.start))
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }

                if isToday {
                    NowLine(geometry: geometry, width: geo.size.width)
                        .allowsHitTesting(false)
                }
            }
            .animation(Motion.respecting(Motion.snappy), value: drag.target)
            .animation(Motion.respecting(Motion.snappy), value: blocks)
        }
    }
}

/// Dashed outline with the time it would get.
struct DropPreview: View {
    let slot: WeekSlot

    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Palette.lime.opacity(0.22))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.limeDeep, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .overlay(alignment: .topLeading) {
                Text(WeekFacts.timeRange(slot.start, slot.end))
                    .font(.geist(11.5, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.limeInk)
                    .padding(6)
            }
    }
}

/// The red line and dot at the current minute.
struct NowLine: View {
    let geometry: WeekGridGeometry
    let width: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            let minute = WeekFacts.nowMinute(context.date)
            if minute >= geometry.startHour * 60, minute <= geometry.endHour * 60 {
                ZStack(alignment: .leading) {
                    Rectangle().fill(Palette.danger).frame(height: 1.5)
                    Circle().fill(Palette.danger).frame(width: 9, height: 9).offset(x: -4.5)
                }
                .frame(width: width)
                .offset(y: geometry.y(for: minute) - 0.75)
            }
        }
    }
}

// MARK: - A block on the grid

struct GridBlock: View {
    let block: API.ScheduleBlock
    let size: CGSize

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(WeekDrag.self) private var drag
    @State private var frame: CGRect = .zero
    @State private var menu = false
    @State private var lifted = false

    private var store: WeekStore { workspace.week }
    private var isPending: Bool { store.isPending(block.id) }

    var body: some View {
        let shown = drag.resizing?.id == block.id ? drag.resizing!.duration : block.durationMinutes
        WeekBlockCard(block: block, duration: shown)
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .bottom) {
                if !isPending, size.height >= 34 { resizeGrip }
            }
            .opacity(drag.payload?.blockID == block.id ? 0.3 : isPending ? 0.6 : 1)
            .scaleEffect(lifted ? 1.03 : 1)
            .shadow(color: .black.opacity(lifted ? 0.12 : 0), radius: 10, y: 4)
            .animation(Motion.snappy, value: lifted)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(weekSpace)) } action: { frame = $0 }
            .contentShape(.rect(cornerRadius: 10))
            .onTapGesture(perform: open)
            .gesture(moveGesture, including: isPending ? .subviews : .all)
            .sensoryFeedback(.impact(weight: .medium), trigger: lifted) { _, up in up }
            .popup(isPresented: $menu, width: 250) { actions }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Lange drücken zum Verschieben")
    }

    private var moveGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(weekSpace)))
            .onChanged { value in
                guard case .second(true, let moving) = value else { return }
                lifted = true
                guard let moving else { return }
                if drag.payload == nil {
                    drag.begin(.block(block), finger: moving.startLocation, cardFrame: frame)
                }
                drag.move(to: moving.location)
            }
            .onEnded { value in
                lifted = false
                guard case .second(true, let moving) = value else { return }
                let moved = moving.map { hypot($0.translation.width, $0.translation.height) > 8 } ?? false
                let result = drag.finish()
                guard moved else {
                    menu = true
                    return
                }
                guard let slot = result?.1, slot.date != block.date || slot.start != block.startMinute else { return }
                save(ScheduleBlockPatch(date: slot.date, startMinute: slot.start))
            }
    }

    private var resizeGrip: some View {
        // Sits on the bottom edge (half the touch area hangs below the
        // card) so it never covers the last line of text.
        Capsule()
            .fill(Palette.tertiary.opacity(0.7))
            .frame(width: 22, height: 3)
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, minHeight: 16, alignment: .bottom)
            .contentShape(.rect)
            .offset(y: 4)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(weekSpace))
                    .onChanged { value in
                        let delta = Int((Double(value.translation.height / drag.geometry.hourHeight) * 60 / 15).rounded()) * 15
                        let limit = drag.geometry.endHour * 60 - block.startMinute
                        let next = min(max(block.durationMinutes + delta, 15), max(limit, 15))
                        if drag.resizing?.duration != next { drag.resizing = (block.id, next) }
                    }
                    .onEnded { _ in
                        let next = drag.resizing?.duration
                        drag.resizing = nil
                        if let next, next != block.durationMinutes { save(ScheduleBlockPatch(durationMinutes: next)) }
                    }
            )
            .sensoryFeedback(.selection, trigger: drag.resizing?.duration)
            .accessibilityLabel("Länge ändern")
    }

    @ViewBuilder
    private var actions: some View {
        VStack(alignment: .leading, spacing: 2) {
            PopupHeader(title: WeekFacts.timeRange(block.startMinute, block.endMinute))
            if block.kind == .task, let taskID = block.taskId {
                PopupRow(title: "Aufgabe öffnen") {
                    Image(systemName: "arrow.up.right.square").frame(width: 18)
                } action: {
                    menu = false
                    open()
                }
                if !block.isFinished {
                    PopupRow(title: "Abschließen…") {
                        Image(systemName: "checkmark.circle").frame(width: 18)
                    } action: {
                        menu = false
                        animate(Motion.panel) { shell.finishBlock = FinishBlockRequest(blockID: block.id) }
                    }
                    let running = workspace.timer.isRunning(taskID)
                    PopupRow(title: running ? "Timer stoppen" : "Timer starten") {
                        Image(systemName: running ? "pause.fill" : "play.fill").frame(width: 18)
                    } action: {
                        menu = false
                        TimerActions.toggle(taskID, workspace: workspace, overlays: overlays)
                    }
                }
            } else {
                PopupRow(title: "Bearbeiten") {
                    Image(systemName: "pencil").frame(width: 18)
                } action: {
                    menu = false
                    open()
                }
            }
            if block.durationMinutes >= 30, !block.isFinished {
                PopupRow(title: "Teilen") {
                    Image(systemName: "square.split.1x2").frame(width: 18)
                } action: {
                    menu = false
                    split()
                }
            }
            PopupRow(title: block.kind == .task ? "Aus dem Plan nehmen" : "Löschen", tone: Palette.danger) {
                Image(systemName: block.kind == .task ? "calendar.badge.minus" : "trash")
                    .foregroundStyle(Palette.danger).frame(width: 18)
            } action: {
                menu = false
                remove()
            }
        }
        .padding(6)
    }

    // MARK: - Actions

    private func open() {
        if let taskID = block.taskId {
            animate(Motion.panel) { shell.selectedTaskID = shell.selectedTaskID == taskID ? nil : taskID }
        } else {
            animate(Motion.panel) { shell.blockEditor = BlockEditorRequest(block: block) }
        }
    }

    private func save(_ patch: ScheduleBlockPatch) {
        Task {
            do { try await store.update(block.id, patch) }
            catch { overlays.error(error) }
        }
    }

    /// In half, on the 15-minute grid.
    private func split() {
        let half = Int((Double(block.durationMinutes) / 2 / 15).rounded()) * 15
        Task {
            do { try await store.split(block.id, at: block.startMinute + max(half, 15)) }
            catch { overlays.error(error) }
        }
    }

    private func remove() {
        Task {
            do {
                try await store.delete(block.id)
                overlays.toast(block.kind == .task ? "Aus dem Plan genommen" : "Block gelöscht", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}
