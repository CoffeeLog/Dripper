# Dripper examples

Choose the example that matches the behavior you need. Run the commands
from the repository root with Swift 6 tools.

| Goal | Start here | What to check |
| --- | --- | --- |
| Send a SwiftUI button action | [Counter](Counter/Counter.xcodeproj) | Open the Xcode project and run the Counter scheme. Tap `+` to increment the count, then tap `Reset` to clear it. |
| Keep an observable store and handle competing requests | [SearchDemo](SearchDemo/Sources/SearchStore.swift) | A slower search cannot overwrite a newer result. |
| Test a sequence of actions and effects | [ReadingList](ReadingList/Sources/ReadingList.swift) | Only an accepted response changes the last update time. |

## SearchDemo

```sh
swift run --package-path Examples/SearchDemo SearchDemo
swift test --package-path Examples/SearchDemo
```

On macOS 14 or later, clear the field, enter `c`, then enter `co` within
a second. The first request is slower. The results should keep showing
only matches for `co`. Clear the field during another search to cancel it.

The [view](SearchDemo/Sources/SearchDemo.swift) calls `search` from
`onChange` and `stop` from `onDisappear`. The store captures the fetch
function and the query, so the client can finish after the store is gone.
The [tests](SearchDemo/Tests/SearchStoreTests.swift) use a controlled
response to verify that lifetime without relying on typing speed.

## ReadingList

```sh
swift test --package-path Examples/ReadingList
```

Read the [tests](ReadingList/Tests/ReadingListTests.swift) alongside the
reducer. The test factory supplies a fresh clock for each test. Production
uses the live clock by default.

- `loadsTitles` uses `pour` to check the final state after a finite effect.
- `timestampsTheAcceptedResponse` sends a reload, advances the clock by
  60 seconds while the request is pending, then receives the titles.
  The timestamp records when the reducer accepts the result.
- `cancellationResetsLoading` cancels a pending request and completes it
  with stale data. `finish()` waits for the effect to exit and fails if
  any response remains queued.

For a shared store, decide which event ends ownership before connecting
cancellation to a view. See [ownership and cancellation](../USAGE.md#ownership-and-cancellation).
