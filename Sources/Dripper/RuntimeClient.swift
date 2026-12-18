import Foundation
import os

/// Inject wall time and identifiers without changing process-wide defaults.
public struct RuntimeClient: Sendable {
    public let now: @Sendable () -> Date
    public let makeUUID: @Sendable () -> UUID

    public init(now: @escaping @Sendable () -> Date, makeUUID: @escaping @Sendable () -> UUID) {
        self.now = now
        self.makeUUID = makeUUID
    }

    public static let live = Self(now: { Date() }, makeUUID: { UUID() })

    /// Freeze only the clock. Each identifier still comes from the live UUID generator.
    public static func fixedTime(_ date: Date) -> Self {
        Self(now: { date }, makeUUID: live.makeUUID)
    }

    /// Unix milliseconds, truncating fractional milliseconds toward zero.
    public func nowMilliseconds() -> Int {
        Int(now().timeIntervalSince1970 * 1_000)
    }

    /// Copies share one UUID sequence. Requesting an unsupplied UUID is a test error.
    public static func fixed(now: Date, uuids: [UUID] = []) -> Self {
        TestRuntime(now: now, uuids: uuids).client
    }
}

/// A test-controlled wall clock. Advancing time affects every client from this instance,
/// but does not drive timers or resume sleeping tasks.
public final class TestRuntime: Sendable {
    private let instant: OSAllocatedUnfairLock<Date>
    private let identifiers: OSAllocatedUnfairLock<ArraySlice<UUID>>

    public init(now: Date, uuids: [UUID] = []) {
        instant = OSAllocatedUnfairLock(initialState: now)
        identifiers = OSAllocatedUnfairLock(initialState: uuids[...])
    }

    public func advance(by interval: TimeInterval) {
        instant.withLock { $0.addTimeInterval(interval) }
    }

    public var client: RuntimeClient {
        RuntimeClient(
            now: { [instant] in instant.withLock { $0 } },
            makeUUID: { [identifiers] in
                identifiers.withLock {
                    precondition(!$0.isEmpty, "Fixed runtime UUID sequence exhausted")
                    return $0.removeFirst()
                }
            }
        )
    }
}
