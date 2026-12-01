import Foundation
import Testing

@testable import ElenathCore

@Suite("The retrieval benchmark")
struct RetrievalBenchmarkTests {
    @Test("Every question's answer is in the demo library, and the run scores every question")
    func run() async throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let score = try await RetrievalBenchmark.run(
            embedder: HashingEmbedder(), extractor: nil, in: folder.child("Benchmark"),
            now: Date(timeIntervalSince1970: 1_794_321_000))
        #expect(score.asked == RetrievalBenchmark.questions.count)
        #expect(score.found + score.missed.count == score.asked)
        #expect(Set(score.missed).isSubset(of: RetrievalBenchmark.questions.map(\.text)))
        // The questions avoid the words of what they should find, so the hashing embedder finds few or none; the
        // real embedders are measured by the crash check on a Mac, and on the user's Mac by the diagnostics.

        // Each expected title names a note or file the demo has: in the sealed space for the questions asked
        // there, in a space that mixes for the others.
        let root = folder.child("Benchmark/Library")
        var mixed: Set<String> = []
        var sealed: Set<String> = []
        let enumerator = FileManager.default.enumerator(atPath: root.path)
        while let path = enumerator?.nextObject() as? String {
            guard !path.hasPrefix("Inbox"), !path.hasPrefix("Calendar") else { continue }
            let name = (path as NSString).lastPathComponent
            let title = name.hasSuffix(".md") ? String(name.dropLast(3)) : name
            if path.hasPrefix("Red Cross") {
                sealed.insert(title)
            } else {
                mixed.insert(title)
            }
        }
        for question in RetrievalBenchmark.questions {
            #expect((question.insideSealed ? sealed : mixed).contains(question.expected), "\(question.expected)")
        }
        #expect(RetrievalBenchmark.questions.contains { $0.insideSealed })
    }

    @Test("A sweep scores each rule on one indexed copy; the minimum alone lets noise through, the default doesn't")
    func sweep() async throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let rules = [Retrieval.MeaningSettings(relevance: .anyAboveMinimum), Retrieval.defaultSettings]
        let scores = try await RetrievalBenchmark.sweep(
            settings: rules, embedder: HashingEmbedder(bias: 1.5), extractor: nil, in: folder.child("Sweep"),
            now: Date(timeIntervalSince1970: 1_794_321_000))
        #expect(scores.map(\.settings) == rules)
        let (open, cut) = (scores[0].score, scores[1].score)
        #expect(open.noise > 0)
        #expect(open.smallNoise > 0)
        #expect(cut.noise == 0)
        #expect(cut.smallNoise == 0)
    }

    @Test("The filler notes are many, made the same way every time, and about none of the questions")
    func fillers() {
        let fillers = RetrievalBenchmark.fillerNotes()
        #expect(fillers.count == RetrievalBenchmark.fillerCount)
        #expect(Set(fillers.map(\.title)).count == fillers.count)
        #expect(RetrievalBenchmark.fillerNotes().map(\.text) == fillers.map(\.text))
        let words = ["volcano", "rome", "roman", "chess", "glacier", "pyramid", "spin", "inertia", "matrix", "star"]
        let unrelated = Set(RetrievalBenchmark.unrelatedQuestions.flatMap(HashingEmbedder.words(in:)))
        for (_, text) in fillers {
            #expect(!words.contains { text.lowercased().contains($0) }, "\(text)")
            #expect(Set(HashingEmbedder.words(in: text)).isDisjoint(with: unrelated), "\(text)")
        }
    }

    @Test("A model that arrives after the first pass is used by the next one; until then its passages wait for it")
    func lateModel() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.space("Uni")
        try fixture.write("Angular momentum is conserved.\n", to: "Uni/Lecture 8.md")
        try fixture.write("Torque turns a wheel.\n", to: "Uni/Lecture 7.md")
        let embedder = LateEmbedder()
        let indexer = fixture.indexer()
        await indexer.setEmbedder(embedder)
        await indexer.refreshAll()
        #expect(await indexer.embedAll() == 0)
        #expect(await indexer.backlog() == IndexBacklog(passagesWithoutModel: 2))
        embedder.arrive()
        #expect(await indexer.backlog() == IndexBacklog(passagesWaiting: 2))
        #expect(await indexer.embedAll() == 2)
        #expect(await indexer.backlog() == IndexBacklog())
    }

    @Test("The backlog counts the files and passages still to do, and empties as they are done")
    func backlog() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.space("Uni")
        try fixture.write(FakeTextExtractor.pdf("The moment of inertia of a hoop"), to: "Uni/Torque.pdf")
        try fixture.write("Angular momentum is conserved.\n", to: "Uni/Lecture 8.md")
        let indexer = fixture.indexer()
        await indexer.setEmbedder(HashingEmbedder())
        await indexer.refreshAll()
        #expect(await indexer.backlog() == IndexBacklog(filesWaiting: 1, passagesWaiting: 1))
        await indexer.setTextExtractor(FakeTextExtractor())
        await indexer.readAllFiles()
        #expect(await indexer.backlog() == IndexBacklog(filesWaiting: 0, passagesWaiting: 2, filesRead: 1))
        await indexer.embedAll()
        #expect(await indexer.backlog() == IndexBacklog(filesRead: 1))
    }
}

/// An embedder whose model isn't on the Mac until `arrive()`, as when macOS delivers it after launch.
private final class LateEmbedder: Embedder, @unchecked Sendable {
    private let lock = NSLock()
    private var hasArrived = false
    private let inner = HashingEmbedder()

    func arrive() {
        lock.withLock { hasArrived = true }
    }

    func models() async -> [EmbeddingModel] {
        lock.withLock { hasArrived } ? await inner.models() : []
    }

    func vectors(for texts: [String], with model: EmbeddingModel) async throws -> [[Float]?] {
        try await inner.vectors(for: texts, with: model)
    }
}
