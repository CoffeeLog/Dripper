# Preparing for Dripper 1.0

## Phase 6L selection

The local candidate uses the implementation at `4411e51`. No tag has been
published for this selection. The baseline is 0.3.1.

- Keep `RuntimeClient` and `TestRuntime` unchanged. They let a store inject time
  and identifiers independently of its state management strategy.
- Keep `Station`, `StateStorage`, bindings and effects. Include direct model
  access and lazy storage. Direct reads and synchronous reductions avoid
  creating an actor. Reading `state`, using dynamic members or binding values,
  and starting work materialize the same actor. The [counter benchmark](Benchmarks/README.md)
  measured 176 bytes per model and station before storage access and 336 after,
  compared with 320 for both paths in 6E. Prefer a direct model read for
  frequently observed properties. Existing bindings remain supported.
- Include the independently cancellable `TestRequest` deadline and stepwise
  `TestStation` assertions. The examples use bounded waits. Step tests cover
  queued emissions, cancellation and unconsumed work. Keep `pour` for
  finite effects and use a separate instance for stepping.
- Defer `ValueStation` (`d77036b`) and `WriteStatus` (`5a69c6a`). They were
  experiments after 0.3.1. A separate observable value added allocations to
  existing observable stores. The write enum fit independent row operations,
  but the three additional Togather stores needed 13 more implementation lines
  in aggregate. Keep those experiments on their branches. Revisit them when
  another consumer demonstrates a repeated use case that simplifies its code.

## Behavior consumers rely on

- Store-owned RefreshTask requests survive caller cancellation. Replacement
  invalidates old results immediately. Duplicate suppression never queues work.
- Station reduces on the main actor before returning. Direct bindings write
  immediately. Action bindings enter the reducer. A refresh ID is local to a
  station, and Effect.map preserves it. Use distinct IDs for sibling features.
- CancellationError is silent. Explicit cancellation actions should reset any
  loading state owned by the feature. Keep mutations out of async operations.
- TestRequest start timeouts and waiter cancellation affect only that wait.
  The test still owns completion of any fetch that starts.
- TestStation.pour drains finite effects in order. In step tests, receive
  applies one queued response and finish checks for leftover work.
- ProjectionTask coalesces pending deliveries per instance. Its cancellation
  does not undo work already started by a destination.

## Before each release

1. Run `swift package diagnose-api-breaking-changes <previous-tag>` and review
   source breaks. Include a migration example for every intentional break.
2. Run `swift test` and `swift test -c release`. Test the independent SearchDemo
   and ReadingList packages with `swift test --package-path Examples/<name>`.
   Build Counter to cover the original result builder and bindings.
3. Resolve the candidate from a clean consumer. Verify the resolved commit,
   Swift 6 isolation and a Swift 5 language-mode app. Compare consumer failures
   with the previous version and investigate each new failure.
4. Check iOS 17 and macOS 14 deployment targets, the single Dripper product
   and zero external runtime dependencies. Document any change to these limits.

## 1.0 decision

Require two consecutive releases with no unexpected source or behavior breaks,
a released consumer outside the package repository using each adoption path,
and documented migration and cancellation behavior. Review the public
StateStorage actor, direct writable bindings and test helpers before freezing
their signatures. Track compiler and minimum-OS coverage separately from
tests on the latest runtime. A green unit suite alone does not establish 1.0.
