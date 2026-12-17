import Testing
@testable import SearchDemo

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SearchStoreTests {
    @Test(arguments: ["co", "", " ", "leave"])
    func lateResponseIsIgnored(query: String) async {
        let started = AsyncStream<Void>.makeStream()
        var pending: CheckedContinuation<[String], Never>?
        let store = SearchStore { term in
            if term != "c" { return ["Cold brew"] }
            return await withCheckedContinuation {
                pending = $0
                started.continuation.finish()
            }
        }
        let first = Task { await store.search("c") }
        for await _ in started.stream {}
        #expect(store.isSearching)
        if query == "leave" {
            store.stop()
        } else {
            await store.search(query)
        }
        #expect(!store.isSearching)
        pending?.resume(returning: ["Cappuccino"])
        await first.value
        #expect(store.results == (query == "co" ? ["Cold brew"] : []))
    }
}
