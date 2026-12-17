import Dripper
import Testing
@testable import SearchDemo

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SearchStoreTests {
    @Test(arguments: ["co", "", " ", "leave"])
    func lateResponseIsIgnored(query: String) async throws {
        let pending = TestRequest<[String]>()
        let store = SearchStore { term in
            if term != "c" { return ["Cold brew"] }
            return try await pending.fetch()
        }
        let first = Task { await store.search("c") }
        try await pending.waitUntilStarted(timeout: .seconds(5))
        #expect(store.isSearching)
        if query == "leave" {
            store.stop()
        } else {
            await store.search(query)
        }
        #expect(!store.isSearching)
        pending.finish(.success(["Cappuccino"]))
        await first.value
        #expect(pending.wasCancelled)
        #expect(store.results == (query == "co" ? ["Cold brew"] : []))
    }
}
