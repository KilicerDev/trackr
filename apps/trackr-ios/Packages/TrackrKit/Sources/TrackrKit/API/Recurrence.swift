import Foundation

// MARK: - Shapes

extension API {
    /// When a series makes its next task (web: $lib/recurrence).
    public struct RecurrenceRule: Codable, Sendable, Hashable {
        public enum Freq: String, Codable, Sendable, CaseIterable {
            case daily, weekly, monthly, yearly
        }

        public var freq: Freq
        /// Every n days/weeks/months/years (1 …).
        public var interval: Int
        /// Weekly: ISO weekdays, 1 = Monday … 7 = Sunday.
        public var weekdays: [Int]?
        /// Monthly: day of month 1–31 (short months use their last day).
        public var monthDay: Int?

        public init(freq: Freq, interval: Int = 1, weekdays: [Int]? = nil, monthDay: Int? = nil) {
            self.freq = freq
            self.interval = interval
            self.weekdays = weekdays
            self.monthDay = monthDay
        }

        /// The server's upper bound for `interval` per frequency.
        public static func maxInterval(_ freq: Freq) -> Int {
            switch freq {
            case .daily: 365
            case .weekly: 52
            case .monthly: 24
            case .yearly: 10
            }
        }
    }

    public struct RecurrenceSchedule: Codable, Sendable, Hashable {
        public var rule: RecurrenceRule
        /// "HH:MM", local to `timezone`.
        public var time: String
        /// IANA zone, e.g. "Europe/Berlin".
        public var timezone: String
        /// "yyyy-MM-dd": first day it may fire, and the interval's anchor.
        public var startsOn: String
        /// "yyyy-MM-dd", inclusive; nil = forever.
        public var endsOn: String?

        public init(rule: RecurrenceRule, time: String, timezone: String, startsOn: String, endsOn: String?) {
            self.rule = rule
            self.time = time
            self.timezone = timezone
            self.startsOn = startsOn
            self.endsOn = endsOn
        }

        // `endsOn` goes out as an explicit null ("forever").
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(rule, forKey: .rule)
            try c.encode(time, forKey: .time)
            try c.encode(timezone, forKey: .timezone)
            try c.encode(startsOn, forKey: .startsOn)
            try c.encode(endsOn, forKey: .endsOn)
        }
    }

    /// A task's repeat series.
    public struct RecurrenceSeries: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let schedule: RecurrenceSchedule
        /// New copies are due this many days after they're made; nil = no due date.
        public let dueOffsetDays: Int?
        /// ISO instant of the next copy; nil once the series has ended.
        public let nextRunAt: String?
        public let lastRunAt: String?
        public let paused: Bool
        /// Set when the server paused it: owner_missing, no_permission, project_archived.
        public let pausedReason: String?
        public let templateTitle: String
    }

    struct RecurrenceEnvelope: Codable, Sendable { let series: RecurrenceSeries? }
}

// MARK: - Endpoints

extension APIClient {
    /// nil when the task doesn't repeat.
    public func taskRecurrence(id: String) async throws -> API.RecurrenceSeries? {
        let envelope: API.RecurrenceEnvelope = try await get("/api/v1/tasks/\(id)/recurrence")
        return envelope.series
    }

    /// Sets up the series (the task's fields become its template) or edits it.
    public func setTaskRecurrence(
        id: String, schedule: API.RecurrenceSchedule, dueOffsetDays: Int?, refreshTemplate: Bool = false
    ) async throws -> API.RecurrenceSeries? {
        struct Body: Encodable {
            let schedule: API.RecurrenceSchedule
            let dueOffsetDays: Int?
            let refreshTemplate: Bool

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(schedule, forKey: .schedule)
                try c.encode(dueOffsetDays, forKey: .dueOffsetDays) // null = no due date
                try c.encode(refreshTemplate, forKey: .refreshTemplate)
            }

            enum CodingKeys: String, CodingKey { case schedule, dueOffsetDays, refreshTemplate }
        }
        let envelope: API.RecurrenceEnvelope = try await put(
            "/api/v1/tasks/\(id)/recurrence",
            body: Body(schedule: schedule, dueOffsetDays: dueOffsetDays, refreshTemplate: refreshTemplate)
        )
        return envelope.series
    }

    public func setTaskRecurrencePaused(id: String, _ paused: Bool) async throws -> API.RecurrenceSeries? {
        struct Body: Encodable { let paused: Bool }
        let envelope: API.RecurrenceEnvelope = try await patch("/api/v1/tasks/\(id)/recurrence", body: Body(paused: paused))
        return envelope.series
    }

    /// Stops repeating; tasks already made stay.
    public func stopTaskRecurrence(id: String) async throws {
        let _: API.RecurrenceEnvelope = try await delete("/api/v1/tasks/\(id)/recurrence")
    }
}
