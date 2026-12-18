# Migrating to Dripper

Keep the Dripper product and import. Swift 6 tools are required. A client
target can use Swift 5 language mode with that toolchain.

## From 0.5.0 to the 1.0 candidate

No public call sites need to change. An unhandled `CancellationError` from
`Effect.run` no longer logs a fault. An explicit `catch` still receives it.
Use the [candidate installation guide](RELEASE_CANDIDATE.md#installation)
to test a specific revision before changing a production dependency.

## From 0.4.0

Set the package requirement to `exact: "0.5.0"` and resolve dependencies.
Existing async calls to `run` need no changes. If a synchronous callback
creates a task solely to call `run`, use [start](USAGE.md#starting-from-a-synchronous-callback)
to register the request before returning. Keep any separate cancellation
or cleanup logic that belongs to the caller.

Use `refresh.cancel()` to invalidate callbacks immediately. Cancelling the
returned task only requests cooperative cancellation. If you mirror loading
state, clear it explicitly when cancelling the refresh.

## From 0.3.0 or 0.3.1

Update the package requirement to `exact: "0.5.0"` and resolve dependencies.
Existing calls can stay in place. Make the following changes independently.

### Bound test waits

Change the test to `async throws` and replace `await request.waitUntilStarted()`
with the throwing overload. Use one request per fetch.

```swift
import Dripper

@MainActor
func loadOnce() async throws -> Int {
    let request = TestRequest<Int>()
    let caller = Task { try await request.fetch() }
    try await request.waitUntilStarted(timeout: .seconds(5))
    request.finish(.success(42))
    return try await caller.value
}
```

The deadline covers the start of the fetch only. A timeout or cancellation
ends that wait. It leaves the fetch alone. Only call `finish` after confirming
the fetch started, exactly once, even when testing cancellation. Await the
caller before inspecting `wasCancelled`.

Keep `TestStation.pour` for finite effects when only the final state matters.
For intermediate assertions, create a fresh TestStation, use `send` for input,
`receive` for each emitted action, then `finish`. An unexpected action stays
queued. A canceled operation holding a continuation can still prevent completion.
See the [step test](Tests/Compatibility/Tests/ClientTests.swift).

### Read and write observable state

For class models, change a read such as `station.count` to
`station.observableState().count` to avoid creating storage on that path.
The returned object is the live model. Keep mutations in the reducer when
validation or effects matter. Dynamic members and both bindings still work.

- `station.bind(\.count)` assigns the new value directly.
- `station.bind(\.count, pour: { .setCount($0) })` sends an action. The reducer
  must implement the assignment. An increment action would add the value instead.

### Check cancellation at the feature boundary

Keep one RefreshTask per independent operation. Use `.replace` for a new query
and `.ignoreIfRunning` to suppress a duplicate. Cancel explicitly on sign-out.
Canceling the caller alone leaves store-owned work running. An operation can
still finish after replacement, so publish results in the callbacks and avoid
side effects inside the operation that would outlive the session.

For Station, scope refresh IDs to each feature. Mapping a child effect keeps
its ID. Reset loading state in the cancel action before returning
`.cancel(id:)`. A thrown CancellationError triggers no failure action.
If a synchronous caller wraps an async refresh in a Task, also guard against
a queued wrapper starting after cancellation.

## From 0.2.1

First migrate the 0.3 main-actor boundary. Then apply the steps above.
Keep the model observable and Sendable. Move synchronous reducer callers onto
the main actor. From async code outside that actor, await the actor hop.

```swift
import Dripper
import Observation

@MainActor @Observable
final class Counter {
    var count = 0
}

@MainActor
func increment(_ station: Station<Counter, Int>) {
    station.pour(1)
}

@MainActor
func currentCount(_ storage: StateStorage<Counter, Int>) -> Int {
    storage.count
}
```

The StateStorage dynamic-member subscript now accepts
`ReferenceWritableKeyPath<State, Member>` without the previous `& Sendable`
constraint. The API checker reports this once for the subscript and once
for each accessor. Recompile any wrappers that store its exact signature. Prefer
ordinary member access as in `currentCount` and keep the access on the main actor.
The [builder client](Tests/Compatibility/Sources/Client.swift) shows the
existing result-builder form with an isolated model.

## Verify the upgrade

Run your existing tests before and after resolution. Exercise replacement,
sign-out during a request, a late response, and both binding routes where used.
From this repository, run `swift test --package-path Tests/Compatibility`
to compile a Swift 5 client and execute Swift 6 tests through public imports.
