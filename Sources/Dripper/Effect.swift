//
//  Effect.swift
//  Dripper
//
//  Created by 이창준 on 9/20/24.
//

import Foundation
import OSLog

// MARK: - Effect

public struct Effect<Action>: Sendable {
    enum Work: Sendable {
        case none
        case run(@Sendable (Pour<Action>) async -> Void)
        case refresh(String, RefreshTask.Policy, @Sendable () async throws -> Action, @Sendable (any Error) -> Action)
        case cancel(String)
    }

    let work: Work

    /// Embed child actions while preserving execution policies and cancellation keys.
    public func map<Parent>(_ embed: @escaping @Sendable (Action) -> Parent) -> Effect<Parent> {
        switch work {
        case .none: return .none
        case .cancel(let id): return .cancel(id: id)
        case .run(let operation):
            return Effect<Parent>(work: .run { output in
                await operation(Pour { output(embed($0)) })
            })
        case let .refresh(id, policy, operation, failure):
            return Effect<Parent>(work: .refresh(id, policy, {
                embed(try await operation())
            }, { embed(failure($0)) }))
        }
    }

    /// Run a single-result operation scoped to this station and id.
    public static func refresh(
        id: String,
        policy: RefreshTask.Policy = .replace,
        operation: @escaping @Sendable () async throws -> Action,
        catch failure: @escaping @Sendable (any Error) -> Action
    ) -> Self {
        Self(work: .refresh(id, policy, operation, failure))
    }

    public static func cancel(id: String) -> Self {
        Self(work: .cancel(id))
    }
}

// MARK: - Pour

public struct Pour<Action>: Sendable {
    let pour: @Sendable (Action) -> Void

    public init(pour: @Sendable @escaping (Action) -> Void) {
        self.pour = pour
    }

    public func callAsFunction(_ action: Action) {
        guard !Task.isCancelled else { return }
        pour(action)
    }
}

extension Effect {

    // MARK: Static Computed Properties

    public static var none: Self {
        Self(work: .none)
    }

    // MARK: Static Functions

    /// An explicit error handler receives all thrown errors, including CancellationError.
    /// Without a handler, only non-cancellation errors are logged as faults.
    public static func run(
        blend: @Sendable @escaping (_ pour: Pour<Action>) async throws -> Void,
        catch errorHandler: (@Sendable (_ error: any Error, _ pour: Pour<Action>) async -> Void)? = nil,
        fileID: StaticString = #fileID,
        line: UInt = #line
    ) -> Self {
        Self(work: .run { pour in
            do {
                try await blend(pour)
            } catch {
                guard let errorHandler else {
                    if error is CancellationError { return }
                    os_log(
                        .fault,
                        """
                        An "Effect.run" returned from "\(fileID):\(line)" threw an unhandled error.
                        This error must be handled via the `catch` parameter.
                        """
                    )
                    return
                }
                await errorHandler(error, pour)
            }
        })
    }
}
