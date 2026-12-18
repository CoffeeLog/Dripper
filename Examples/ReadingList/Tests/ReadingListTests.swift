import Dripper
import Foundation
import Testing
@testable import ReadingList

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ReadingListTests {
    private let clock = TestRuntime(now: Date(timeIntervalSince1970: 100))

    private func makeStation(
        fetch: @escaping @Sendable () async throws -> [String]
    ) -> TestStation<ReadingList, ReadingList.Action> {
        let list = ReadingList(runtime: clock.client, fetch: fetch)
        return TestStation(initialState: list, reduce: ReadingList.reduce)
    }

    @Test func loadsTitles() async {
        let station = makeStation { ["Swift", "Observation"] }
        await station.pour(.reload) { list in
            #expect(list.titles == ["Swift", "Observation"])
            #expect(!list.isLoading)
            #expect(list.lastUpdated == clock.client.now())
        }
    }

    @Test func reportsFailure() async {
        enum Offline: Error { case unavailable }
        let station = makeStation { throw Offline.unavailable }
        await station.pour(.reload) { list in
            #expect(list.failed)
            #expect(!list.isLoading)
            #expect(list.lastUpdated == nil)
        }
    }

    @Test func clientCancellationResetsLoadingWithoutAnError() async {
        let station = makeStation { throw CancellationError() }
        await station.pour(.reload) { list in
            #expect(!list.isLoading)
            #expect(!list.failed)
        }
    }

    @Test func timestampsTheAcceptedResponse() async throws {
        let request = TestRequest<[String]>()
        let station = makeStation { try await request.fetch() }
        try station.send(.reload) { list in
            #expect(list.isLoading)
            #expect(list.lastUpdated == nil)
        }
        try await request.waitUntilStarted(timeout: .seconds(5))
        clock.advance(by: 60)
        request.finish(.success(["Swift"]))
        try await station.receive(.loaded(["Swift"])) { list in
            #expect(list.lastUpdated == Date(timeIntervalSince1970: 160))
            #expect(!list.isLoading)
        }
        try await station.finish()
    }

    @Test func cancellationResetsLoading() async throws {
        let request = TestRequest<[String]>()
        let station = makeStation { try await request.fetch() }
        try station.send(.reload)
        try await request.waitUntilStarted(timeout: .seconds(5))
        try station.send(.cancel) { list in
            #expect(!list.isLoading)
            #expect(list.titles.isEmpty)
            #expect(list.lastUpdated == nil)
        }
        request.finish(.success(["Stale"]))
        try await station.finish()
        #expect(request.wasCancelled)
    }
}
