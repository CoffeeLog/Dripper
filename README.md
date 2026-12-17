# ☕ Dripper

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FCoffeeLog%2FDripper%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/CoffeeLog/Dripper)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FCoffeeLog%2FDripper%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/CoffeeLog/Dripper)

**Dripper** provides independent tools for SwiftUI. Use `RefreshTask` in an existing
observable store, or use `Station` for action-driven state transitions and effects.

## Installation

Dripper supports iOS 17 and macOS 14 or later with Swift 6. In Xcode, add
`https://github.com/CoffeeLog/Dripper.git` and select the Dripper product.
In a Swift package, add this dependency and include `"Dripper"` in your target:

```swift
.package(url: "https://github.com/CoffeeLog/Dripper.git", exact: "0.2.1")
```

## Refreshing an observable store

One `RefreshTask` owns one logical request. Use separate instances for unrelated
operations. This example needs only Observation and Dripper.

```swift
import Dripper
import Observation

@MainActor
@Observable
final class SearchStore {
    private let refresh = RefreshTask()
    private let fetch: @Sendable (String) async throws -> [String]
    private(set) var results: [String] = []
    private(set) var error: (any Error)?
    var isSearching: Bool { refresh.isRunning }

    init(fetch: @escaping @Sendable (String) async throws -> [String]) {
        self.fetch = fetch
    }

    func search(_ query: String) async {
        error = nil
        guard !query.isEmpty else {
            refresh.cancel()
            results = []
            return
        }
        await refresh.run(policy: .replace) { [fetch] in
            try await fetch(query)
        } onSuccess: { [weak self] results in
            self?.results = results
        } onFailure: { [weak self] error in
            self?.error = error
        }
    }

    func stop() { refresh.cancel() }
}
```

- `.replace` cancels the previous operation and starts immediately. A late result
  cannot trigger either callback or clear the new request's loading state.
- `.ignoreIfRunning` returns immediately when busy, without invoking any closure.
- `cancel()` invalidates the result and clears `isRunning` immediately. Cancelling
  the caller alone does not stop a store-owned request. Call `stop()` on screen
  exit when the request belongs to the screen. Each caller waits for its own
  operation to return, even when that operation ignores cancellation.
- The operation starts on the main actor. Delegate expensive work to an async
  client. Return data and apply it in the synchronous main-actor callbacks.
  `CancellationError` is silent. Replacement cannot undo writes or other side effects.

### Run the search example

The [SearchDemo](Examples/SearchDemo) SwiftUI app runs on macOS 14 or later
and uses the local Dripper package without a backend. From the repository root:

```sh
swift run --package-path Examples/SearchDemo SearchDemo
swift test --package-path Examples/SearchDemo
```

Clear the field and type `c`, then `co` within a second. The client deliberately
finishes the first request last. Only the matches for `co` should remain.
Clearing the field or closing the window invalidates any pending request.

## Time and identifiers

Pass a `RuntimeClient` to the store initializer and default it to `.live`.
For a fixed date, use `.fixed(now:uuids:)`. Use `TestRuntime` to advance wall
time across requests without sleeping.

```swift
import Dripper
import Foundation

let id = UUID()
let clock = TestRuntime(now: Date(timeIntervalSince1970: 100), uuids: [id])
let runtime = clock.client
clock.advance(by: 60)
assert(runtime.nowMilliseconds() == 160_000)
assert(runtime.makeUUID() == id)
```

Clients from the same runtime share a thread-safe UUID queue. Supply one UUID
per expected call. Exhaustion fails a precondition. Advancing the wall clock
does not wake sleeping tasks.

## Testing asynchronous work

`TestRequest<Value>` lets a main-actor test decide when a single request returns.
Inject `request.fetch` into the client, start the operation in a task, then
`await request.waitUntilStarted()`. Call `request.finish(.success(value))` or
`request.finish(.failure(error))` exactly once, even after cancellation.
Await the caller before checking `wasCancelled`. The
[search tests](Examples/SearchDemo/Tests/SearchStoreTests.swift) use this
to deliver an obsolete response after a newer search.

In 0.2, `TestStation` runs on the main actor and requires Sendable actions.
Its formerly empty `pour` method now reduces the action and processes follow-up
actions in FIFO order, waiting for each finite effect to finish. Send one
action at a time. Use `Station` for long-lived subscriptions. The optional
assertion sees the final state. Use `try await` when the assertion throws.

## Action-driven state with Station

Dripper also supports a lightweight action-driven architecture inspired by
[The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture).

### What's the difference from TCA?

We wanted to use the native Swift feature as much as possible, so we decided to use `@Observable` instead of using custom observation mechanism like `@ObservableState` in TCA.\
Sadly, this means that we can't use solid struct-based state management because of the limitation of `@Observable`.\
`@Observable` currently only supports class-based properties, so we had to use class for our `State`.\
Once Swift supports class-based properties, we will consider migrating to struct-based (or actor-based) state management.


