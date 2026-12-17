import Dripper
import Observation
import Testing
import os

private struct Recorder: Dripper {
    @Observable
    final class State: Sendable {
        let events = OSAllocatedUnfairLock(initialState: [Int]())
        var values: [Int] { events.withLock { $0 } }
    }

    var body: some Dripper<State, Int> {
        Drip { state, action in
            state.events.withLock { $0.append(action) }
            switch action {
            case 0:
                return .run { pour in
                    pour(1)
                    await Task.yield()
                    pour(2)
                }
            case 1:
                return .run { $0(3) }
            default:
                return .none
            }
        }
    }
}

@MainActor
struct TestStationTests {
    @Test func drainsFiniteEffectsBeforeCheckingState() async {
        let station = TestStation(initialState: Recorder.State()) { Recorder() }
        var checks = 0
        await station.pour(0) { state in
            checks += 1
            #expect(state.values == [0, 1, 2, 3])
        }
        #expect(checks == 1)
        await station.pour(4)
        #expect(station.state.values == [0, 1, 2, 3, 4])
    }

    @Test func propagatesAssertionErrors() async {
        enum Failure: Error { case expected }
        let station = TestStation(initialState: Recorder.State(), dripper: Recorder())
        do {
            try await station.pour(2) { _ in throw Failure.expected }
            Issue.record("Assertion error was swallowed")
        } catch {
            #expect(error is Failure)
        }
        #expect(station.state.values == [2])
    }
}
