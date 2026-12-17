import Dripper
import Observation
import Testing

@MainActor @Observable
private final class CounterModel {
    var count = 0

    static func reduce(_ state: CounterModel, _ amount: Int) -> Effect<Int> {
        if amount == 0 { return .refresh(id: "counter") { 3 } catch: { _ in -1 } }
        state.count += amount
        return .none
    }
}

@MainActor
struct MainActorTests {
    @Test func effectReturnsFromWorkerThroughAction() async {
        actor Worker {
            func load() -> Int { 42 }
        }
        let worker = Worker()
        let station = TestStation(initialState: CounterModel()) {
            Drip<CounterModel, Int> { state, action in
                MainActor.assertIsolated()
                if action == 0 {
                    return .run { pour in pour(await worker.load()) }
                }
                state.count = action
                return .none
            }
        }
        await station.pour(0)
        #expect(station.state.count == 42)
    }

    @Test func explicitKeyPathAndReducerShareState() {
        let station = Station(initialState: CounterModel()) {
            Drip<CounterModel, Int>(dependencies: 2) { model, action, scale in
                model.count += action * scale
                return .none
            }
        }
        station.state[dynamicMember: \CounterModel.count] = 3
        station.pour(4)
        #expect(station.count == 11)
    }

    @Test func stationWritesSynchronously() {
        let model = CounterModel()
        let station = Station(initialState: model, reduce: CounterModel.reduce)
        station.pour(2)
        #expect(model.count == 2)
        #expect(station.count == 2)
    }

    @Test func readingThroughStationTracksObservation() async {
        let station = Station(initialState: CounterModel(), reduce: CounterModel.reduce)
        let changes = AsyncStream<Void>.makeStream()
        let initial = withObservationTracking { station.count } onChange: {
            changes.continuation.yield()
        }
        #expect(initial == 0)
        station.pour(1)
        changes.continuation.finish()
        var count = 0
        for await _ in changes.stream { count += 1 }
        #expect(count == 1)
    }

    @Test func testStationRunsTheSameReducer() async {
        let station = TestStation(initialState: CounterModel(), reduce: CounterModel.reduce)
        await station.pour(0)
        #expect(station.state.count == 3)
    }
}
