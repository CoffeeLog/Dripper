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
