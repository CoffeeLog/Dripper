import Foundation

/// The request did not start within the specified duration.
public struct TestRequestTimeout: Error, Equatable {
    public let timeout: Duration

    public init(timeout: Duration) {
        self.timeout = timeout
    }
}

/// A single-use stand-in for an asynchronous client. The test owns completion,
/// even after cancellation, so late responses can be reproduced without timers.
@MainActor
public final class TestRequest<Value: Sendable> {
    private var waiters: [UUID: (ContinuousClock.Instant) -> Void] = [:]
    private var pending: CheckedContinuation<Value, any Error>?
    private var didStart = false

    /// Whether the fetching task was cancelled when it resumed.
    public private(set) var wasCancelled = false

    public init() {}

    public func fetch() async throws -> Value {
        precondition(!didStart, "Use a separate TestRequest for each fetch")
        didStart = true
        defer { wasCancelled = Task.isCancelled }
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            let startedAt = ContinuousClock.now
            for notify in waiters.values { notify(startedAt) }
            waiters.removeAll()
        }
    }

    /// Wait without a deadline. Prefer the throwing overload for bounded tests.
    public func waitUntilStarted() async {
        try? await waitForStart(timeout: nil)
    }

    /// Throws TestRequestTimeout if fetch has not started, or CancellationError
    /// if the waiting task is cancelled. Neither outcome cancels the fetch.
    /// A nonpositive duration checks the current state without suspending.
    public func waitUntilStarted(timeout: Duration) async throws {
        try await waitForStart(timeout: timeout)
    }

    private func waitForStart(timeout: Duration?) async throws {
        try Task.checkCancellation()
        guard !didStart else { return }
        if let timeout, timeout <= .zero { throw TestRequestTimeout(timeout: timeout) }

        // Each observer owns its stream so cancellation only ends its own wait.
        let id = UUID()
        let (stream, signal) = AsyncThrowingStream<Void, any Error>.makeStream()
        let timer: Task<Void, any Error>?
        if let timeout {
            let deadline = ContinuousClock.now.advanced(by: timeout)
            let error = TestRequestTimeout(timeout: timeout)
            // A busy main actor can run fetch before the expired timer resumes.
            waiters[id] = { start in
                signal.finish(throwing: start >= deadline ? error : nil)
            }
            timer = Task {
                try await Task.sleep(until: deadline, clock: .continuous)
                signal.finish(throwing: error)
            }
        } else {
            waiters[id] = { _ in signal.finish() }
            timer = nil
        }
        defer {
            timer?.cancel()
            waiters.removeValue(forKey: id)
        }
        for try await _ in stream {}
        try Task.checkCancellation()
    }

    /// Wait for fetch and complete it in the same main-actor turn.
    /// A timeout or cancellation of this waiter leaves the request available.
    public func respond(
        with result: Result<Value, any Error>,
        timeout: Duration = .seconds(5)
    ) async throws {
        try await waitUntilStarted(timeout: timeout)
        guard pending != nil else { throw TestRequestError.alreadyFinished }
        finish(result)
    }

    /// Call exactly once after `waitUntilStarted()`, including for cancelled requests.
    public func finish(_ result: Result<Value, any Error>) {
        guard let pending else {
            preconditionFailure("TestRequest must be running before finish")
        }
        self.pending = nil
        pending.resume(with: result)
    }
}

public enum TestRequestError: Error, Equatable {
    case alreadyFinished
}
