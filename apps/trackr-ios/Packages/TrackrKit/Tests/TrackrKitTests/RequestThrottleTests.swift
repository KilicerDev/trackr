import Foundation
import Testing
@testable import TrackrKit

@MainActor
private final class Counter { var runs = 0 }

@MainActor
struct RequestThrottleTests {
    @Test func concurrentCallsShareOneRun() async {
        let flight = SingleFlight()
        let counter = Counter()
        let first = Task {
            await flight.run {
                counter.runs += 1
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        await Task.yield()
        let second = Task { await flight.run { counter.runs += 1 } }
        await first.value
        await second.value
        #expect(counter.runs == 1)
        // Once finished, the next call runs again.
        await flight.run { counter.runs += 1 }
        #expect(counter.runs == 2)
    }

    @Test func detailsStayFreshForMaxAge() {
        var times = FetchTimes(maxAge: 60)
        let start = Date(timeIntervalSince1970: 1_000)
        #expect(!times.isFresh("t1", now: start))
        times.mark("t1", now: start)
        #expect(times.isFresh("t1", now: start.addingTimeInterval(59)))
        #expect(!times.isFresh("t1", now: start.addingTimeInterval(61)))
        times.reset()
        #expect(!times.isFresh("t1", now: start))
    }
}
