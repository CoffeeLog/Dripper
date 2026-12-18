//
//  TestStation.swift
//  Dripper
//
//  Created by 이창준 on 9/20/24.
//

import Foundation

// MARK: - TestStation

/// Drain finite effects with pour, or step through emissions with send, receive and finish.
@MainActor
public final class TestStation<State: StationState, Action: Sendable> {

    // MARK: Properties

    public let state: State

    private let dripper: any Dripper<State, Action>

    private var responses: ArraySlice<Action> = []
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var refreshes: [String: RefreshTask] = [:]
    private var wake: AsyncStream<Void>.Continuation?

    deinit {
        for task in tasks.values { task.cancel() }
    }

    // MARK: Lifecycle

    public convenience init(
        initialState: State,
        dripper: some Dripper<State, Action>
    ) {
        self.init(state: initialState, dripper: dripper)
    }

    public convenience init(
        initialState: State,
        @DripperBuilder<State, Action> _ dripperBuilder: () -> some Dripper<State, Action>
    ) {
        self.init(state: initialState, dripper: dripperBuilder())
    }

    init<D: Dripper>(
        state: D.State,
        dripper: D
    ) where D.State == State, D.Action == Action {
        self.state = state
        self.dripper = dripper
    }

    /// Use an isolated reducer for main-actor observable models and clients.
    public convenience init(
        initialState: State,
        reduce: @escaping @MainActor @Sendable (State, Action) -> Effect<Action>
    ) {
        self.init(state: initialState, dripper: Drip(reduce))
    }

    // MARK: Functions

    /// Reduces the action, then processes emitted actions in FIFO order.
    /// Each effect must finish before the next action runs. The assertion sees
    /// the final state and any error it throws is propagated to the caller.
    public func pour(
        _ action: Action,
        assert check: ((_ state: State) throws -> Void)? = nil,
        fileID _: StaticString = #fileID,
        file _: StaticString = #filePath,
        line _: UInt = #line,
        column _: UInt = #column
    ) async rethrows {
        var pending: ArraySlice<Action> = [action]
        while let next = pending.popFirst() {
            guard let effect = dripper.drip(state, next) else { continue }
            switch effect.work {
            case .none, .cancel:
                break
            case let .refresh(_, policy, operation, failure):
                var response: Action?
                await RefreshTask().run(policy: policy, operation: { try await operation() }) {
                    response = $0
                } onFailure: {
                    response = failure($0)
                }
                if let response { pending.append(response) }
            case .run(let operation):
                let (actions, continuation) = AsyncStream<Action>.makeStream()
                await operation(Pour { continuation.yield($0) })
                continuation.finish()
                for await emitted in actions { pending.append(emitted) }
            }
        }
        try check?(state)
    }
}

/// Failures reported by the step-by-step test API.
public enum TestStationError: Error, Equatable {
    case unexpectedAction(String)
    case missingAction
    case unfinishedEffects(Int)
    case concurrentWait
}

extension TestStation {
    /// Apply input immediately. Emissions wait for an explicit receive.
    public func send(_ action: Action, assert check: (State) throws -> Void = { _ in }) throws {
        if let pending = responses.first {
            throw TestStationError.unexpectedAction(String(reflecting: pending))
        }
        reduce(action)
        try check(state)
    }

    /// Match the next emission before reducing it. A mismatch leaves it queued.
    public func receive(
        _ expected: Action,
        timeout: Duration = .seconds(5),
        assert check: (State) throws -> Void = { _ in }
    ) async throws where Action: Equatable {
        try await waitForResponseOrCompletion(timeout)
        guard let next = responses.first else { throw TestStationError.missingAction }
        guard next == expected else {
            throw TestStationError.unexpectedAction(
                "Expected \(String(reflecting: expected)), received \(String(reflecting: next))"
            )
        }
        try consume(next, assert: check)
    }

    public func receive(
        timeout: Duration = .seconds(5),
        matching matches: (Action) -> Bool,
        assert check: (State) throws -> Void = { _ in }
    ) async throws {
        try await waitForResponseOrCompletion(timeout)
        guard let next = responses.first else { throw TestStationError.missingAction }
        guard matches(next) else { throw TestStationError.unexpectedAction(String(reflecting: next)) }
        try consume(next, assert: check)
    }

    private func consume(_ next: Action, assert check: (State) throws -> Void) throws {
        responses.removeFirst()
        if responses.isEmpty { responses = [] }
        reduce(next)
        try check(state)
    }

    /// Require all effects to return and all emissions to be consumed.
    public func finish(timeout: Duration = .seconds(5)) async throws {
        try await waitForResponseOrCompletion(timeout)
        if let pending = responses.first {
            throw TestStationError.unexpectedAction(String(reflecting: pending))
        }
        if !tasks.isEmpty { throw TestStationError.unfinishedEffects(tasks.count) }
    }

    private func waitForResponseOrCompletion(_ timeout: Duration) async throws {
        try Task.checkCancellation()
        guard wake == nil else { throw TestStationError.concurrentWait }
        guard responses.isEmpty, !tasks.isEmpty, timeout > .zero else { return }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        let (events, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        wake = signal
        let timer = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            signal.finish()
        }
        defer {
            timer.cancel()
            wake = nil
        }
        for await _ in events {
            if !responses.isEmpty || tasks.isEmpty { break }
        }
        try Task.checkCancellation()
    }

    private func enqueue(_ action: Action) {
        responses.append(action)
        wake?.yield()
    }

    private func completed(_ id: UUID) {
        tasks[id] = nil
        wake?.yield()
    }

    private func reduce(_ action: Action) {
        guard let effect = dripper.drip(state, action) else { return }
        switch effect.work {
        case .none:
            break
        case .cancel(let key):
            refreshes.removeValue(forKey: key)?.cancel()
        case let .refresh(key, policy, operation, failure):
            let refresh = refreshes[key] ?? RefreshTask()
            refreshes[key] = refresh
            guard let task = refresh.start(
                policy: policy,
                operation: { try await operation() },
                onSuccess: { [weak self] in self?.enqueue($0) },
                onFailure: { [weak self] in self?.enqueue(failure($0)) },
                onFinish: { [weak self] in self?.refreshes[key] = nil }
            ) else { return }
            // Even a cancelled operation may still be holding a continuation.
            let id = UUID()
            tasks[id] = task
            Task { [weak self] in
                await task.value
                self?.completed(id)
            }
        case .run(let operation):
            let id = UUID()
            tasks[id] = Task { [weak self] in
                let (actions, output) = AsyncStream<Action>.makeStream()
                let reader = Task { [weak self] in
                    for await action in actions { self?.enqueue(action) }
                }
                await operation(Pour { output.yield($0) })
                output.finish()
                await reader.value
                self?.completed(id)
            }
        }
    }
}
