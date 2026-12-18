import Dripper
import Testing
@testable import SearchDemo

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SearchStoreTests {
    @Test func clearingBeforeFetchPreventsDelivery() async throws {
        let store = SearchStore { _ in
            Issue.record("A cleared search reached the client")
            return []
        }
        let task = try #require(store.search("tea"))
        #expect(store.isSearching)
        #expect(store.search("") == nil)
        #expect(!store.isSearching)
        await task.value
        #expect(store.results.isEmpty)
        #expect(!store.failed)
    }

    @Test func leavingReleasesStoreWhileClientIgnoresCancellation() async throws {
        let pending = TestRequest<[String]>()
        var store: SearchStore? = SearchStore { _ in try await pending.fetch() }
        let isReleased = { [weak store] in store == nil }
        let task = try #require(store?.search("tea"))
        try await pending.waitUntilStarted(timeout: .seconds(5))
        store?.stop()
        store = nil
        #expect(isReleased())
        pending.finish(.success(["Tea"]))
        await task.value
        #expect(pending.wasCancelled)
    }

    @Test(arguments: ["co", "", " ", "leave"])
    func lateResponseIsIgnored(query: String) async throws {
        let pending = TestRequest<[String]>()
        let store = SearchStore { term in
            if term != "c" { return ["Cold brew"] }
            return try await pending.fetch()
        }
        let first = try #require(store.search("c"))
        #expect(store.isSearching)
        try await pending.waitUntilStarted(timeout: .seconds(5))
        if query == "leave" {
            store.stop()
        } else {
            await store.search(query)?.value
        }
        #expect(!store.isSearching)
        pending.finish(.success(["Cappuccino"]))
        await first.value
        #expect(pending.wasCancelled)
        #expect(store.results == (query == "co" ? ["Cold brew"] : []))
    }
}
