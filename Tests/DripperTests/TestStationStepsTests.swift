import Dripper
import Observation
import Testing

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TestStationStepsTests {
    @MainActor @Observable final class Model {
        var loading = false
        var values: [Int] = []
    }
    enum Action: Equatable { case start, cancel, value(Int), burst, reload }

    private func make(_ request: TestRequest<Int>) -> TestStation<Model, Action> {
        TestStation(initialState: Model()) { state, action in
            switch action {
            case .start, .reload:
                state.loading = true
                return .refresh(id: "load", policy: .ignoreIfRunning) {
                    .value(try await request.fetch())
                } catch: { _ in .value(-1) }
            case .cancel:
                state.loading = false
                return .cancel(id: "load")
            case .value(let value):
                state.loading = false
                state.values.append(value)
            case .burst:
                return .run { pour in
                    pour(.value(1))
                    pour(.value(2))
                }
            }
            return .none
        }
    }

    @Test func intermediateStateAndDuplicateSuppression() async throws {
        let request = TestRequest<Int>()
        let station = make(request)
        try station.send(.start) { #expect($0.loading) }
        try station.send(.start)
        try await request.waitUntilStarted(timeout: .seconds(5))
        request.finish(.success(42))
        try await station.receive(.value(42)) {
            #expect(!$0.loading)
            #expect($0.values == [42])
        }
        try await station.finish()
    }

    @Test func consumptionIsExplicitAndOrdered() async throws {
        let station = make(TestRequest())
        try station.send(.burst)
        let expected = String(reflecting: Action.value(2))
        let actual = String(reflecting: Action.value(1))
        await #expect(throws: TestStationError.unexpectedAction("Expected \(expected), received \(actual)")) {
            try await station.receive(.value(2))
        }
        #expect(station.state.values.isEmpty)
        try await station.receive(.value(1))
        await #expect(throws: TestStationError.self) { try await station.finish() }
        try await station.receive(matching: { $0 == .value(2) })
        try await station.finish()
        #expect(station.state.values == [1, 2])
        await #expect(throws: TestStationError.missingAction) { try await station.receive(.start) }
    }

    @Test func cancellingReceiveLeavesTheRefreshAvailable() async throws {
        let request = TestRequest<Int>()
        let station = make(request)
        try station.send(.start)
        try await request.waitUntilStarted(timeout: .seconds(5))
        let waiter = Task { try await station.receive(.value(7)) }
        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }

        request.finish(.success(7))
        try await station.receive(.value(7))
        try await station.finish()
        #expect(!request.wasCancelled)
        #expect(station.state.values == [7])
    }

    @Test func runPreservesExplicitCancellationHandling() async throws {
        let station = TestStation<Model, Action>(initialState: Model()) { state, action in
            if case .value(let value) = action {
                state.values.append(value)
                return .none
            }
            return .run { _ in throw CancellationError() } catch: { error, pour in
                if error is CancellationError { pour(.value(1)) }
            }
        }
        try station.send(.start)
        try await station.receive(.value(1))
        try await station.finish()
        #expect(station.state.values == [1])
    }

    @Test func cancellationStillRequiresCompletion() async throws {
        let request = TestRequest<Int>()
        let station = make(request)
        try station.send(.start)
        try await request.waitUntilStarted(timeout: .seconds(5))
        try station.send(.cancel)
        await #expect(throws: TestStationError.unfinishedEffects(1)) {
            try await station.finish(timeout: .milliseconds(10))
        }
        request.finish(.success(1))
        try await station.finish()
        #expect(request.wasCancelled)
        #expect(station.state.values.isEmpty)
    }

    @Test func replacementDropsLateSuccessAndMapsFailure() async throws {
        struct Offline: Error {}
        let first = TestRequest<Int>()
        let second = TestRequest<Int>()
        let station = TestStation<Model, Action>(initialState: Model()) { state, action in
            if case .value(let value) = action {
                state.values.append(value)
                return .none
            }
            let request = action == .start ? first : second
            return .refresh(id: "load") {
                .value(try await request.fetch())
            } catch: { _ in .value(-1) }
        }
        try station.send(.start)
        try await first.waitUntilStarted(timeout: .seconds(5))
        try station.send(.reload)
        try await second.waitUntilStarted(timeout: .seconds(5))
        first.finish(.success(42))
        second.finish(.failure(Offline()))
        try await station.receive(.value(-1))
        try await station.finish()
        #expect(first.wasCancelled)
        #expect(station.state.values == [-1])
    }
}
