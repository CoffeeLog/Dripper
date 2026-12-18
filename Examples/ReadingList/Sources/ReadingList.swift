import Dripper
import Foundation
import Observation

@MainActor @Observable
final class ReadingList {
    enum Action: Equatable, Sendable {
        case reload, cancel, loaded([String]), failed
    }

    private(set) var titles: [String] = []
    private(set) var lastUpdated: Date?
    private(set) var isLoading = false
    private(set) var failed = false

    private let runtime: RuntimeClient
    @ObservationIgnored private let fetch: @Sendable () async throws -> [String]

    init(runtime: RuntimeClient = .live, fetch: @escaping @Sendable () async throws -> [String]) {
        self.runtime = runtime
        self.fetch = fetch
    }

    static func reduce(_ state: ReadingList, _ action: Action) -> Effect<Action> {
        switch action {
        case .reload:
            state.isLoading = true
            state.failed = false
            return .refresh(id: "titles") { [fetch = state.fetch] in
                do { return .loaded(try await fetch()) }
                catch is CancellationError { return .cancel }
            } catch: { _ in .failed }
        case .cancel:
            state.isLoading = false
            return .cancel(id: "titles")
        case .loaded(let titles):
            state.isLoading = false
            state.titles = titles
            state.lastUpdated = state.runtime.now()
        case .failed:
            state.isLoading = false
            state.failed = true
        }
        return .none
    }
}
