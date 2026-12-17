import Observation
import Testing
import os
@testable import Dripper

private enum Failure: Error { case offline }

private enum Event: Sendable {
    case load(TestRequest<Int>, RefreshTask.Policy)
    case stop
    case received(Int)
}

private struct Client: Sendable {
    let fetch: @Sendable (TestRequest<Int>) async throws -> Int
}

@Observable
private final class Model: Sendable {
    let values = OSAllocatedUnfairLock(initialState: [Int]())
    var history: [Int] { values.withLock { $0 } }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct IntegrationTests {
    private func feature(_ updates: AsyncStream<Int>.Continuation) -> Drip<Model, Event> {
        let client = Client { try await $0.fetch() }
        return Drip(dependencies: client) { state, action, client in
            switch action {
            case .load(let request, let policy):
                return Effect<Int>.refresh(id: "child.load", policy: policy) {
                    try await client.fetch(request)
                } catch: { _ in -1 }.map(Event.received)
            case .stop:
                return Effect<Int>.cancel(id: "child.load").map(Event.received)
            case .received(let value):
                state.values.withLock { $0.append(value) }
                updates.yield(value)
                return .none
            }
        }
    }

    @Test func replacementAndCancellationSuppressLateResults() async {
        let updates = AsyncStream<Int>.makeStream()
        let state = Model()
        let station = Station(initialState: state) { feature(updates.continuation) }
        defer { withExtendedLifetime(station) {} }
        let first = TestRequest<Int>()
        let second = TestRequest<Int>()
        let last = TestRequest<Int>()
        station.pour(.load(first, .replace))
        await first.waitUntilStarted()
        station.pour(.load(second, .replace))
        await second.waitUntilStarted()
        station.pour(.stop)
        first.finish(.success(1))
        second.finish(.failure(Failure.offline))
        while !first.wasCancelled || !second.wasCancelled {
            guard !Task.isCancelled else { return }
            await Task.yield()
        }
        station.pour(.load(last, .replace))
        await last.waitUntilStarted()
        last.finish(.success(3))
        var iterator = updates.stream.makeAsyncIterator()
        #expect(await iterator.next() == 3)
        #expect(state.history == [3])
    }

    @Test func duplicatesIgnoredWithinOneStationOnly() async {
        let updates = AsyncStream<Int>.makeStream()
        let reducer = feature(updates.continuation)
        let a = Station(initialState: Model()) { reducer }
        let b = Station(initialState: Model()) { reducer }
        let first = TestRequest<Int>()
        let second = TestRequest<Int>()
        a.pour(.load(first, .ignoreIfRunning))
        await first.waitUntilStarted()
        a.pour(.load(second, .ignoreIfRunning))
        b.pour(.load(second, .ignoreIfRunning))
        await second.waitUntilStarted()
        second.finish(.failure(Failure.offline))
        var iterator = updates.stream.makeAsyncIterator()
        #expect(await iterator.next() == -1)
        first.finish(.success(1))
        #expect(await iterator.next() == 1)
        withExtendedLifetime((a, b)) {}
    }

    @Test func childResponseReturnsThroughParent() async {
        enum ParentAction: Sendable { case child(Int) }
        final class Parent: Observable, Sendable { let child = Model() }
        let child = Drip<Model, Int> { state, action in
            if action == 0 { return .refresh(id: "child") { 7 } catch: { _ in -1 } }
            state.values.withLock { $0.append(action) }
            return .none
        }
        let station = TestStation(initialState: Parent()) {
            Drip<Parent, ParentAction> { state, action in
                switch action {
                case .child(let value):
                    return child.drip(state.child, value)?.map(ParentAction.child) ?? .none
                }
            }
        }
        await station.pour(.child(0))
        #expect(station.state.child.history == [7])
    }

    @Test func finiteMappedRefreshAndRun() async {
        let station = TestStation(initialState: Model()) {
            Drip<Model, Int> { state, value in
                switch value {
                case 0: return Effect<Int>.run { $0(1) }.map { $0 + 1 }
                case 2: return Effect<Int>.refresh(id: "load") { 4 } catch: { _ in -1 }.map { $0 + 1 }
                case 5: return .refresh(id: "fail") { throw Failure.offline } catch: { _ in -1 }
                default:
                    state.values.withLock { $0.append(value) }
                    return .refresh(id: "cancel") { throw CancellationError() } catch: { _ in 42 }
                }
            }
        }
        await station.pour(0)
        #expect(station.state.history == [-1])
    }

    @Test func projectionReadsLatestValueAndCanReschedule() async {
        let projection = ProjectionTask()
        let updates = AsyncStream<Int>.makeStream()
        let source = Model()
        source.values.withLock { $0.append(1) }
        projection.schedule { updates.continuation.yield(-1) }
        projection.cancel()
        projection.schedule {
            updates.continuation.yield(source.history.last ?? 0)
            projection.schedule { updates.continuation.yield(3) }
        }
        source.values.withLock { $0.append(2) }
        projection.schedule { updates.continuation.yield(-2) }
        var iterator = updates.stream.makeAsyncIterator()
        #expect(await iterator.next() == 2)
        #expect(await iterator.next() == 3)
    }
}
