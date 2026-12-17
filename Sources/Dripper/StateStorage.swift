import Foundation

/// State reads, binding writes and reductions all run on the main actor.
@dynamicMemberLookup
public actor StateStorage<State: Sendable, Action: Sendable>: StateYieldPolicy {
    private let reduce: @MainActor @Sendable (State, Action) -> Effect<Action>
    @MainActor let state: State
    @MainActor private var tasks: [UUID: Task<Void, Never>] = [:]
    @MainActor private var refreshes: [String: RefreshTask] = [:]

    init(initialState state: State, dripper: some Dripper<State, Action>) {
        self.state = state
        self.reduce = { state, action in dripper.drip(state, action) ?? .none }
    }

    init(
        initialState state: State,
        reduce: @escaping @MainActor @Sendable (State, Action) -> Effect<Action>
    ) {
        self.state = state
        self.reduce = reduce
    }

    deinit {
        for task in tasks.values { task.cancel() }
        guard !refreshes.isEmpty else { return }
        let active = refreshes
        Task { @MainActor in
            for refresh in active.values { refresh.cancel() }
        }
    }

    @MainActor
    public subscript<Member>(
        dynamicMember dynamicMember: ReferenceWritableKeyPath<State, Member>
    ) -> Member {
        get { state[keyPath: dynamicMember] }
        set { state[keyPath: dynamicMember] = newValue }
    }

    @MainActor
    func pour(_ action: Action) {
        execute(reduce(state, action))
    }

    @MainActor
    func execute(_ effect: Effect<Action>) {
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
