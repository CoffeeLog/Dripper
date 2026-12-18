# ☕ Dripper

[![Swift versions](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FCoffeeLog%2FDripper%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/CoffeeLog/Dripper)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FCoffeeLog%2FDripper%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/CoffeeLog/Dripper)

**Dripper** is a lightweight state management library for SwiftUI.
Send actions to a `Station`, update an `@Observable` model, and return an `Effect` for asynchronous work.

## Installation

Requires Swift 6, iOS 17+ or macOS 14+.

Add the package in Xcode or Swift Package Manager, then link the `Dripper` product.

```swift
.package(url: "https://github.com/CoffeeLog/Dripper.git", exact: "1.1.0")
```

## A simple counter

```swift
import Dripper
import SwiftUI

@MainActor @Observable
final class Counter {
    var count = 0
}

struct CounterView: View {
    enum Action { case increment }

    @State private var station = Station<Counter, Action>(initialState: Counter()) { state, action in
        switch action {
        case .increment:
            state.count += 1
        }
        return .none
    }

    var body: some View {
        Button("Count: \(station.count)") {
            station.pour(.increment)
        }
    }
}
```

Each tap sends `.increment`. SwiftUI observes the updated count.
Returning `.none` means the action has no further work to do.

[Choose between a store and a Station](USAGE.md#choosing-a-starting-point).
In an existing store, use [RefreshTask.run](USAGE.md#refreshing-an-observable-store) from async functions and [RefreshTask.start](Examples/SearchDemo) from synchronous callbacks.

[Usage guide](USAGE.md) · [Examples](Examples) · [Migration](MIGRATION.md) · [API policy](API_STABILITY.md) · [MIT license](LICENSE)