## How to use?

It's basically similar to the original TCA, but with a little bit of simplification.\
Here's a simple example:

### Dripper
First, we have to create a `Dripper` struct that conforms to `Dripper` protocol.\
It has a role equivalent to `Reducer` in TCA.
```swift
import Dripper

struct Counter: Dripper {
    @Observable
    final class State: @unchecked Sendable {
        var count = 0
        @ObservationIgnored private let id: UUID

        init(count: Int = .zero) {
            self.count = count
            self.id = UUID()
        }
    }

    enum Action {
        case increase
        case decrease
    }

    var body: some Dripper<State, Action> {
        Drip { state, action in
            switch action {
            case .increase:
                state.count += 1
                return .none

            case .decrease:
                state.count -= 1
                return .none
            }
        }
    }
}
```

> [!NOTE]
> Station 0.2.1 reduces actions synchronously on the main actor, including
> action bindings. Keep reducers short and do asynchronous work in effects.
> The public StateStorage actor remains available. Keep mutable references
> confined to the station. An unchecked Sendable annotation cannot protect
> direct access from other tasks.

### Station
To use `Dripper` in your SwiftUI views, create a `Station` instance with `Dripper` as its generic type parameter.

```swift
import SwiftUI
import Dripper

struct ContentView: View {
    let station: StationOf<Counter>
}

#Preview {
    CounterView(
        station: Station(initialState: Counter.State()) {
            Counter()
        }

        Button("\(station.count)") {
            station.pour(.increase)
        }
    )
}
```

You can trigger `Action` using the `pour` method and directly access state through the `Station` properties.

### Effects

`Effect` helps you handle side-effects such as asynchronous operations.\
Remember the `.none` we saw in the `Dripper` example?\
Actually, that's one of `Effect` that indicates no side-effects will occur.

Here's an example of how to use `Effect`:

```swift
import Dripper

var body: some Dripper<State, Action> {
    Drip { state, action in
        switch action {
        case .increase:
            state.count += 1
            return .none // means no side-effect

        case .decrease:
            state.count -= 1
            return .run { pour in // means there's a side-effect
                let score = try await fetchScore(for: .now)

                let action = score.isPositive ? Action.increase : Action.decrease
                pour(action) // you can trigger another action
            }
        }
    }
}
```

To handle side-effects, use `.run` with a closure that receives a `pour` function.\
Inside this closure, you can trigger additional actions by calling `pour` with desired `Action` as parameter.

### Requests, clients and child features

Pass a Sendable client (or a struct of clients) at construction. Tests can
supply a different client per station. No shared registry or macro is required.

```swift
struct SearchClient: Sendable {
    var fetch: @Sendable (String) async throws -> [String]
}

enum SearchAction: Sendable {
    case search(String), loaded([String]), failed, stop
}

func searchFeature<State: StationState>(
    client: SearchClient,
    render: @escaping @Sendable (State, [String]) -> Void
) -> Drip<State, SearchAction> {
    Drip(dependencies: client) { state, action, client in
        switch action {
        case .search(let query):
            return .refresh(id: "search.results", policy: .replace) {
                .loaded(try await client.fetch(query))
            } catch: { _ in .failed }
        case .stop:
            return .cancel(id: "search.results")
        case .loaded(let rows):
            render(state, rows)
        case .failed:
            render(state, [])
        }
        return .none
    }
}
```

Each station owns its request IDs. Use `.ignoreIfRunning` to drop duplicates.
Replacement and explicit cancellation suppress late successes and failures.
CancellationError produces no action. The operation must return data without
mutating state directly. Use `.run` for streams that emit multiple actions.

Route a child action explicitly in the parent reducer with
`child.drip(state.child, action)?.map(ParentAction.child) ?? .none`.
Mapping preserves IDs. Prefix IDs for sibling instances in the same station.
TestStation drains finite effects serially. Use Station and TestRequest to
test overlapping requests, as in [IntegrationTests](Tests/DripperTests/IntegrationTests.swift).

### Store projections

Own one `ProjectionTask` per destination. On source invalidation, schedule
a weakly captured closure that reads the latest state when delivered.
Repeated schedules before delivery keep the first closure. Call `cancel()`
when unsubscribing. Work already handed to a destination can continue, so
keep session checks and authorization in the receiving feature.

```swift
projection.schedule { [weak self] in
    guard let self else { return }
    self.dashboard.update(self.calendar.transactions)
}
```

---
Thanks for checking out Dripper! Questions and contributions are always welcome 😊

MIT license - [LICENSE](LICENSE)
