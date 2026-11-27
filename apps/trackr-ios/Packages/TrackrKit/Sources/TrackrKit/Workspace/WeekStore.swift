//
//  The caller's week grid: schedule blocks for one week at a time. Same
//  rules as the other stores — one load at a time, failures keep the last
//  good data, edits are optimistic and roll back if the server refuses.
//  The tasks the blocks point at go into TaskStore, so the grid, the board
//  and the panel all read the same copy.
//

import Foundation
import Observation

@Observable @MainActor
public final class WeekStore {
    /// Monday of the shown week, "yyyy-MM-dd".
    public private(set) var start: String
    /// Monday … Sunday.
    public private(set) var dates: [String]
    public private(set) var blocks: [API.ScheduleBlock] = []
    public private(set) var capacity = API.WeekPlan.Capacity(minutesPerDay: 480, workDays: [1, 2, 3, 4, 5])
    public private(set) var state: LoadState = .idle

    private let client: APIClient
    private let tasks: TaskStore
    @ObservationIgnored private let flight = SingleFlight()

    init(client: APIClient, tasks: TaskStore) {
        self.client = client
        self.tasks = tasks
        let week = Self.week(containing: .now)
        start = week.first ?? Day.string(from: .now)
        dates = week
    }

    // MARK: - Reading

    public func blocks(on date: String) -> [API.ScheduleBlock] {
        blocks.filter { $0.date == date }.sorted { $0.startMinute < $1.startMinute }
    }

    /// Booked time on a day: tasks and meetings (breaks and focus don't
    /// count against capacity).
    public func bookedMinutes(on date: String) -> Int {
        blocks(on: date).filter { $0.kind == .task || $0.kind == .event }.reduce(0) { $0 + $1.durationMinutes }
    }

    public var bookedMinutes: Int { dates.reduce(0) { $0 + bookedMinutes(on: $1) } }

    /// Capacity of the shown week (work days only).
    public var capacityMinutes: Int {
        dates.enumerated().reduce(0) { sum, item in
            sum + (capacity.workDays.contains(item.offset + 1) ? capacity.minutesPerDay : 0)
        }
    }

    public func scheduledMinutes(forTask id: String) -> Int {
        blocks.filter { $0.taskId == id }.reduce(0) { $0 + $1.durationMinutes }
    }

    /// Created here but not saved yet — can't be moved until it has an id.
    public func isPending(_ id: String) -> Bool { id.hasPrefix("local-") }

    /// Has an open (not finished) block this week.
    public func isScheduled(_ taskID: String) -> Bool {
        blocks.contains { $0.taskId == taskID && !$0.isFinished }
    }

    // MARK: - Loading

    /// The week containing `day` (default: the shown one).
    public func load(containing day: String? = nil) async {
        let target = day ?? start
        if let day, let week = Day.date(from: day).map({ Self.week(containing: $0) }) {
            // Show the new dates right away; blocks follow.
            if week.first != start {
                start = week.first ?? start
                dates = week
                blocks = []
            }
        }
        await flight.run { [self] in
            let previous = state
            state = .loading
            do {
                let plan = try await client.week(containing: target)
                guard plan.start == start else { return } // user moved on meanwhile
                dates = plan.dates
                blocks = plan.blocks
                capacity = plan.capacity
                tasks.absorb(plan.tasks)
                state = .loaded
            } catch where error.isCancellation {
                state = previous
            } catch APIError.server(status: 404, _) {
                // An older server without /api/v1/week.
                state = .failed(Self.serverTooOld)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    public static let serverTooOld = "Dieser Server kann die Wochenplanung noch nicht – er braucht ein Update."

    // MARK: - Edits

    /// Adds a block; it shows at once and gets its server id when saved.
    @discardableResult
    public func create(_ new: NewScheduleBlock) async throws -> API.ScheduleBlock {
        let draft = API.ScheduleBlock(
            id: "local-\(UUID().uuidString)", kind: new.kind, taskId: new.taskId, title: new.title,
            location: new.location, date: new.date, startMinute: new.startMinute, durationMinutes: new.durationMinutes
        )
        blocks.append(draft)
        do {
            let saved = try await client.createBlock(new)
            if let index = blocks.firstIndex(where: { $0.id == draft.id }) { blocks[index] = saved }
            if let taskId = new.taskId, tasks.task(id: taskId) == nil { try? await tasks.refreshDetail(id: taskId) }
            return saved
        } catch {
            blocks.removeAll { $0.id == draft.id }
            throw error
        }
    }

    /// Move and/or resize.
    public func update(_ id: String, _ patch: ScheduleBlockPatch) async throws {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
        let previous = blocks[index]
        var next = previous
        if let date = patch.date { next.date = date }
        if let start = patch.startMinute { next.startMinute = start }
        if let duration = patch.durationMinutes { next.durationMinutes = duration }
        if let title = patch.title { next.title = title }
        if let location = patch.location { next.location = location }
        blocks[index] = next
        do {
            let saved = try await client.updateBlock(id: id, patch)
            if let index = blocks.firstIndex(where: { $0.id == id }) { blocks[index] = saved }
        } catch {
            if let index = blocks.firstIndex(where: { $0.id == id }) { blocks[index] = previous }
            throw error
        }
    }

    public func delete(_ id: String) async throws {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
        let removed = blocks.remove(at: index)
        do {
            try await client.deleteBlock(id: id)
        } catch {
            blocks.append(removed)
            throw error
        }
    }

    /// "Abschließen": logs `minutes` on the block's task, marks the block
    /// finished and handles the rest (see FinishRest). The task is refetched
    /// (logged time, status); `done` also drops its blocks after today here.
    public func finish(_ id: String, minutes: Int, rest: FinishRest, restMinutes: Int? = nil) async throws {
        guard let block = blocks.first(where: { $0.id == id }), let taskID = block.taskId else { return }
        let result = try await client.finishBlock(id: id, minutes: minutes, rest: rest, restMinutes: restMinutes)
        if let index = blocks.firstIndex(where: { $0.id == id }) { blocks[index] = result.block }
        if let created = result.created, dates.contains(created.date) { blocks.append(created) }
        if rest == .done {
            let today = Day.string(from: .now)
            blocks.removeAll { $0.taskId == taskID && $0.date > today && !$0.isFinished }
        }
        try? await tasks.refreshDetail(id: taskID)
    }

    /// Cuts a block in two at `minute` (absolute minute of the day, inside
    /// the block): the first part keeps the id, the rest becomes a new block.
    public func split(_ id: String, at minute: Int) async throws {
        guard let block = blocks.first(where: { $0.id == id }),
              minute > block.startMinute, minute < block.endMinute else { return }
        let first = minute - block.startMinute
        let rest = block.endMinute - minute
        try await update(id, ScheduleBlockPatch(durationMinutes: first))
        do {
            try await create(NewScheduleBlock(
                kind: block.kind, taskId: block.taskId, title: block.title, location: block.location,
                date: block.date, startMinute: minute, durationMinutes: rest
            ))
        } catch {
            try? await update(id, ScheduleBlockPatch(durationMinutes: block.durationMinutes))
            throw error
        }
    }

    // MARK: - Helpers

    /// Monday … Sunday of the week containing `date` ("yyyy-MM-dd").
    nonisolated static func week(containing date: Date, calendar: Calendar = .current) -> [String] {
        var calendar = calendar
        calendar.firstWeekday = 2
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day) // 1 = Sunday
        let offset = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -offset, to: day) ?? day
        return (0 ..< 7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }.map { Day.string(from: $0) }
    }
}
