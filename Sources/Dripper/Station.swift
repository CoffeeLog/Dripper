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

    @usableFromInline let model: State
    private let reduce: @MainActor @Sendable (State, Action) -> Effect<Action>
    private(set) var storage: StateStorage<State, Action>?

    /// Bindings and effects share the same storage for the lifetime of the station.
    public var state: StateStorage<State, Action> {
        if let storage { return storage }
        let storage = StateStorage(initialState: model, reduce: reduce)
        self.storage = storage
        return storage
    }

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

    convenience init<D: Dripper>(state: D.State, dripper: D) where D.State == State, D.Action == Action {
        self.init(initialState: state) { model, action in
            dripper.drip(model, action) ?? .none
        }
    }

    /// Use an isolated reducer for main-actor observable models and clients.
    public init(
        initialState: State,
        reduce: @escaping @MainActor @Sendable (State, Action) -> Effect<Action>
    ) {
        self.model = initialState
        self.reduce = reduce
    }

    /// The original reference for direct Observation tracking in views.
    /// Send changes through pour when the reducer owns the mutation.
    @inlinable public func observableState() -> State where State: AnyObject {
        model
    }

    // MARK: Functions

    public func pour(_ action: Action) {
        let effect = reduce(model, action)
        switch effect.work {
        case .none: return
        case .cancel: storage?.execute(effect)
        case .run, .refresh: state.execute(effect)
        }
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
