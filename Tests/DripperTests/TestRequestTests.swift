import Dripper
import Testing

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TestRequestTests {
    @Test(arguments: [Duration.zero, .seconds(-1), .milliseconds(10)])
    func timeoutLeavesRequestUsable(timeout: Duration) async throws {
        let request = TestRequest<Int>()
        await #expect(throws: TestRequestTimeout(timeout: timeout)) {
            try await request.waitUntilStarted(timeout: timeout)
        }
        let fetch = Task { try await request.fetch() }
        try await request.waitUntilStarted(timeout: .seconds(5))
        request.finish(.success(42))
        #expect(try await fetch.value == 42)
        try await request.waitUntilStarted(timeout: .zero)
    }

    @Test func timeoutDoesNotWakeAnotherWaiter() async throws {
        let request = TestRequest<Int>()
        var returned = false
        let waiter = Task {
            try await request.waitUntilStarted(timeout: .seconds(5))
            returned = true
        }
        await #expect(throws: TestRequestTimeout.self) {
            try await request.waitUntilStarted(timeout: .milliseconds(10))
        }
        #expect(!returned)
        let fetch = Task { try await request.fetch() }
        try await waiter.value
        request.finish(.success(1))
        #expect(try await fetch.value == 1)
    }

    @Test func cancelledWaitDoesNotEndLegacyWait() async throws {
        let request = TestRequest<Int>()
        var legacyReturned = false
        let legacy = Task {
            await request.waitUntilStarted()
            legacyReturned = true
        }
        let waiter = Task { try await request.waitUntilStarted(timeout: .seconds(5)) }
        await Task.yield()
        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }
        #expect(!legacyReturned)
        let fetch = Task { try await request.fetch() }
        await legacy.value
        #expect(legacyReturned)
        request.finish(.success(2))
        #expect(try await fetch.value == 2)
    }
}
