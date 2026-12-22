import Foundation

/// Elenath's own memory, as Activity Monitor's Memory column shows it: the physical footprint (docs/ARCHITECTURE.md,
/// "Measuring search by meaning"). The quality bar keeps it under 400 MB with the embedding model loaded.
public enum MemoryFootprint {
    /// The footprint now, in bytes; nil where it can't be read (Linux).
    public static func current() -> UInt64? {
        #if canImport(Darwin)
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            return status == KERN_SUCCESS ? info.phys_footprint : nil
        #else
            return nil
        #endif
    }
}

/// The highest of a series of memory readings: what the benchmark's cost reports for indexing and for searching.
struct PeakMemory: Hashable, Sendable {
    /// Nil until a reading that isn't nil.
    private(set) var highest: UInt64?

    /// Keeps `reading` if it is the highest so far; a nil reading (memory that can't be read) changes nothing.
    mutating func record(_ reading: UInt64?) {
        guard let reading else { return }
        highest = max(highest ?? reading, reading)
    }

    /// Runs `work`, reading `read` before it, every `interval` while it runs (a task beside it, so a reading never
    /// waits for the work), and once more after it.
    static func measure<T>(
        every interval: Duration, reading read: @escaping @Sendable () -> UInt64?,
        during work: () async throws -> T
    ) async rethrows -> (result: T, highest: UInt64?) {
        let readings = Readings()
        await readings.record(read())
        let sampler = Task {
            while !Task.isCancelled {
                await readings.record(read())
                try? await Task.sleep(for: interval)
            }
        }
        let result: T
        do {
            result = try await work()
        } catch {
            sampler.cancel()
            await sampler.value
            throw error
        }
        sampler.cancel()
        await sampler.value
        await readings.record(read())
        return (result, await readings.peak.highest)
    }

    private actor Readings {
        var peak = PeakMemory()

        func record(_ reading: UInt64?) {
            peak.record(reading)
        }
    }
}
