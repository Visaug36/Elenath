#if canImport(NaturalLanguage)
    import Foundation
    import NaturalLanguage

    /// Apple's sentence embeddings (`NLEmbedding.sentenceEmbedding`), trained so that sentences meaning alike lie
    /// close, one model per language. Text in the Latin script is read with the English model, the language the
    /// library is written in. The other option beside `ContextualEmbedder`, whose mean-pooled token vectors are
    /// not trained for this; `RetrievalBenchmark.sweep` measures both on the Mac and the better one is used.
    public actor SentenceEmbedder: Embedder {
        private var embedding: NLEmbedding?

        public init() {}

        public func models() async -> [EmbeddingModel] {
            guard let embedding = englishEmbedding() else { return [] }
            return [
                EmbeddingModel(
                    stamp: EmbedderStamp(identifier: "nl-sentence-en", revision: embedding.revision),
                    script: Script.latin, dimension: embedding.dimension)
            ]
        }

        /// Questions and passages alike: the model has no prefixes.
        public func vectors(
            for texts: [String], as role: TextRole, with model: EmbeddingModel
        ) async throws -> [[Float]?] {
            guard model.script == Script.latin, let embedding = englishEmbedding(),
                embedding.revision == model.stamp.revision, embedding.dimension == model.dimension
            else { return texts.map { _ in nil } }
            return texts.map { text in
                embedding.vector(for: text).flatMap { VectorMath.normalized($0.map(Float.init)) }
            }
        }

        /// Looked up once; asked again while it isn't there, since macOS may deliver it while Elenath runs.
        private func englishEmbedding() -> NLEmbedding? {
            if let embedding {
                return embedding
            }
            embedding = NLEmbedding.sentenceEmbedding(for: .english)
            return embedding
        }
    }
#endif
