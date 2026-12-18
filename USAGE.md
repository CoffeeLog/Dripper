# Using Dripper

This guide follows the working branch. `fixedTime`, `init(onRunningChange:)`,
`respond(with:timeout:)` and the expanded mismatch message are unreleased.
For version 1.0.0, use the [tagged guide](https://github.com/CoffeeLog/Dripper/blob/1.0.0/USAGE.md).

## Choosing a starting point

Keep an existing observable store when its methods already express the feature's
rules. Add a `RefreshTask` for competing requests, a `RuntimeClient` for time
and IDs, or a `ProjectionTask` for repeated invalidations. Each works independently.

Use `Station` when several inputs change the same state and you want to review
the transitions together. For example, reload starts loading, cancellation
clears it, and only an accepted response changes the last update time.
A reducer makes that sequence explicit and lets `TestStation` check each step.

Compare [SearchDemo and ReadingList](Examples/README.md) before changing
an existing store. Both handle late responses. Only ReadingList represents
those transitions as actions.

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

### Starting from a synchronous callback

Use `start` from a main-actor button handler or delegate
method. Keep `run` when the caller already awaits completion.
For the SearchStore above, this method can live inside the class:

```swift
func submit(_ query: String) {
    error = nil
    guard !query.isEmpty else {
        stop()
        results = []
        return
    }
    refresh.start(policy: .replace) { [fetch] in
        try await fetch(query)
    } onSuccess: { [weak self] in
        self?.results = $0
    } onFailure: { [weak self] in
        self?.error = $0
    }
}
```

Registration is synchronous. A second submission can replace the first
before its operation starts. A suppressed duplicate returns nil. Tests can
await the returned task's value to wait for that particular operation.

### Ownership and cancellation

Keep the refresh on the object that decides when results expire. For a search
screen, call `stop()` on disappearance. For a shared store, cancel on sign-out
or account change so a single view leaving does not interrupt other observers.

| Event | Loading state | Callbacks for that request |
| --- | --- | --- |
| Caller awaiting `run` is cancelled | The request continues | Normal delivery unless invalidated |
| `refresh.cancel()` | Clears immediately | None after cancellation |
| A new request replaces it | Tracks the replacement | No further callbacks for the old request |
| Only the handle from `start` is cancelled | Clears when the task exits | Only `onFinish` if still current |
| Operation throws `CancellationError` | Clears when the task exits | Only `onFinish` if still current |

Observe `isRunning` when possible. For a store that publishes its own flag,
use `init(onRunningChange:)` to mirror transitions. This callback runs on
the main actor. Registration sets the flag immediately. A replacement keeps
it true, and an explicit cancel clears it even when the operation ignores
cancellation. Suppressed duplicates do not trigger the callback.

```swift
import Combine
import Dripper

@MainActor
final class RepositoryStore: ObservableObject {
    @Published private(set) var isLoading = false
    private lazy var refresh = RefreshTask { [weak self] running in
        self?.isLoading = running
    }
}
```

The running-state callback fires before per-request callbacks. If it starts
another request or calls `cancel()` when loading clears, the old request
cannot deliver any remaining callbacks. For a current request,
`onFinish` runs after loading clears and before result delivery. Starting a new
request there suppresses the previous result. Use the success and failure
callbacks to apply results.

Capture the client and input values in the operation. Capture the store weakly
in callbacks. Unwrapping a weak store before a long `await` can keep it alive
until the operation returns. Cancellation cannot force a client to resume.
The [screen lifetime test](Examples/SearchDemo/Tests/SearchStoreTests.swift)
releases the store while the client still holds a response.

### Run the search example

The [SearchDemo](Examples/SearchDemo) SwiftUI app runs on macOS 14 or later
and uses `start` in a synchronous SwiftUI `onChange` handler. From the repository root:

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

Use `fixedTime` when the timestamp matters but the test needs fresh UUIDs.
Use `fixed(now:uuids:)` for a known sequence of identifiers.

```swift
import Dripper
import Foundation

let runtime = RuntimeClient.fixedTime(Date(timeIntervalSince1970: 100))
assert(runtime.nowMilliseconds() == 100_000)
assert(runtime.makeUUID() != runtime.makeUUID())
```

Create a fresh clock per test when time changes. The
[ReadingList tests](Examples/ReadingList/Tests/ReadingListTests.swift)
share a station factory across scenarios. Each test gets its own clock
and supplies only the fetch behavior it needs.

## Testing asynchronous work

`TestRequest<Value>` lets a main-actor test decide when a single request returns.
Inject `request.fetch` into the client and start the operation in a task.

```swift
let request = TestRequest<Int>()
let caller = Task { try await request.fetch() }
try await request.respond(with: .success(42))
let value = try await caller.value
```

`respond(with:timeout:)` waits up to five seconds by default, then completes
the request as soon as it starts. A second response throws
`TestRequestError.alreadyFinished`. Use the separate `waitUntilStarted(timeout:)`
and `finish` calls when the test needs to inspect loading or cancel before
the response arrives.

The timeout applies only to the start of `fetch()`. A zero or negative
duration checks immediately. If the request has not started by the deadline,
the method throws `TestRequestTimeout` with the supplied `timeout`.
Cancelling the waiting task throws `CancellationError`. Each wait is independent.
Neither outcome cancels the request. You can wait again.
The original `await request.waitUntilStarted()` has no deadline.

When using the two-step form, call `finish(.success(value))` or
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

Keep one station per feature lifetime. With the
`observableState()` API, a view can read `station.observableState().count`
directly on a class model. This returns the original instance. SwiftUI tracks
the properties that the view reads. Read the model again when switching to a
different station. On 0.3.1, keep using `station.count` or the original model.

Since 0.4.0, synchronous reductions and direct model reads do not allocate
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
A refresh that throws `CancellationError` produces no action. Return data
from the operation and mutate state in the reducer.

Use `.run` for streams that emit multiple actions. Its explicit `catch`
handler receives all errors, including `CancellationError`. Return early
there if cancellation needs no cleanup. A cancelled task cannot emit
through `Pour`. The keyed `.cancel(id:)` applies only to `.refresh`.

Route a child action explicitly in the parent reducer with
`child.drip(state.child, action)?.map(ParentAction.child) ?? .none`.
Mapping preserves IDs. Prefix IDs for sibling instances in the same station.
Use `TestStation.pour` for a final assertion after finite effects drain.
Use a separate test station to inspect intermediate states.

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
input. An Equatable mismatch reports the expected and received actions in
`TestStationError.unexpectedAction` and leaves the response queued. For actions without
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

See the [1.x compatibility policy](API_STABILITY.md) for release checks.
