import Observation

/// Owns one logical refresh at a time. Use a separate instance for each independent request.
@MainActor
@Observable
public final class RefreshTask {
    public enum Policy: Sendable {
        /// Invalidate the previous result and start without waiting for cancellation.
        case replace
        /// Return immediately if a request is already running.
        case ignoreIfRunning
    }

    private var current: Task<Void, Never>?
    @ObservationIgnored private var generation: UInt = 0

    public init() {}

    /// Indicates whether a request can still deliver a result.
    public var isRunning: Bool { current != nil }

    /// Invalidates the result immediately, even if the operation ignores cancellation.
    public func cancel() {
        generation &+= 1
        let previous = current
        current = nil
        previous?.cancel()
    }

    /// Runs an operation and delivers only the current result on the main actor.
    ///
    /// Return data from the operation and mutate state in the synchronous callbacks.
    /// Cancellation of the caller does not cancel this store-owned request. Call
    /// `cancel()` explicitly. Each caller waits until its own operation returns.
    public func run<Value>(
        policy: Policy,
        operation: @escaping @MainActor () async throws -> Value,
        onSuccess: @escaping @MainActor (Value) -> Void,
        onFailure: @escaping @MainActor (any Error) -> Void
    ) async {
        let task = start(policy: policy, operation: operation, onSuccess: onSuccess, onFailure: onFailure)
        await task?.value
    }

    // Register synchronously so a following Station action can replace or cancel this request.
    @discardableResult
    func start<Value>(
        policy: Policy,
        operation: @escaping @MainActor () async throws -> Value,
        onSuccess: @escaping @MainActor (Value) -> Void,
        onFailure: @escaping @MainActor (any Error) -> Void,
        onFinish: @escaping @MainActor () -> Void = {}
    ) -> Task<Void, Never>? {
        if policy == .ignoreIfRunning, isRunning { return nil }

        generation &+= 1
        let request = generation
        current?.cancel()
        let task = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            let result: Result<Value, any Error>
            do {
                result = .success(try await operation())
            } catch {
                result = .failure(error)
            }

            guard let self, self.generation == request else { return }
            self.current = nil
            onFinish()
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let value):
                onSuccess(value)
            case .failure(is CancellationError):
                break
            case .failure(let error):
                onFailure(error)
            }
        }
        current = task
        return task
    }
}
