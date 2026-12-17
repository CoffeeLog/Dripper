//
//  Station.swift
//  Dripper
//
//  Created by 이창준 on 9/20/24.
//

import Foundation

public typealias StationState = Observable & Sendable

public typealias StationOf<D: Dripper> = Station<D.State, D.Action>

// MARK: - Station

/// Owns observable state and coordinates actions and effects on the main actor.
@MainActor
@dynamicMemberLookup
public final class Station<State: StationState, Action: Sendable>: StateYieldPolicy {

    // MARK: Properties

    public let state: StateStorage<State, Action>

    // MARK: Lifecycle

    public convenience init(
        initialState: State,
        dripper: @Sendable @autoclosure () -> some Dripper<State, Action>
    ) {
        self.init(state: initialState, dripper: dripper())
    }

    public convenience init(
        initialState: State,
        @DripperBuilder<State, Action> _ dripperBuilder: () -> some Dripper<State, Action>
    ) {
        self.init(state: initialState, dripper: dripperBuilder())
    }

    init<D: Dripper>(state: D.State, dripper: D) where D.State == State, D.Action == Action {
        let stateStorage = StateStorage(initialState: state, dripper: dripper)
        self.state = stateStorage
    }

    /// Use an isolated reducer for main-actor observable models and clients.
    public init(
        initialState: State,
        reduce: @escaping @MainActor @Sendable (State, Action) -> Effect<Action>
    ) {
        self.state = StateStorage(initialState: initialState, reduce: reduce)
    }

    /// The original reference for direct Observation tracking in views.
    /// Send changes through pour when the reducer owns the mutation.
    public func observableState() -> State where State: AnyObject {
        state.state
    }

    // MARK: Functions

    public func pour(_ action: Action) {
        state.pour(action)
    }

    public subscript<Member>(
        dynamicMember dynamicMember: ReferenceWritableKeyPath<StateStorage<State, Action>, Member>
    ) -> Member {
        get { state[keyPath: dynamicMember] }
        set { state[keyPath: dynamicMember] = newValue }
    }
}

#if canImport(SwiftUI)
import SwiftUI

extension Station {
    /// Writes directly to state, preserving the original 0.0.11 binding behavior.
    public func bind<Member>(
        _ dynamicMember: ReferenceWritableKeyPath<StateStorage<State, Action>, Member>
    ) -> Binding<Member> {
        Binding(
            get: { self.state[keyPath: dynamicMember] },
            set: { self.state[keyPath: dynamicMember] = $0 }
        )
    }

    /// Routes writes through an action so the dripper controls the mutation.
    public func bind<Member>(
        _ dynamicMember: ReferenceWritableKeyPath<StateStorage<State, Action>, Member>,
        pour bindAction: @escaping (Member) -> Action
    ) -> Binding<Member> {
        Binding(
            get: {
                self.state[keyPath: dynamicMember]
            },
            set: { newValue in
                self.pour(bindAction(newValue))
            }
        )
    }
}
#endif
