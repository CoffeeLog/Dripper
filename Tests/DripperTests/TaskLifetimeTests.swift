import Dripper
import Testing

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TaskLifetimeTests {
    @Test func suspendedRequestDoesNotRetainRefreshTask() async throws {
        let request = TestRequest<Int>()
        var refresh: RefreshTask? = RefreshTask()
        let isReleased = { [weak refresh] in refresh == nil }
        let handle = refresh?.start(policy: .replace, operation: request.fetch) { _ in
            Issue.record("Delivered after owner release")
        } onFailure: { _ in Issue.record("Unexpected error") }
          onFinish: { Issue.record("Finished after owner release") }
        try await request.waitUntilStarted(timeout: .seconds(5))
        refresh = nil
        #expect(isReleased())
        request.finish(.success(1))
        await handle?.value
    }

    @Test func cancelledHandleCanRetryFromFinishWithoutPublishingLateSuccess() async throws {
        let refresh = RefreshTask()
        let request = TestRequest<Int>()
        var retry: Task<Void, Never>?
        var values: [Int] = []
        let first = refresh.start(policy: .replace, operation: request.fetch) {
            values.append($0)
        } onFailure: { _ in Issue.record("Unexpected failure") } onFinish: {
            #expect(!refresh.isRunning)
            retry = refresh.start(policy: .ignoreIfRunning) { 2 }
                onSuccess: { values.append($0) }
                onFailure: { _ in Issue.record("Retry failed") }
        }
        try await request.waitUntilStarted(timeout: .seconds(5))
        first?.cancel()
        #expect(refresh.isRunning)
        request.finish(.success(1))
        await first?.value
        await retry?.value
        #expect(values == [2])
        #expect(!refresh.isRunning)
    }

    @Test func cancellingPendingProjectionPreservesActiveAndNextDelivery() async throws {
        let projection = ProjectionTask()
        let gate = TestRequest<Int>()
        let next = TestRequest<Int>()
        var values: [Int] = []
        let completed = AsyncStream<Int>.makeStream()
        var deliveries = completed.stream.makeAsyncIterator()
        projection.schedule {
            defer { completed.continuation.yield(1) }
            do { values.append(try await gate.fetch()) }
            catch { Issue.record(error) }
        }
        try await gate.waitUntilStarted(timeout: .seconds(5))
        projection.schedule { Issue.record("Cancelled delivery ran") }
        projection.cancel()
        projection.schedule {
            defer { completed.continuation.yield(2) }
            do { values.append(try await next.fetch()) }
            catch { Issue.record(error) }
        }
        try await next.waitUntilStarted(timeout: .seconds(5))
        gate.finish(.success(1))
        #expect(await deliveries.next() == 1)
        #expect(!gate.wasCancelled)
        #expect(values == [1])
        next.finish(.success(2))
        #expect(await deliveries.next() == 2)
        completed.continuation.finish()
        #expect(values == [1, 2])
    }
}
