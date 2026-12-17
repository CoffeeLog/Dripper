import Observation
import Testing
import os

@testable import Dripper

private struct Counter: Dripper {
    @Observable
    final class State: Sendable {
        private let value = OSAllocatedUnfairLock(initialState: 0)

        var count: Int {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    enum Action: Sendable {
        case add(Int)
        case load
    }

    let didAdd: @Sendable (Int) -> Void

    var body: some Dripper<State, Action> {
        Drip { state, action in
            switch action {
            case .add(let amount):
                state.count += amount
                didAdd(state.count)
                return .none
            case .load:
                return .run { pour in pour(.add(42)) }
            }
        }
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DripperTests {
    @Test func concurrentActionsAccumulateExactly() async {
        let storage = StateStorage(initialState: Counter.State(), dripper: Counter { _ in })
        await withTaskGroup(of: Void.self) { group in
            for amount in 1...100 {
                group.addTask { await storage.pour(.add(amount)) }
            }
        }
        #expect(storage.count == 5050)
    }

    @Test func stationProcessesEffectAction() async {
        let (updates, continuation) = AsyncStream<Int>.makeStream()
        let station = Station(initialState: Counter.State()) {
            Counter { continuation.yield($0) }
        }

        station.pour(.load)
        var iterator = updates.makeAsyncIterator()
        let updated = await iterator.next()
        #expect(updated == 42)
        #expect(station.count == 42)
    }

    @Test func directBindingWritesImmediatelyAndActionBindingReduces() async {
        let (updates, continuation) = AsyncStream<Int>.makeStream()
        let station = Station(initialState: Counter.State()) {
            Counter { continuation.yield($0) }
        }

        let direct = station.bind(\.count)
        direct.wrappedValue = 3
        #expect(station.count == 3)

        let routed = station.bind(\.count, pour: { .add($0) })
        #expect(routed.wrappedValue == 3)
        routed.wrappedValue = 4
        #expect(station.count == 7)
        var iterator = updates.makeAsyncIterator()
        let updated = await iterator.next()
        #expect(updated == 7)
        #expect(direct.wrappedValue == 7)
    }
}
