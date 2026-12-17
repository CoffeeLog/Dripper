import Dripper
import Observation
import Testing

private enum Failure: Error { case offline }

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RefreshTaskTests {
    private let refresh = RefreshTask()

    @Test(arguments: [true, false])
    func replacementRejectsLateSuccessAndFailure(succeeds: Bool) async throws {
        let first = TestRequest<Int>()
        var values: [Int] = []
        let old = Task {
            await refresh.run(policy: .replace, operation: first.fetch) {
                values.append($0)
            } onFailure: { _ in Issue.record("Stale failure") }
        }
        try await first.waitUntilStarted(timeout: .seconds(5))
        await refresh.run(policy: .replace) { 2 } onSuccess: {
            values.append($0)
        } onFailure: { _ in Issue.record("Unexpected failure") }

        first.finish(succeeds ? .success(1) : .failure(Failure.offline))
        await old.value
        #expect(first.wasCancelled)
        #expect(values == [2])
        #expect(!refresh.isRunning)
    }

    @Test func staleCompletionDoesNotClearReplacement() async throws {
        let first = TestRequest<Int>()
        let second = TestRequest<Int>()
        let old = Task {
            await refresh.run(policy: .replace, operation: first.fetch) { _ in
                Issue.record("Stale success")
            } onFailure: { _ in Issue.record("Stale failure") }
        }
        try await first.waitUntilStarted(timeout: .seconds(5))
        var value: Int?
        let new = Task {
            await refresh.run(policy: .replace, operation: second.fetch) {
                value = $0
            } onFailure: { _ in Issue.record("Unexpected failure") }
        }
        try await second.waitUntilStarted(timeout: .seconds(5))
        first.finish(.success(1))
        await old.value
        #expect(refresh.isRunning)
        second.finish(.success(2))
        await new.value
        #expect(value == 2)
        #expect(!refresh.isRunning)
    }

    @Test func duplicateIsSkippedAndCallerCancellationDoesNotCancelRequest() async throws {
        let request = TestRequest<Int>()
        var value: Int?
        let caller = Task {
            await refresh.run(policy: .ignoreIfRunning, operation: request.fetch) {
                value = $0
            } onFailure: { _ in Issue.record("Unexpected failure") }
        }
        try await request.waitUntilStarted(timeout: .seconds(5))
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

    @Test func explicitCancellationIsImmediateAndObservable() async throws {
        let request = TestRequest<Int>()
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
        try await request.waitUntilStarted(timeout: .seconds(5))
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

    @Test func independentRefreshesDoNotInterfere() async throws {
        let request = TestRequest<Int>()
        let other = RefreshTask()
        var value: Int?
        let caller = Task {
            await other.run(policy: .replace, operation: request.fetch) {
                value = $0
            } onFailure: { _ in Issue.record("Unexpected failure") }
        }
        try await request.waitUntilStarted(timeout: .seconds(5))
        refresh.cancel()
        #expect(other.isRunning)
        request.finish(.success(4))
        await caller.value
        #expect(value == 4)
    }

    @Test func cancelledOperationReleasesCapturedOwnerAfterReturning() async throws {
        @MainActor final class Owner {
            let refresh = RefreshTask()
        }

        let request = TestRequest<Int>()
        var owner: Owner? = Owner()
        let isReleased = { [weak owner] in owner == nil }
        let caller = Task { [owner] in
            guard let owner else { return }
            await owner.refresh.run(policy: .replace, operation: request.fetch) { _ in
                owner.refresh.cancel()
                Issue.record("Cancelled success")
            } onFailure: { _ in Issue.record("Cancelled failure") }
        }
        try await request.waitUntilStarted(timeout: .seconds(5))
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
