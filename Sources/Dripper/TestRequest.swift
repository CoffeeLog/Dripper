/// A single-use stand-in for an asynchronous client. The test owns completion,
/// even after cancellation, so late responses can be reproduced without timers.
@MainActor
public final class TestRequest<Value: Sendable> {
    private let started = AsyncStream<Void>.makeStream()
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
            started.continuation.finish()
        }
    }

    public func waitUntilStarted() async {
        for await _ in started.stream {}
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
