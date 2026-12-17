import Foundation

/// State reads, binding writes and reductions all run on the main actor.
@dynamicMemberLookup
public actor StateStorage<State: Sendable, Action: Sendable>: StateYieldPolicy {
    private let dripper: any Dripper<State, Action>
    @MainActor private var state: State
    @MainActor private var tasks: [UUID: Task<Void, Never>] = [:]
    @MainActor private var refreshes: [String: RefreshTask] = [:]

    init(initialState state: State, dripper: some Dripper<State, Action>) {
        self.state = state
        self.dripper = dripper
    }

    deinit {
        for task in tasks.values { task.cancel() }
        let active = refreshes
        Task { @MainActor in
            for refresh in active.values { refresh.cancel() }
        }
    }

    @MainActor
    public subscript<Member>(
        dynamicMember dynamicMember: ReferenceWritableKeyPath<State, Member> & Sendable
    ) -> Member {
        get { state[keyPath: dynamicMember] }
        set { state[keyPath: dynamicMember] = newValue }
    }

    @MainActor
    func pour(_ action: Action) {
        guard let effect = dripper.drip(state, action) else { return }
        switch effect.work {
        case .none:
            break
        case .cancel(let id):
            refreshes.removeValue(forKey: id)?.cancel()
        case let .refresh(id, policy, operation, failure):
            let refresh = refreshes[id] ?? RefreshTask()
            refreshes[id] = refresh
            refresh.start(policy: policy, operation: { try await operation() }) { [weak self] action in
                self?.pour(action)
            } onFailure: { [weak self] error in
                self?.pour(failure(error))
            } onFinish: { [weak self] in
                self?.refreshes[id] = nil
            }
        case .run(let operation):
            let id = UUID()
            tasks[id] = Task { @MainActor [weak self] in
                await operation(Pour { [weak self] action in
                    Task { @MainActor in self?.pour(action) }
                })
                self?.tasks[id] = nil
            }
        }
    }
}
