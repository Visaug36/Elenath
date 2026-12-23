#if canImport(NaturalLanguage)
    import Foundation
    import NaturalLanguage

    /// The real embedder: Apple's contextual embeddings (`NLContextualEmbedding`), one model per script, each
    /// text's vector the mean of its token vectors, normalized (docs/ARCHITECTURE.md, "Meaning › The embedder").
    ///
    /// A model counts only once its assets are on the Mac (`hasAvailableAssets`). For text in a script without
    /// one, `requestModel(for:)` asks the system to fetch it (`requestAssets`), once per launch; until it
    /// arrives that text is found by keyword search alone.
    public actor ContextualEmbedder: Embedder {
        private var embeddings: [String: NLContextualEmbedding] = [:]
        private var loaded: Set<String> = []
        private var requested: Set<String> = []
        /// When a script was last found to have no model on this Mac: it is asked again only after a while.
        private var missingSince: [String: ContinuousClock.Instant] = [:]
        private var lastUse = ContinuousClock.now
        private var unloading: Task<Void, Never>?
        private let log = CoreLog(category: "ContextualEmbedder")

        /// How long a script without a model isn't asked about again: every search and every batch asks for the
        /// models, and making an embedding object for each missing script costs each time.
        private let missingModelRecheck: Duration
        /// How long loaded models stay after their last use, once indexing let them rest: a question asked
        /// meanwhile doesn't wait for a model to load again.
        private let idleBeforeUnloading: Duration

        public init(missingModelRecheck: Duration = .seconds(60), idleBeforeUnloading: Duration = .seconds(120)) {
            self.missingModelRecheck = missingModelRecheck
            self.idleBeforeUnloading = idleBeforeUnloading
        }

        /// For tests: the scripts whose models are loaded now.
        var loadedScripts: Set<String> {
            loaded
        }

        public func models() async -> [EmbeddingModel] {
            let now = ContinuousClock.now
            return Script.all.compactMap { script in
                if embeddings[script] == nil, let since = missingSince[script],
                    now - since < missingModelRecheck
                {
                    return nil
                }
                guard let embedding = embedding(for: script) else {
                    missingSince[script] = now
                    return nil
                }
                guard embedding.hasAvailableAssets else {
                    // Asked afresh after a while: the model may arrive while Elenath runs.
                    embeddings[script] = nil
                    missingSince[script] = now
                    return nil
                }
                missingSince[script] = nil
                return EmbeddingModel(
                    stamp: EmbedderStamp(identifier: embedding.modelIdentifier, revision: embedding.revision),
                    script: script, dimension: embedding.dimension)
            }
        }

        public func requestModel(for script: String) async {
            guard !requested.contains(script), let embedding = embedding(for: script), !embedding.hasAvailableAssets
            else { return }
            requested.insert(script)
            let log = log
            // The download runs on its own, so no batch of indexing waits for it; until the model is there, the
            // text is found by keyword search.
            Task.detached(priority: .utility) {
                guard let nlScript = ContextualEmbedder.nlScript(for: script),
                    let fetcher = NLContextualEmbedding(script: nlScript)
                else { return }
                let result = try? await fetcher.requestAssets()
                if result != .available {
                    log.notice("An embedding model isn't on this Mac yet; its text is found by keyword search")
                }
            }
        }

        /// Questions and passages alike: the model has no prefixes.
        public func vectors(
            for texts: [String], as role: TextRole, with model: EmbeddingModel
        ) async throws -> [[Float]?] {
            guard let embedding = embedding(for: model.script), embedding.hasAvailableAssets,
                embedding.modelIdentifier == model.stamp.identifier, embedding.revision == model.stamp.revision
            else { return texts.map { _ in nil } }
            if !loaded.contains(model.script) {
                try embedding.load()
                loaded.insert(model.script)
            }
            lastUse = .now
            return texts.map { text in Self.vector(of: text, with: embedding) }
        }

        /// Lets go of the loaded models once they have been idle for `idleBeforeUnloading`, not at once: a search
        /// right after indexing would load them again.
        public func rest() async {
            unloading?.cancel()
            let delay = idleBeforeUnloading
            unloading = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                await self?.unloadIfIdle()
            }
        }

        private func unloadIfIdle() async {
            guard ContinuousClock.now - lastUse >= idleBeforeUnloading else {
                // Used meanwhile: rest again from now.
                await rest()
                return
            }
            for script in loaded {
                embeddings[script]?.unload()
            }
            loaded = []
            unloading = nil
        }

        // MARK: - Private

        private func embedding(for script: String) -> NLContextualEmbedding? {
            if let embedding = embeddings[script] {
                return embedding
            }
            guard let nlScript = Self.nlScript(for: script), let embedding = NLContextualEmbedding(script: nlScript)
            else { return nil }
            embeddings[script] = embedding
            return embedding
        }

        /// The mean of the text's token vectors, normalized; nil when the model reads nothing in it.
        private static func vector(of text: String, with embedding: NLContextualEmbedding) -> [Float]? {
            guard !text.isEmpty, let result = try? embedding.embeddingResult(for: text, language: nil) else {
                return nil
            }
            var sum = [Double](repeating: 0, count: embedding.dimension)
            var count = 0
            result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { vector, _ in
                if vector.count == sum.count {
                    for index in vector.indices {
                        sum[index] += vector[index]
                    }
                    count += 1
                }
                return true
            }
            guard count > 0 else { return nil }
            return VectorMath.normalized(sum.map { Float($0 / Double(count)) })
        }

        private static func nlScript(for script: String) -> NLScript? {
            switch script {
            case Script.latin: .latin
            case Script.cyrillic: .cyrillic
            case Script.greek: .greek
            case Script.arabic: .arabic
            case Script.hebrew: .hebrew
            case Script.devanagari: .devanagari
            case Script.thai: .thai
            case Script.korean: .korean
            case Script.japanese: .japanese
            case Script.chinese: .simplifiedChinese
            default: nil
            }
        }
    }
#endif
