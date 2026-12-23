#if canImport(NaturalLanguage)
    import Foundation
    import Testing

    @testable import ElenathCore

    /// The system's embedders, on the Mac (and the macOS runners): skipped where a model isn't there yet.
    @Suite("The system's embedders")
    struct SystemEmbedderTests {
        @Test("Models stay loaded while they are used, and are let go once idle (review C, 4 and 17)")
        func restAfterIdle() async throws {
            // Margins of seconds: the runners are busy, and a sleep there can take much longer than asked.
            let embedder = ContextualEmbedder(idleBeforeUnloading: .seconds(3))
            guard let model = await embedder.models().first(where: { $0.script == Script.latin }) else { return }
            _ = try await embedder.vectors(for: ["Torque turns a wheel."], as: .passage, with: model)
            #expect(await embedder.loadedScripts == [Script.latin])
            // Indexing is done: the models may rest, but not at once.
            await embedder.rest()
            #expect(await embedder.loadedScripts == [Script.latin])
            // Used again before the time is up: the wait starts over.
            try await Task.sleep(for: .seconds(2))
            _ = try await embedder.vectors(for: ["Momentum is conserved."], as: .passage, with: model)
            try await Task.sleep(for: .seconds(2))
            #expect(await embedder.loadedScripts == [Script.latin])
            // Then idle long enough.
            try await Task.sleep(for: .seconds(6))
            #expect(await embedder.loadedScripts.isEmpty)
        }

        @Test("Asking for the models again and again gives the same models")
        func modelsAreStable() async {
            let embedder = ContextualEmbedder()
            let first = await embedder.models()
            for _ in 0..<5 {
                #expect(await embedder.models() == first)
            }
        }
    }
#endif
