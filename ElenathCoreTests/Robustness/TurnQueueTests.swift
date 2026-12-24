import Testing

@testable import ElenathCore

@Suite(.timeLimit(.minutes(1)))
struct TurnQueueTests {
    private struct Failure: Error {}

    /// An actor whose calls take turns. It writes down in which order they came, and what happened in their turns.
    private actor Worker {
        private let turns = TurnQueue()
        private(set) var arrived: [Int] = []
        private(set) var events: [String] = []

        var waitingCount: Int { turns.waitingCount }

        /// Takes a turn, during which other calls can come.
        func call(_ number: Int) async {
            await call(number) { await Task.yield() }
        }

        func call(_ number: Int, work: @Sendable () async throws -> Void) async rethrows {
            arrived.append(number)
            await turns.begin()
            defer { turns.end() }
            events.append("\(number) begins")
            try await work()
            events.append("\(number) ends")
        }

        /// Hands its turn on once another call waits, and asks for the next one before that call can run.
        func callTwice() async {
            await turns.begin()
            events.append("first turn")
            await wait { $0.waitingCount == 1 }
            turns.end()
            await turns.begin()
            events.append("second turn")
            turns.end()
        }

        /// Returns once `condition` holds.
        func wait(until condition: @Sendable (isolated Worker) -> Bool) async {
            while !condition(self) {
                await Task.yield()
            }
        }
    }

    @Test func callsRunOneAfterAnotherInTheOrderTheyCame() async {
        let worker = Worker()
        let first = Task {
            await worker.call(0) { await worker.wait { $0.waitingCount == 9 } }
        }
        await worker.wait { !$0.events.isEmpty }
        await withTaskGroup(of: Void.self) { group in
            for number in 1..<10 {
                group.addTask { await worker.call(number) }
            }
        }
        await first.value
        let arrived = await worker.arrived
        #expect(Set(arrived) == Set(0..<10))
        #expect(await worker.events == arrived.flatMap { ["\($0) begins", "\($0) ends"] })
        #expect(await worker.waitingCount == 0)
    }

    /// The turn is never free on its way to the next call.
    @Test func aCallThatComesAsTheTurnIsHandedOnWaitsBehindTheOthers() async {
        let worker = Worker()
        let twice = Task { await worker.callTwice() }
        await worker.wait { !$0.events.isEmpty }
        await worker.call(1)
        await twice.value
        #expect(await worker.events == ["first turn", "1 begins", "1 ends", "second turn"])
    }

    /// The first call fails, and the second one's task is cancelled while it waits. The third still gets its turn.
    @Test func aCallThatFailsOrIsCancelledHandsItsTurnOn() async {
        let worker = Worker()
        let failing = Task {
            try await worker.call(1) {
                await worker.wait { $0.waitingCount == 2 }
                throw Failure()
            }
        }
        await worker.wait { !$0.events.isEmpty }
        let cancelled = Task { await worker.call(2) }
        await worker.wait { $0.waitingCount == 1 }
        cancelled.cancel()
        await worker.call(3)

        await #expect(throws: Failure.self) { try await failing.value }
        #expect(await worker.events == ["1 begins", "2 begins", "2 ends", "3 begins", "3 ends"])
        #expect(await worker.waitingCount == 0)
    }
}
