import Dripper
import Observation

#if swift(>=6)
#error("This consumer must compile in Swift 5 language mode.")
#endif

@MainActor @Observable
public final class Counter {
    public var count = 0
    public init() {}
}

public struct Increment: Dripper {
    public var body: some Dripper<Counter, Int> {
        Drip { state, amount in
            state.count += amount
            return .none
        }
    }

    public init() {}
}

@MainActor
public func makeStation() -> StationOf<Increment> {
    Station(initialState: Counter()) { Increment() }
}

@MainActor
public func startIncrement(_ refresh: RefreshTask, counter: Counter) -> Task<Void, Never>? {
    refresh.start(policy: .ignoreIfRunning) {
        1
    } onSuccess: { amount in
        counter.count += amount
    } onFailure: { _ in
        counter.count = -1
    }
}
