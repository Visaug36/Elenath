import Foundation

extension RetrievalBenchmark {
    /// What the embedder cost on this Mac while a report was made (docs/ARCHITECTURE.md, "Measuring search by
    /// meaning"): the time to make vectors for `timedPassages` passages, and Elenath's memory before and while it
    /// indexed, and while it searched.
    public struct Cost: Hashable, Sendable {
        /// For `timedPassages` passages, a batch of `Indexer.embeddingBatch` at a time, after one batch that loads
        /// the model.
        public var embeddingTime: Duration
        /// In bytes, when the library's passages started getting their vectors; nil where memory can't be read.
        public var memoryBefore: UInt64?
        /// The most while the library's passages got their vectors and the timed passages were made.
        public var memoryIndexing: UInt64?
        /// The most while the questions were asked.
        public var memorySearching: UInt64?

        public init(
            embeddingTime: Duration, memoryBefore: UInt64? = nil, memoryIndexing: UInt64? = nil,
            memorySearching: UInt64? = nil
        ) {
            self.embeddingTime = embeddingTime
            self.memoryBefore = memoryBefore
            self.memoryIndexing = memoryIndexing
            self.memorySearching = memorySearching
        }
    }

    /// How many passages are timed.
    public static let timedPassages = 1_000
    /// How often memory is read while the work runs.
    static let memoryInterval: Duration = .milliseconds(10)

    /// The passages that are timed: the benchmark's notes' paragraphs, without their headings and tags, cut by the
    /// chunker into passages of its usual length and repeated to `timedPassages`. The notes have a heading every
    /// sentence or two, so their own chunks are much shorter than a real library's, and the time to make a vector
    /// grows with the passage.
    static func timingPassages() -> [String] {
        let paragraphs = notes.map { note in
            note.body.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.hasPrefix("#") }
                .joined(separator: "\n")
        }
        let passages = Chunker.chunks(ofNote: paragraphs.joined(separator: "\n\n")).map(\.embeddingText)
        guard !passages.isEmpty else { return [] }
        return (0..<timedPassages).map { passages[$0 % passages.count] }
    }

    /// The time `embedder` takes to make vectors for `timingPassages()` with `model`, a batch of
    /// `Indexer.embeddingBatch` at a time, after one batch that isn't timed: it loads the model, which the indexer
    /// lets rest when it is done.
    static func timeEmbedding(with embedder: any Embedder, model: EmbeddingModel) async throws -> Duration {
        let passages = timingPassages()
        let batch = Indexer.embeddingBatch
        _ = try await embedder.vectors(for: Array(passages.prefix(batch)), as: .passage, with: model)
        let clock = ContinuousClock()
        let start = clock.now
        for first in stride(from: 0, to: passages.count, by: batch) {
            try Task.checkCancellation()
            _ = try await embedder.vectors(
                for: Array(passages[first..<min(first + batch, passages.count)]), as: .passage, with: model)
        }
        return clock.now - start
    }
}
