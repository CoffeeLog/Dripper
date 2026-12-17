import Observation
import Testing

@testable import Dripper

private struct Counter: Dripper {
    @MainActor @Observable
    final class State {
        var count = 0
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
    @Test func directObservationTracksTheSameModelAsBindings() async {
        let model = Counter.State()
        let station = Station<Counter.State, Int>(initialState: model) { state, amount in
            state.count += amount
            return .none
        }
        #expect(station.observableState() === model)
        let changes = AsyncStream<Void>.makeStream()
        let initial = withObservationTracking { station.observableState().count } onChange: {
            changes.continuation.yield()
        }
        station.pour(3)
        changes.continuation.finish()
        var count = 0
        for await _ in changes.stream { count += 1 }
        #expect(initial == 0)
        #expect(count == 1)
        #expect(station.bind(\.count).wrappedValue == 3)
        station.bind(\.count).wrappedValue = 7
        #expect(model.count == 7)
    }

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
