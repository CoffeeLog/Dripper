import Dripper
import Observation
import Testing

private enum Failure: Error { case offline }

/// Suspends until the test chooses a result, even after cancellation.
@MainActor
private final class Request {
    private let started = AsyncStream<Void>.makeStream()
    private var pending: CheckedContinuation<Int, any Error>?
    private(set) var wasCancelled = false

    func fetch() async throws -> Int {
        defer { wasCancelled = Task.isCancelled }
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            started.continuation.finish()
        }
    }

    func waitUntilStarted() async {
        for await _ in started.stream {}
    }

    func finish(_ result: Result<Int, any Error>) {
        pending?.resume(with: result)
        pending = nil
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RefreshTaskTests {
    private let refresh = RefreshTask()

    @Test(arguments: [true, false])
    func replacementRejectsLateSuccessAndFailure(succeeds: Bool) async {
        let first = Request()
        var values: [Int] = []
        let old = Task {
            await refresh.run(policy: .replace, operation: first.fetch) {
                values.append($0)
            } onFailure: { _ in Issue.record("Stale failure") }
        }
        await first.waitUntilStarted()
        await refresh.run(policy: .replace) { 2 } onSuccess: {
            values.append($0)
        } onFailure: { _ in Issue.record("Unexpected failure") }

        first.finish(succeeds ? .success(1) : .failure(Failure.offline))
        await old.value
        #expect(first.wasCancelled)
        #expect(values == [2])
        #expect(!refresh.isRunning)
    }

    @Test func staleCompletionDoesNotClearReplacement() async {
        let first = Request()
        let second = Request()
        let old = Task {
            await refresh.run(policy: .replace, operation: first.fetch) { _ in
                Issue.record("Stale success")
            } onFailure: { _ in Issue.record("Stale failure") }
        }
        await first.waitUntilStarted()
        var value: Int?
        let new = Task {
            await refresh.run(policy: .replace, operation: second.fetch) {
                value = $0
            } onFailure: { _ in Issue.record("Unexpected failure") }
        }
        await second.waitUntilStarted()
        first.finish(.success(1))
        await old.value
        #expect(refresh.isRunning)
        second.finish(.success(2))
        await new.value
        #expect(value == 2)
        #expect(!refresh.isRunning)
    }

    @Test func duplicateIsSkippedAndCallerCancellationDoesNotCancelRequest() async {
        let request = Request()
        var value: Int?
        let caller = Task {
            await refresh.run(policy: .ignoreIfRunning, operation: request.fetch) {
                value = $0
            } onFailure: { _ in Issue.record("Unexpected failure") }
        }
        await request.waitUntilStarted()
        caller.cancel()
        await refresh.run(policy: .ignoreIfRunning) {
            Issue.record("Duplicate operation")
        } onSuccess: { _ in Issue.record("Duplicate success") }
          onFailure: { _ in Issue.record("Duplicate failure") }

        #expect(refresh.isRunning)
        request.finish(.success(7))
        await caller.value
        #expect(!request.wasCancelled)
        #expect(value == 7)
    }

    @Test func explicitCancellationIsImmediateAndObservable() async {
        let request = Request()
        let changes = AsyncStream<Void>.makeStream()
        let idle = withObservationTracking { !refresh.isRunning } onChange: {
            changes.continuation.yield()
        }
        #expect(idle)
        let caller = Task {
            await refresh.run(policy: .replace, operation: request.fetch) { _ in
                Issue.record("Cancelled success")
            } onFailure: { _ in Issue.record("Cancelled failure") }
        }
        await request.waitUntilStarted()
        let running = withObservationTracking { refresh.isRunning } onChange: {
            changes.continuation.yield()
        }
        #expect(running)
        refresh.cancel()
        refresh.cancel()
        #expect(!refresh.isRunning)
        changes.continuation.finish()
        var count = 0
        for await _ in changes.stream { count += 1 }
        #expect(count == 2)
        request.finish(.success(1))
        await caller.value
        #expect(request.wasCancelled)
    }

    @Test func cancellationErrorIsSilentAndFailureAllowsRetry() async {
        var events: [String] = []
        for error in [CancellationError(), Failure.offline] as [any Error] {
            await refresh.run(policy: .ignoreIfRunning) {
                throw error
            } onSuccess: { _ in Issue.record("Unexpected success") }
              onFailure: { _ in events.append("failed") }
            #expect(!refresh.isRunning)
        }
        await refresh.run(policy: .ignoreIfRunning) { 3 } onSuccess: {
            events.append(String($0))
        } onFailure: { _ in Issue.record("Retry failed") }
        #expect(events == ["failed", "3"])
    }

    @Test func independentRefreshesDoNotInterfere() async {
        let request = Request()
        let other = RefreshTask()
        var value: Int?
        let caller = Task {
            await other.run(policy: .replace, operation: request.fetch) {
                value = $0
            } onFailure: { _ in Issue.record("Unexpected failure") }
        }
        await request.waitUntilStarted()
        refresh.cancel()
        #expect(other.isRunning)
        request.finish(.success(4))
        await caller.value
        #expect(value == 4)
    }

    @Test func cancelledOperationReleasesCapturedOwnerAfterReturning() async {
        @MainActor final class Owner {
            let refresh = RefreshTask()
        }

        let request = Request()
        var owner: Owner? = Owner()
        let isReleased = { [weak owner] in owner == nil }
        let caller = Task { [owner] in
            guard let owner else { return }
            await owner.refresh.run(policy: .replace, operation: request.fetch) { _ in
                owner.refresh.cancel()
                Issue.record("Cancelled success")
            } onFailure: { _ in Issue.record("Cancelled failure") }
        }
        await request.waitUntilStarted()
        owner?.refresh.cancel()
        owner = nil
        request.finish(.success(1))
        await caller.value
        #expect(isReleased())
    }

    @Test func completionCanScheduleAnotherRefresh() async {
        var next: Task<Void, Never>?
        var value: Int?
        await refresh.run(policy: .replace) { 1 } onSuccess: { first in
            #expect(!refresh.isRunning)
            next = Task {
                await refresh.run(policy: .ignoreIfRunning) { first + 1 } onSuccess: {
                    value = $0
                } onFailure: { _ in Issue.record("Follow-up failed") }
            }
        } onFailure: { _ in Issue.record("Unexpected failure") }
        await next?.value
        #expect(value == 2)
    }
}
