# Dripper 1.0.0-rc.1 preparation

Draft only. The latest released version is 0.5.0. The checks below cover
the library at `206d251`, before any RC tag.

## Release notes draft

- The [1.x source compatibility policy](API_STABILITY.md) covers the public
  interface of 0.5.0. Existing clients keep their imports and call sites.
- `Effect.run` no longer logs an unhandled cancellation as a fault. Explicit
  error handlers still receive cancellation. Refresh callbacks keep their
  existing replacement and cancellation behavior.
- [SearchDemo](Examples/SearchDemo) shows how to register a search directly
  in a SwiftUI change handler with `RefreshTask.start`.

## Installation

To reproduce the pre-release check in a standalone SwiftPM app, select the
tested commit. Link the Dripper product to the app target.

```swift
.package(url: "https://github.com/CoffeeLog/Dripper.git",
         revision: "206d25128eb23b806d3a0e9021709483d9de2c89")
```

After publication, replace the revision argument with
`exact: "1.0.0-rc.1"`. Run `swift package resolve` and confirm that the
Dripper revision in `Package.resolved` matches the commit behind the tag.
Revert to `exact: "0.5.0"` and resolve again to exit the trial.

## Verification on 2026-12-18

Swift 6.4 on macOS 27.4. Each row compares the public interface with the
previous row using `swift package diagnose-api-breaking-changes`.

| Library | Source breaks | Shared regression tests |
| --- | --- | --- |
| 0.3.1 | Baseline | 27 passed |
| 0.4.0 | None detected | 27 passed |
| 0.5.0 | None detected | 27 passed |
| 206d251 | None detected | 27 passed |

The shared suite comes from 0.3.1. Before running it on all four versions,
we replaced testable imports with public imports and constructed a Station
in the concurrent action test instead of calling an internal StateStorage
initializer. The same assertions ran against each version.

Separate clean SwiftPM consumers resolved 0.5.0 and the revision above.
All four [compatibility tests](Tests/Compatibility) passed against each,
including duplicate suppression from a Swift 5 caller observed in Swift 6.
The candidate passed 46 tests in each of Debug and Release, two SearchDemo
tests and four ReadingList tests.

## Remaining checks

- Before publishing the RC, run the [release checks](API_STABILITY.md#before-each-release)
  on the final commit. After tagging, repeat the clean install by exact version.
- Before 1.0, run the library on iOS 17 and macOS 14. Both deployment targets
  linked successfully. The available iOS simulators run 27.0 and 27.1.
  Use a separate iOS 17 consumer because Togather requires iOS 26.
- Record the shipped app version and resolved Dripper revision for each
  adoption path. Togather's development branch and HTMLGraph's main branch
  pin 0.5.0 (`43813f1`). The public builds checked on the
  [App Store](https://apps.apple.com/kr/app/id6756234536) (1.0.9) and
  [Sparkle feed](https://swiftyjunnos.github.io/htmlgraph/appcast.xml)
  (0.1.13) both predate adoption.
