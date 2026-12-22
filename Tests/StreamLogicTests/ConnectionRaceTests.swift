import Synchronization
import Testing
@testable import StreamLogic

struct ConnectionRaceTests {
    private final class Calls: Sendable {
        private let numbers = Mutex<[Int]>([])
        var all: [Int] { numbers.withLock { $0.sorted() } }
        func add(_ number: Int) { numbers.withLock { $0.append(number) } }
    }

    @Test func takesTheAnswerThatGotThrough() async {
        let calls = Calls()
        let result = await ConnectionRace.first(rounds: [2, 2]) { number -> String? in
            calls.add(number)
            return number == 1 ? "link" : "bot"
        } isAccepted: { $0 != "bot" }
        #expect(result?.answer == "link")
        #expect(result?.tried == 2)
        #expect(calls.all == [0, 1])
    }

    @Test func triesTheNextRoundAfterBlockedAndFailedConnections() async {
        let result = await ConnectionRace.first(rounds: [2, 2]) { number -> String? in
            [0: "bot", 3: "link"][number]
        } isAccepted: { $0 != "bot" }
        #expect(result?.answer == "link")
        #expect(result?.tried == 4)
    }

    @Test func givesUpWhenEveryConnectionIsBlocked() async {
        let calls = Calls()
        let result = await ConnectionRace.first(rounds: [2, 2]) { number -> String? in
            calls.add(number)
            return "bot"
        } isAccepted: { $0 != "bot" }
        #expect(result == nil)
        #expect(calls.all == [0, 1, 2, 3])
    }

    @Test func doesNotWaitForASlowConnection() async {
        let clock = ContinuousClock()
        let start = clock.now
        let result = await ConnectionRace.first(rounds: [2]) { number -> String? in
            if number == 0 { try? await Task.sleep(for: .seconds(20)) }
            return number == 0 ? nil : "link"
        } isAccepted: { _ in true }
        #expect(result?.answer == "link")
        #expect(clock.now - start < .seconds(10))
    }

    @Test func startsNothingOnceCancelled() async {
        let calls = Calls()
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            let result = await ConnectionRace.first(rounds: [2]) { number -> String? in
                calls.add(number)
                return "link"
            } isAccepted: { _ in true }
            return result?.answer
        }
        task.cancel()
        #expect(await task.value == nil)
        #expect(calls.all.isEmpty)
    }

    @Test func namesProtocols() {
        #expect(ConnectionRace.name(of: "h3") == "HTTP/3")
        #expect(ConnectionRace.name(of: "h2") == "HTTP/2")
        #expect(ConnectionRace.name(of: nil) == "unknown connection")
        #expect(ConnectionRace.name(of: "quic") == "quic")
    }
}
