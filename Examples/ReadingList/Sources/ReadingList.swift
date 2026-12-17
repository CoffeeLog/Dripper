import Dripper
import Observation

@MainActor @Observable
final class ReadingList {
    enum Action: Sendable {
        case reload, cancel, loaded([String]), failed
    }

    private(set) var titles: [String] = []
    private(set) var isLoading = false
    private(set) var failed = false

    @ObservationIgnored private let fetch: @Sendable () async throws -> [String]

    init(fetch: @escaping @Sendable () async throws -> [String]) {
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
        case .failed:
            state.isLoading = false
            state.failed = true
        }
        return .none
    }
}
