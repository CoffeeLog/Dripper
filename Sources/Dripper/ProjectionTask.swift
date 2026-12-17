/// Coalesces invalidations until delivery. Read the latest source state inside
/// the first scheduled closure. Use a separate instance per destination.
@MainActor
public final class ProjectionTask {
    private var pending: Task<Void, Never>?

    public init() {}

    deinit { pending?.cancel() }

    /// New changes during an async delivery may schedule the next delivery.
    public func schedule(_ deliver: @escaping @MainActor () async -> Void) {
        guard pending == nil else { return }
        pending = Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, !Task.isCancelled else { return }
            self.pending = nil
            await deliver()
        }
    }

    /// Discard pending work. Already-started deliveries own their own lifetime.
    public func cancel() {
        pending?.cancel()
        pending = nil
    }
}
