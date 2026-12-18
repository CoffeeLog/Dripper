import Dripper
import Testing

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RefreshStartTests {
    @Test func cancellingHandleBeforeExecutionClearsRunningState() async throws {
        let refresh = RefreshTask()
        var finished = 0
        let task = refresh.start(policy: .replace) {
            Issue.record("Cancelled operation started")
        } onSuccess: { _ in Issue.record("Unexpected success") }
          onFailure: { _ in Issue.record("Unexpected failure") }
          onFinish: { finished += 1 }
        #expect(refresh.isRunning)
        let handle = try #require(task)
        handle.cancel()
        await handle.value
        #expect(!refresh.isRunning)
        #expect(finished == 1)
    }

    @Test func replacementInFinishSuppressesOldDelivery() async {
        let refresh = RefreshTask()
        var values: [Int] = []
        var next: Task<Void, Never>?
        let first = refresh.start(policy: .replace) { 1 } onSuccess: {
            values.append($0)
        } onFailure: { _ in Issue.record("Unexpected failure") }
          onFinish: {
            next = refresh.start(policy: .replace) { 2 } onSuccess: {
                values.append($0)
            } onFailure: { _ in Issue.record("Unexpected failure") }
        }
        await first?.value
        await next?.value
        #expect(values == [2])
    }

    @Test func sameTurnBurstPublishesOnlyLastRequest() async {
        let refresh = RefreshTask()
        var handles: [Task<Void, Never>] = []
        var started: [Int] = []
        var values: [Int] = []
        var finishes = 0
        for i in 0..<1000 {
            let handle = refresh.start(policy: .replace) {
                started.append(i)
                return i
            } onSuccess: {
                values.append($0)
            } onFailure: { _ in Issue.record("Unexpected failure") }
              onFinish: { finishes += 1 }
            if let handle { handles.append(handle) }
        }
        #expect(handles.count == 1000)
        #expect(started.isEmpty)
        for handle in handles { await handle.value }
        #expect(started == [999])
        #expect(values == [999])
        #expect(finishes == 1)
        #expect(!refresh.isRunning)
    }

    @Test func concurrentDuplicatesCannotDisplaceAnActiveRequest() async throws {
        let refresh = RefreshTask()
        let request = TestRequest<Int>()
        var value: Int?
        let first = refresh.start(policy: .replace, operation: request.fetch) {
            value = $0
        } onFailure: { _ in Issue.record("Unexpected failure") }
        try await request.waitUntilStarted(timeout: .seconds(5))
        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<128 {
                group.addTask {
                    let duplicate = await refresh.start(policy: .ignoreIfRunning) { 0 }
                        onSuccess: { _ in Issue.record("Duplicate success") }
                        onFailure: { _ in Issue.record("Duplicate failure") }
                        onFinish: { Issue.record("Duplicate finish") }
                    return duplicate == nil
                }
            }
            for await skipped in group { #expect(skipped) }
        }
        request.finish(.success(7))
        await first?.value
        #expect(value == 7)
        #expect(!request.wasCancelled)
    }

    @Test func cancelBeforeStartInvalidatesEveryCallback() async {
        let refresh = RefreshTask()
        let handle = refresh.start(policy: .replace) {
            Issue.record("Operation started after cancellation")
        } onSuccess: { _ in Issue.record("Unexpected success") }
          onFailure: { _ in Issue.record("Unexpected failure") }
          onFinish: { Issue.record("Unexpected finish") }
        refresh.cancel()
        #expect(!refresh.isRunning)
        await handle?.value
    }

    @Test func completedHandlesReleaseCapturedOwners() async throws {
        @MainActor final class Owner {
            let refresh = RefreshTask()
            var value = 0
        }
        for i in 0..<100 {
            let request = TestRequest<Int>()
            var owner: Owner? = Owner()
            let isReleased = { [weak owner] in owner == nil }
            let handle = owner?.refresh.start(policy: .replace, operation: request.fetch) { [owner] in
                owner?.value = $0
            } onFailure: { _ in Issue.record("Unexpected failure") }
            try await request.waitUntilStarted(timeout: .seconds(5))
            if i.isMultiple(of: 2) { owner?.refresh.cancel() }
            owner = nil
            request.finish(.success(i))
            await handle?.value
            #expect(isReleased())
        }
    }
}
