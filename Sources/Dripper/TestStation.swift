//
//  TestStation.swift
//  Dripper
//
//  Created by 이창준 on 9/20/24.
//

import Foundation

// MARK: - TestStation

/// A deterministic runner for finite effects. Send one action at a time.
@MainActor
public final class TestStation<State: StationState, Action: Sendable> {

    // MARK: Properties

    public let state: State

    private let dripper: any Dripper<State, Action>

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
