import Foundation

/// How long to wait before a file that couldn't be read is read again: 2, 5, 15 and 30 seconds, and 30 from then on.
struct RetryDelays {
    /// The last one goes on for as long as it takes.
    var delays: [Duration] = [.seconds(2), .seconds(5), .seconds(15), .seconds(30)]
    private var usedCount = 0

    /// The next wait.
    mutating func next() -> Duration {
        let delay = delays[min(usedCount, delays.count - 1)]
        usedCount += 1
        return delay
    }

    /// The file could be read: the next wait is the first one again.
    mutating func startOver() {
        usedCount = 0
    }
}
