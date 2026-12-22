import Foundation
import Testing

@testable import ElenathCore

@Suite("What an embedder costs")
struct BenchmarkCostTests {
    @Test("The highest reading is kept, and a reading that can't be made changes nothing")
    func peak() {
        var peak = PeakMemory()
        #expect(peak.highest == nil)
        peak.record(nil)
        #expect(peak.highest == nil)
        peak.record(300)
        peak.record(100)
        peak.record(nil)
        #expect(peak.highest == 300)
        peak.record(500)
        #expect(peak.highest == 500)
    }

    @Test("Memory is read before the work, while it runs and after it")
    func measure() async throws {
        // Before: a reading the work lowers at once is still counted.
        let meter = Meter(700)
        let before = await PeakMemory.measure(every: .milliseconds(1), reading: { meter.value }) {
            meter.set(100)
            return "before"
        }
        #expect(before.result == "before")
        #expect(before.highest == 700)
        // While: a high reading in the middle of the work, which the task beside it sees.
        meter.set(150)
        let during = try await PeakMemory.measure(every: .milliseconds(1), reading: { meter.value }) {
            meter.set(900)
            let seen = meter.reads
            while meter.reads < seen + 2 {
                try await Task.sleep(for: .milliseconds(1))
            }
            meter.set(200)
        }
        _ = during.result
        #expect(during.highest == 900)
        // After: what the work leaves at its very end.
        let after = await PeakMemory.measure(every: .seconds(60), reading: { meter.value }) {
            meter.set(800)
        }
        _ = after.result
        #expect(after.highest == 800)
        // Where memory can't be read, nothing.
        let none = await PeakMemory.measure(every: .milliseconds(1), reading: { nil }) { 1 }
        #expect(none.result == 1)
        #expect(none.highest == nil)
    }

    @Test("Work that fails stops the readings and passes its error on")
    func failing() async throws {
        struct Broken: Error {}
        let meter = Meter(100)
        await #expect(throws: Broken.self) {
            _ = try await PeakMemory.measure(every: .milliseconds(1), reading: { meter.value }) {
                let seen = meter.reads
                while meter.reads < seen + 2 {
                    try await Task.sleep(for: .milliseconds(1))
                }
                throw Broken()
            }
        }
        let reads = meter.reads
        try await Task.sleep(for: .milliseconds(50))
        #expect(meter.reads == reads)
    }

    @Test("Elenath's memory can be read on a Mac, and not elsewhere")
    func footprint() {
        #if canImport(Darwin)
            #expect((MemoryFootprint.current() ?? 0) > 1_048_576)
        #else
            #expect(MemoryFootprint.current() == nil)
        #endif
    }

    @Test("A thousand passages are timed, cut from the notes' paragraphs at about the chunker's usual length")
    func passages() {
        let passages = RetrievalBenchmark.timingPassages()
        #expect(passages.count == RetrievalBenchmark.timedPassages)
        #expect(RetrievalBenchmark.timingPassages() == passages)
        let distinct = Set(passages)
        #expect(distinct.count >= 10)
        let lengths = distinct.map(\.utf16.count)
        #expect(lengths.allSatisfy { $0 <= Chunker.maximumCharacters })
        #expect(lengths.reduce(0, +) / lengths.count >= Chunker.targetCharacters * 3 / 4)
        // Without the notes' headings and tags.
        for passage in distinct {
            #expect(!passage.split(separator: "\n").contains { $0.hasPrefix("#") }, "\(passage.prefix(80))")
        }
    }
}

/// A memory reading the test sets, counting how often it is read.
private final class Meter: @unchecked Sendable {
    private let lock = NSLock()
    private var current: UInt64
    private var count = 0

    init(_ value: UInt64) {
        current = value
    }

    var value: UInt64 {
        lock.withLock {
            count += 1
            return current
        }
    }

    var reads: Int {
        lock.withLock { count }
    }

    func set(_ value: UInt64) {
        lock.withLock { current = value }
    }
}
