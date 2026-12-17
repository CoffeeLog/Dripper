import Dripper
import Foundation
import Observation

@MainActor
@Observable
final class SearchStore {
    typealias Fetch = @MainActor (String) async throws -> [String]

    private let refresh = RefreshTask()
    private let fetch: Fetch
    private(set) var results: [String] = []
    private(set) var failed = false
    var isSearching: Bool { refresh.isRunning }

    init(fetch: @escaping Fetch) {
        self.fetch = fetch
    }

    func search(_ query: String) async {
        guard !Task.isCancelled else { return }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        failed = false
        results = []
        guard !term.isEmpty else {
            stop()
            return
        }
        await refresh.run(policy: .replace) { [fetch] in
            try await fetch(term)
        } onSuccess: { [weak self] matches in
            self?.results = matches
        } onFailure: { [weak self] _ in
            self?.failed = true
        }
    }

    func stop() {
        refresh.cancel()
    }

    static func menu(_ query: String) async -> [String] {
        // Simulate a server that ignores cancellation and returns short queries last.
        await Task {
            try? await Task.sleep(for: .milliseconds(query.count == 1 ? 1200 : 200))
        }.value
        return ["Americano", "Caffè latte", "Cappuccino", "Cold brew", "Espresso",
                "Flat white", "Iced latte", "Mocha", "Vanilla latte"]
            .filter { $0.localizedCaseInsensitiveContains(query) }
    }
}
