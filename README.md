# ☕ Dripper

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FCoffeeLog%2FDripper%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/CoffeeLog/Dripper)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FCoffeeLog%2FDripper%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/CoffeeLog/Dripper)

**Dripper** provides independent tools for SwiftUI. Use `RefreshTask` in an existing
observable store, or use `Station` for action-driven state transitions and effects.

## Local candidate

The 6L candidate keeps the 0.3.1 product and deployment targets. It adds
`Station.observableState()`, bounded waits for `TestRequest`, and step tests
with `TestStation.send`, `receive` and `finish`. These additions require the
candidate checkout. See [API selection](API_STABILITY.md) for tradeoffs.

## Installation

Dripper supports iOS 17 and macOS 14 or later with Swift 6. In Xcode, add
`https://github.com/CoffeeLog/Dripper.git` and select the Dripper product.
In a Swift package, add this dependency and include `"Dripper"` in your target:

```swift
.package(url: "https://github.com/CoffeeLog/Dripper.git", exact: "0.3.1")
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
Inject `request.fetch` into the client and start the operation in a task.

```swift
// Candidate checkout. On 0.3.1 use await request.waitUntilStarted().
let request = TestRequest<Int>()
let caller = Task { try await request.fetch() }
try await request.waitUntilStarted(timeout: .seconds(5))
request.finish(.success(42))
let value = try await caller.value
```

The timeout applies only to the start of `fetch()`. A zero or negative
duration checks immediately. If the request has not started by the deadline,
the method throws `TestRequestTimeout` with the supplied `timeout`.
Cancelling the waiting task throws `CancellationError`. Each wait is independent.
Neither outcome cancels the request. You can wait again.
The original `await request.waitUntilStarted()` has no deadline.

Once the request starts, call `finish(.success(value))` or
`finish(.failure(error))` exactly once, even when the fetching task was
cancelled. Await the caller before checking `wasCancelled`. The
[search tests](Examples/SearchDemo/Tests/SearchStoreTests.swift) use this
to deliver an obsolete response after a newer search.

Since 0.2, `TestStation` runs on the main actor and requires Sendable actions.
Its formerly empty `pour` method now reduces the action and processes follow-up
actions in FIFO order, waiting for each finite effect to finish. Send one
action at a time. Use `Station` for long-lived subscriptions. The optional
assertion sees the final state. Use `try await` when the assertion throws.

## Action-driven state with Station

Use a main-actor reducer when the state belongs to the UI. Station and
TestStation accept the same synchronous function. Each action returns an
effect, including `.none` when no follow-up work is needed.

```swift
import Dripper
import Observation

@MainActor @Observable
final class Counter {
    var count = 0

    static func reduce(_ state: Counter, _ amount: Int) -> Effect<Int> {
        state.count += amount
        return .none
    }
}

@MainActor
func increment() -> Int {
    let station = Station(initialState: Counter(), reduce: Counter.reduce)
    station.pour(1)
    return station.count
}
```

Keep one station per feature lifetime. In a checkout with the new
`observableState()` API, a view can read `station.observableState().count`
directly on a class model. This returns the original instance. SwiftUI tracks
the properties that the view reads. Read the model again when switching to a
different station. On 0.3.1, keep using `station.count` or the original model.

On this branch, synchronous reductions and direct model reads do not allocate
a StateStorage actor. Accessing `state`, reading or writing dynamic members,
using a binding, or starting the first run or refresh creates that storage.
Later operations share it. Cancelling an unknown ID does not create storage.

Use `bind(_:pour:)` to route
edits through actions. Direct `bind(_:)` writes bypass the reducer.

The [ReadingList package](Examples/ReadingList) uses an injected async client,
a cancellable refresh and the same reducer in TestStation. Run it separately
with `swift test --package-path Examples/ReadingList`. Its manifest uses the
local checkout for development. For a standalone project, use the release
dependency from Installation and add Dripper to both consuming targets.

### Migrating from 0.2.1

Use `@MainActor @Observable final class State` for mutable UI models. The
class satisfies `Observable & Sendable` without `@unchecked Sendable`.
Both the function initializer and the original result builder use the same
synchronous main-actor reducer:

```swift
struct Add: Dripper {
    var body: some Dripper<Counter, Int> {
        Drip { state, amount in
            state.count += amount
            return .none
        }
    }
}

@MainActor
func makeCounter() -> Station<Counter, Int> {
    Station(initialState: Counter()) { Add() }
}
```

- `Dripper.drip` and the closures passed to `Drip` now use `@MainActor`.
  Isolate synchronous callers and tests with `@MainActor`. From an async
  context outside the main actor, call `await station.pour(action)` with a
  Sendable action. Check any nonisolated protocol requirements on your model,
  such as `CustomStringConvertible.description`, before moving it to the main actor.
- The public `StateStorage` actor still accepts existing Sendable key paths.
  Its main-actor subscript now takes `ReferenceWritableKeyPath<State, Member>`
  without `& Sendable`, so explicit paths such as `\Counter.count` also work.
  Rebuild clients against 0.3.0. Ordinary `station.count` and `station.bind(\.count)`
  calls stay the same.
- Keep reducers short. Capture request inputs and clients in effects and send
  results back as actions. `@Sendable` and `async` alone do not move CPU work
  off the main actor. Run expensive processing on a dedicated worker actor.
  Main-actor isolation still allows other main-actor code holding a state
  reference to mutate it directly.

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
    render: @escaping @MainActor @Sendable (State, [String]) -> Void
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
Use `TestStation.pour` for a final assertion after finite effects drain.
In the candidate checkout, use a separate test station to inspect intermediate states.

```swift
try station.send(.load) { state in
    #expect(state.isLoading)
}
try await station.receive(.loaded(rows)) { state in
    #expect(!state.isLoading)
    #expect(state.rows == rows)
}
try await station.finish()
```

`send` reduces synchronously. Effects run concurrently, but only `receive`
applies their emitted actions. Consume pending responses before sending more
input. A mismatch leaves the next response queued. For actions without
Equatable conformance, use `receive(matching:)`. Both `receive` and `finish`
wait up to five seconds by default. Pass `timeout:` to change this limit.
A timeout ends the wait and leaves the effects running. Call `finish` to check
for unconsumed responses and unfinished work, including cancelled operations
that have yet to return. See [step tests](Tests/DripperTests/TestStationStepsTests.swift).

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

See the [API stability checklist](API_STABILITY.md) for compatibility checks and the criteria for 1.0.

---
Thanks for checking out Dripper! Questions and contributions are always welcome 😊

MIT license - [LICENSE](LICENSE)
