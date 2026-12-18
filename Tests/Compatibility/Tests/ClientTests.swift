import Dripper
import LegacyClient
import SwiftUI
import Testing

#if !swift(>=6)
#error("These tests must compile in Swift 6 language mode.")
#endif

@MainActor
@Test func bindingRoutesShareTheSameModel() {
    let station = makeStation()
    let storage: StateStorage<Counter, Int> = station.state
    let direct: Binding<Int> = station.bind(\.count)
    let routed: Binding<Int> = station.bind(\.count, pour: { $0 })
    direct.wrappedValue = 3
    routed.wrappedValue = 2
    #expect(station.observableState().count == 5)
    #expect(storage.count == 5)
    #expect(station.count == 5)
    #expect(station.state === storage)
}

@MainActor
@Test func stepThroughAControlledResponse() async throws {
    enum Action: Equatable { case load, loaded(Int), failed }
    let request = TestRequest<Int>()
    let station = TestStation<Counter, Action>(initialState: Counter()) { state, action in
        switch action {
        case .load:
            return .refresh(id: "count") {
                try await .loaded(request.fetch())
            } catch: { _ in .failed }
        case let .loaded(value):
            state.count = value
        case .failed:
            Issue.record("Unexpected load failure")
        }
        return .none
    }
    try station.send(.load)
    try await request.waitUntilStarted(timeout: .seconds(5))
    request.finish(.success(7))
    try await station.receive(.loaded(7)) { state in
        #expect(state.count == 7)
    }
    try await station.finish()
}

@MainActor
@Test func swiftFiveCallerRegistersBeforeReturning() async throws {
    let refresh = RefreshTask()
    let counter = Counter()
    let first = try #require(startIncrement(refresh, counter: counter))
    #expect(refresh.isRunning)
    #expect(startIncrement(refresh, counter: counter) == nil)
    await first.value
    #expect(counter.count == 1)
    #expect(!refresh.isRunning)
}
