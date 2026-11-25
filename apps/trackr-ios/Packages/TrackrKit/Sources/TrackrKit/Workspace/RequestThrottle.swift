//
//  Keeping the server load down: stores don't refetch what they fetched a
//  moment ago, and never run the same list request twice at once.
//

import Foundation

/// When each item was fetched, so a detail reopened within `maxAge` (or a
/// view rebuilding on rotation) is served from memory.
struct FetchTimes {
    let maxAge: TimeInterval
    private var times: [String: Date] = [:]

    init(maxAge: TimeInterval) {
        self.maxAge = maxAge
    }

    func isFresh(_ key: String, now: Date = .now) -> Bool {
        guard let time = times[key] else { return false }
        return now.timeIntervalSince(time) < maxAge
    }

    mutating func mark(_ key: String, now: Date = .now) { times[key] = now }
    mutating func reset() { times = [:] }
}

/// Runs one request at a time: a call while one is in flight waits for it
/// instead of sending another.
@MainActor
final class SingleFlight {
    private var running: Task<Void, Never>?

    func run(_ work: @escaping @MainActor () async -> Void) async {
        if let running {
            await running.value
            return
        }
        let task = Task { await work() }
        running = task
        await task.value
        running = nil
    }
}
