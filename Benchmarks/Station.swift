import Dripper
import Foundation
import Observation

@MainActor @Observable private final class Counter { var count = 0 }

@main struct Benchmark {
    @MainActor static func main() {
        for round in 0...7 {
            let n = 10_000
            var stations = [Station<Counter, Int>]()
            stations.reserveCapacity(n)
            var before = malloc_statistics_t(), after = malloc_statistics_t()
            malloc_zone_statistics(nil, &before)
            let start = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
            for _ in 0..<n {
                stations.append(Station(initialState: Counter()) { model, value in
                    model.count += value
                    return .none
                })
            }
            let created = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
            malloc_zone_statistics(nil, &after)
            let station = stations[0]
            let iterations = n * 10
            let ready = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
            for _ in 0..<iterations { station.pour(1) }
            let sent = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
            var sum = 0
            for _ in 0..<iterations { sum += station.observableState().count }
            let read = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
            precondition(sum == iterations * iterations)
            // Also measure the cost for clients that need the public actor.
            var materialized = malloc_statistics_t()
            for item in stations { _ = item.state }
            malloc_zone_statistics(nil, &materialized)
            if round > 0 {
                print([Double(created - start) / Double(n),
                       Double(sent - ready) / Double(iterations), Double(read - sent) / Double(iterations),
                       (Double(after.blocks_in_use) - Double(before.blocks_in_use)) / Double(n),
                       (Double(after.size_in_use) - Double(before.size_in_use)) / Double(n),
                       (Double(materialized.size_in_use) - Double(before.size_in_use)) / Double(n)])
            }
            withExtendedLifetime(stations) {}
        }
    }
}
