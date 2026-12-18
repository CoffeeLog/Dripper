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

    @Test func respondWaitsAndRejectsDoubleCompletion() async throws {
        let request = TestRequest<Int>()
        let caller = Task { try await request.fetch() }
        try await request.respond(with: .success(42))
        #expect(try await caller.value == 42)
        await #expect(throws: TestRequestError.alreadyFinished) {
            try await request.respond(with: .success(7))
        }
    }

    @Test func timedOutResponderLeavesFailureAvailable() async throws {
        let request = TestRequest<Int>()
        await #expect(throws: TestRequestTimeout(timeout: .zero)) {
            try await request.respond(with: .success(0), timeout: .zero)
        }
        let caller = Task { try await request.fetch() }
        try await request.respond(with: .failure(CancellationError()))
        await #expect(throws: CancellationError.self) { try await caller.value }
    }

    @Test func cancelledResponderDoesNotConsumeRequest() async throws {
        let request = TestRequest<Int>()
        let responder = Task { try await request.respond(with: .success(0)) }
        responder.cancel()
        await #expect(throws: CancellationError.self) { try await responder.value }
        let caller = Task { try await request.fetch() }
        try await request.respond(with: .success(1))
        #expect(try await caller.value == 1)
    }
}
