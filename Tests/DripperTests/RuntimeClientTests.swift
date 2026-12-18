import Dripper
import Foundation
import Testing

struct RuntimeClientTests {
    @Test func fixedTimeAndSharedSequence() {
        let now = Date(timeIntervalSince1970: 123.125)
        let ids = [UUID(), UUID()]
        let client = RuntimeClient.fixed(now: now, uuids: ids)
        let copy = client
        #expect(client.now() == now)
        #expect(client.nowMilliseconds() == 123125)
        #expect(client.makeUUID() == ids[0])
        #expect(copy.makeUUID() == ids[1])
        #expect(RuntimeClient.fixed(now: now, uuids: ids).makeUUID() == ids[0])
    }

    @Test func customRuntimeTruncatesFractionalMilliseconds() {
        let id = UUID()
        let client = RuntimeClient(now: { Date(timeIntervalSince1970: -1.0625) }, makeUUID: { id })
        #expect(client.nowMilliseconds() == -1062)
        #expect(client.makeUUID() == id)
    }

    @Test func advancingIsSharedOnlyWithinOneRuntime() {
        let now = Date(timeIntervalSince1970: 100)
        let clock = TestRuntime(now: now)
        let a = clock.client
        let b = clock.client
        let independent = RuntimeClient.fixed(now: now)
        clock.advance(by: 30.25)
        #expect(a.nowMilliseconds() == 130250)
        #expect(b.now() == a.now())
        #expect(independent.now() == now)
    }

    @Test func concurrentClientsConsumeEachIdentifierOnce() async {
        let ids = (0..<100).map { _ in UUID() }
        let clock = TestRuntime(now: Date(timeIntervalSince1970: 0), uuids: ids)
        let consumed = await withTaskGroup(of: UUID.self) { group in
            for _ in ids {
                group.addTask {
                    clock.advance(by: 1)
                    return clock.client.makeUUID()
                }
            }
            var result: Set<UUID> = []
            for await id in group { result.insert(id) }
            return result
        }
        #expect(consumed == Set(ids))
        #expect(clock.client.nowMilliseconds() == 100000)
    }

    @Test func fixedTimeKeepsLiveIdentifiers() {
        let date = Date(timeIntervalSince1970: 123)
        let runtime = RuntimeClient.fixedTime(date)
        #expect(runtime.now() == date)
        #expect(runtime.makeUUID() != runtime.makeUUID())
        #expect(runtime.nowMilliseconds() == 123_000)
    }
}
