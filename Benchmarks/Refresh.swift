import Dripper
import Foundation

@main struct RefreshBenchmark {
    @MainActor static func main() async {
        let refresh = RefreshTask()
        let count = 1_000
        for round in 0...7 {
            var delivered = 0
            let begin = ContinuousClock.now
            for index in 0..<count {
                await refresh.run(policy: .ignoreIfRunning) { index }
                    onSuccess: { value in
                        precondition(value == delivered)
                        delivered += 1
                    } onFailure: { fatalError(String(describing: $0)) }
            }
            let end = ContinuousClock.now
            precondition(delivered == count && !refresh.isRunning)

            var started = 0
            var results: [Int] = []
            var handles: [Task<Void, Never>] = []
            handles.reserveCapacity(count)
            let burst = ContinuousClock.now
            for index in 0..<count {
                let handle = refresh.start(policy: .replace) {
                    started += 1
                    return index
                } onSuccess: { results.append($0) }
                  onFailure: { fatalError(String(describing: $0)) }
                guard let handle else { fatalError("Replacement suppressed") }
                handles.append(handle)
            }
            for handle in handles { await handle.value }
            let drained = ContinuousClock.now
            precondition(started == 1 && results == [count - 1] && !refresh.isRunning)
            if round > 0 {
                print([milliseconds(end - begin), milliseconds(drained - burst)])
            }
        }
    }

    static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
    }
}
