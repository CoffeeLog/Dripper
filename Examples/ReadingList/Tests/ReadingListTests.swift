import Dripper
import Testing
@testable import ReadingList

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ReadingListTests {
    @Test func loadsTitles() async {
        let list = ReadingList { ["Swift", "Observation"] }
        let test = TestStation(initialState: list, reduce: ReadingList.reduce)
        await test.pour(.reload)
        #expect(list.titles == ["Swift", "Observation"])
        #expect(!list.isLoading)
    }

    @Test func reportsFailure() async {
        enum Offline: Error { case unavailable }
        let list = ReadingList { throw Offline.unavailable }
        let test = TestStation(initialState: list, reduce: ReadingList.reduce)
        await test.pour(.reload)
        #expect(list.failed)
        #expect(!list.isLoading)
    }

    @Test func clientCancellationResetsLoadingWithoutAnError() async {
        let list = ReadingList { throw CancellationError() }
        let test = TestStation(initialState: list, reduce: ReadingList.reduce)
        await test.pour(.reload)
        #expect(!list.isLoading)
        #expect(!list.failed)
    }

    @Test func cancellationResetsLoading() async throws {
        let request = TestRequest<[String]>()
        let list = ReadingList { try await request.fetch() }
        let station = Station(initialState: list, reduce: ReadingList.reduce)
        station.pour(.reload)
        try await request.waitUntilStarted(timeout: .seconds(5))
        #expect(list.isLoading)
        station.pour(.cancel)
        request.finish(.success(["Stale"]))
        #expect(!list.isLoading)
        #expect(list.titles.isEmpty)
    }
}
