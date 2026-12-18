import Dripper
import Testing

private enum LoadError: Error { case offline }

@MainActor
@Test(.timeLimit(.minutes(1)), arguments: [false, true])
func refreshBurstAfterSessionChange(signOut: Bool) async throws {
    let refresh = RefreshTask()
    let requests = (0..<32).map { _ in TestRequest<Int>() }
    var callers: [Task<Void, Never>] = []
    var published: [Int] = []

    for request in requests {
        callers.append(Task {
            await refresh.run(policy: .replace, operation: request.fetch) {
                published.append($0)
            } onFailure: { _ in
                Issue.record("A superseded request published its failure")
            }
        })
        try await request.waitUntilStarted(timeout: .seconds(5))
    }

    if signOut { refresh.cancel() }
    // An old completion must not clear the current request. The rest arrive
    // after the latest response, when the UI may already show new data.
    requests[0].finish(.failure(LoadError.offline))
    await callers[0].value
    #expect(refresh.isRunning == !signOut)
    let latest = requests.count - 1
    requests[latest].finish(.success(latest))
    await callers[latest].value
    for index in (1..<latest).reversed() {
        requests[index].finish(index.isMultiple(of: 2) ? .success(index) : .failure(LoadError.offline))
        await callers[index].value
    }

    #expect(!refresh.isRunning)
    #expect(published == (signOut ? [] : [latest]))
    #expect(requests.dropLast().allSatisfy { $0.wasCancelled })
    #expect(requests[latest].wasCancelled == signOut)
}
