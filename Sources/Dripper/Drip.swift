//
//  Drip.swift
//  Dripper
//
//  Created by 이창준 on 8/13/24.
//

import Foundation

public struct Drip<State: StationState, Action>: Dripper {

    // MARK: Properties

    @usableFromInline let drip: @MainActor @Sendable (State, Action) -> Effect<Action>?

    // MARK: Lifecycle

    public init(
        _ drip: @MainActor @Sendable @escaping (_ state: State, _ action: Action) -> Effect<Action>
    ) {
        self.init(internal: drip)
    }

    /// Capture a feature's clients once, without a process-wide dependency registry.
    public init<Dependencies: Sendable>(
        dependencies: Dependencies,
        reduce: @MainActor @Sendable @escaping (State, Action, Dependencies) -> Effect<Action>
    ) {
        self.init { state, action in reduce(state, action, dependencies) }
    }

    public init(_ dripper: some Dripper<State, Action>) {
        self.init(internal: dripper.drip)
    }

    private init(internal drip: @MainActor @Sendable @escaping (State, Action) -> Effect<Action>?) {
        self.drip = drip
    }

    // MARK: Functions

    @MainActor @inlinable
    public func drip(_ state: State, _ action: Action) -> Effect<Action>? {
        drip(state, action)
    }
}
