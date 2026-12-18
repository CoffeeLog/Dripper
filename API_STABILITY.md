# Dripper 1.x compatibility policy

## Frozen public interface

Dripper 1.0.0 preserves the public declarations from 0.5.0 in one
Dripper library. All groups below share the same 1.x source compatibility
commitment. This includes public initializers, nested types, subscripts,
protocol requirements, builder methods, enum cases and default arguments.
Internal symbols accessed through `@testable` are outside this commitment.

| Group | Public API | Decision |
| --- | --- | --- |
| Store utilities | RefreshTask and Policy, ProjectionTask, RuntimeClient | Adopt independently. Use run for async callers and start for synchronous entry points in 0.5.0 and later. |
| Action-driven features | Station, StationState, StationOf, Dripper, DripperOf, Drip, DripperBuilder, Effect, Pour | Keep both reducer initializers and builder composition. Use when explicit transitions help. |
| Storage and bindings | StateStorage, Station.state, dynamic members, both bind overloads | Preserve actor identity and writable access. Prefer action bindings for validated writes. |
| Testing | TestRuntime, TestRequest, TestRequestError, TestRequestTimeout, TestStation, TestStationError | Keep in the same product. Prefer bounded waits. Retain the no-argument overload for source compatibility. |

For 1.x, treat removals, new isolation or generic requirements, changes to
default policies and observable cancellation behavior as breaking. Review new
overloads for inference changes and new enum cases for exhaustive switches.
Deprecate with a documented replacement before removal in a major release.
This policy covers source packages. It makes no binary compatibility promise.
The minimums are Swift 6.0 tools, iOS 17 and macOS 14. Raising a minimum
requires a major release. Swift 5 language mode is tested with Swift 6 tools.

During the RC period, limit changes to fixes, tests and documentation.
Recheck the public interface against 0.5.0 and the behavior below after
each fix. Publish a new candidate for any change to a tagged candidate.

## Interface review against 0.5.0

- Keep both refresh entry points. Async callers await `run`. A synchronous
  callback can register work with `start` before the next event arrives.
  ProjectionTask coalesces invalidations instead of replacing requests.
- Keep the reducer closure and builder forms. The closure works for a single
  feature. The builder accepts reusable Dripper types. The aliases and builder
  methods are part of client source, even when rarely spelled out.
- Keep StateStorage and both bindings. A direct write and an action routed
  through validation have different observable behavior.
- Keep finite and stepwise tests separate. Prefer bounded TestRequest waits
  in examples. Existing callers can still use the no-argument overload.

## Adoption evidence

In the feature-flag store trial, moving synchronous state into Station
increased code and allocations. Prefer standalone utilities when they cover
the store’s needs. In the macOS trial, TestRequest replaced custom polling
and continuation storage.

See the [installation guide](README.md#installation) for the stable version
and the [consumer review](Benchmarks/Phase15.md) for usage and measurements.

## Phase 6L selection

Dripper 0.4.0 uses the implementation at `4411e51`. The baseline is 0.3.1.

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
- Refresh operations suppress CancellationError. Effect.run forwards it to an
  explicit error handler. Explicit cancellation actions should reset any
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
   Run `swift test --package-path Tests/Compatibility` to exercise Swift 5
   and 6 clients without testable imports. Build Counter for SwiftUI integration.
3. Resolve the candidate from a clean consumer. Verify the resolved commit,
   Swift 6 isolation and a Swift 5 language-mode app. Compare consumer failures
   with the previous version and investigate each new failure.
4. Run `python3 Scripts/check-release.py` on macOS with Xcode to verify
   the manifest and link the library for both minimum deployment targets.
   Record actual OS execution separately.

## 1.0 decision

The [1.0.0 release](https://github.com/CoffeeLog/Dripper/releases/tag/1.0.0)
made two exceptions to the original criteria below. The library linked for
both minimum OS versions. Execution on those versions and confirmation of
adoption in publicly shipped apps were skipped. The
[RC notes](RELEASE_CANDIDATE.md) record the earlier checks.

### Original criteria

Require two consecutive releases with no unexpected source or behavior breaks,
a released consumer outside the package repository using each adoption path,
and documented migration and cancellation behavior. Verify the candidate on
both minimum OS versions and record the compiler and runtime versions.
