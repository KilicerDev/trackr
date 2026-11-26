//
//  The running stopwatch on a task. The server only knows time-log entries
//  (minutes on a day), so the running timer lives on this device: started
//  at, which task. Stopping it logs the elapsed minutes as one entry.
//  One timer per workspace; starting another task stops (and logs) the
//  current one. Survives relaunches (UserDefaults, per server).
//

import Foundation
import Observation

@Observable @MainActor
public final class TaskTimer {
    public struct Running: Codable, Equatable, Sendable {
        public let taskID: String
        public let startedAt: Date
    }

    public private(set) var running: Running? {
        didSet { persist() }
    }

    /// Shorter runs are dropped instead of logging a minute nobody worked.
    public static let minimumSeconds: TimeInterval = 30

    private let tasks: TaskStore
    private let storageKey: String

    init(host: URL, tasks: TaskStore) {
        self.tasks = tasks
        storageKey = "timer.running.\(host.absoluteString)"
        if let data = UserDefaults.standard.data(forKey: storageKey) {
            running = try? JSONDecoder().decode(Running.self, from: data)
        }
    }

    public func isRunning(_ taskID: String) -> Bool { running?.taskID == taskID }

    /// Seconds on the running timer of `taskID`, 0 when it isn't running.
    public func elapsed(for taskID: String, now: Date = .now) -> TimeInterval {
        guard let running, running.taskID == taskID else { return 0 }
        return max(0, now.timeIntervalSince(running.startedAt))
    }

    /// Starts timing `taskID`; a timer on another task is stopped and logged first.
    public func start(_ taskID: String) async throws {
        if let running, running.taskID != taskID { try await stop() }
        guard running == nil else { return }
        running = Running(taskID: taskID, startedAt: .now)
    }

    /// Stops the timer and logs its minutes (on the day it was started).
    /// Returns the logged minutes; 0 when the run was too short to log.
    @discardableResult
    public func stop() async throws -> Int {
        guard let current = running else { return 0 }
        running = nil
        let seconds = Date.now.timeIntervalSince(current.startedAt)
        guard seconds >= Self.minimumSeconds else { return 0 }
        let minutes = max(1, Int((seconds / 60).rounded()))
        do {
            try await tasks.logTime(on: current.taskID, minutes: minutes, day: Day.string(from: current.startedAt))
        } catch {
            running = current // keep timing; the user can try again
            throw error
        }
        return minutes
    }

    /// Start ↔ stop.
    public func toggle(_ taskID: String) async throws {
        if isRunning(taskID) { try await stop() } else { try await start(taskID) }
    }

    private func persist() {
        if let running, let data = try? JSONEncoder().encode(running) {
            UserDefaults.standard.set(data, forKey: storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }
}
