import Foundation

/// A small open-source sentence-embedding model that Elenath runs with Core AI (docs/ARCHITECTURE.md, "The bundled
/// model"): where it comes from, how it reads a question and a passage, and how much of a text it takes. Pure;
/// `CoreAIEmbedder` runs it. The export pools and normalizes inside the model, so pooling isn't described here.
public struct SentenceModel: Hashable, Sendable {
    /// How the weights are stored in an export of it.
    public enum Weights: String, Hashable, Sendable, CaseIterable {
        case float32
        case float16
    }

    /// Its name, as its vectors are stamped with it: "bge-small-en-v1.5".
    public var name: String
    /// Where it comes from, on Hugging Face: "BAAI/bge-small-en-v1.5".
    public var source: String
    /// The commit its files are taken from.
    public var revision: String
    /// Its license, as SPDX names it.
    public var license: String
    /// What a question starts with as the model reads it.
    public var queryPrefix: String
    /// What a passage starts with.
    public var passagePrefix: String
    /// The most tokens it reads of a text, `[CLS]` and `[SEP]` and the prefix included: the end of a longer text is
    /// left out, as sentence-transformers leaves it out.
    public var maximumTokens: Int
    /// The length of its vectors.
    public var dimension: Int

    public init(
        name: String, source: String, revision: String, license: String, queryPrefix: String, passagePrefix: String,
        maximumTokens: Int, dimension: Int
    ) {
        self.name = name
        self.source = source
        self.revision = revision
        self.license = license
        self.queryPrefix = queryPrefix
        self.passagePrefix = passagePrefix
        self.maximumTokens = maximumTokens
        self.dimension = dimension
    }

    /// The text as the model reads it in `role`: its prefix, then the text.
    public func text(_ text: String, as role: TextRole) -> String {
        switch role {
        case .query: queryPrefix + text
        case .passage: passagePrefix + text
        }
    }

    /// The stamp of the vectors it makes from an export with `weights` whose digest is `digest` (its SHA-256, 64
    /// hex digits; `CoreAIEmbedder`): the name, the weights and the digest's first 12 digits, at `stampRevision`.
    /// A new file, other weights or a new way of reading the model each rebuild the vectors once.
    public func stamp(weights: Weights, digest: String) -> EmbedderStamp {
        EmbedderStamp(
            identifier: "\(name)-\(weights.rawValue)-\(digest.lowercased().prefix(12))", revision: Self.stampRevision)
    }

    /// Goes up when Elenath reads these models in a new way (the prefixes, the tokenizer), so their vectors are made
    /// again.
    public static let stampRevision = 1

    /// The candidates measured in phase 6, at the revisions their exports were checked with (HANDOFF.md). All four
    /// are BERT encoders with 384-dimensional vectors and the same vocabulary (`WordPieceTokenizer`).
    public static let candidates = [bgeSmall, arcticEmbedSmall, e5Small, miniLM]

    /// BAAI's bge-small-en-v1.5: the first token's vector. Questions get the instruction its model card suggests
    /// for finding passages; passages get nothing.
    public static let bgeSmall = SentenceModel(
        name: "bge-small-en-v1.5", source: "BAAI/bge-small-en-v1.5",
        revision: "5c38ec7c405ec4b44b94cc5a9bb96e735b38267a", license: "MIT",
        queryPrefix: "Represent this sentence for searching relevant passages: ", passagePrefix: "",
        maximumTokens: 512, dimension: 384)

    /// Snowflake's snowflake-arctic-embed-s: the first token's vector, and bge's instruction before a question (its
    /// sentence-transformers configuration names it).
    public static let arcticEmbedSmall = SentenceModel(
        name: "snowflake-arctic-embed-s", source: "Snowflake/snowflake-arctic-embed-s",
        revision: "e596f507467533e48a2e17c007f0e1dacc837b33", license: "Apache-2.0",
        queryPrefix: "Represent this sentence for searching relevant passages: ", passagePrefix: "",
        maximumTokens: 512, dimension: 384)

    /// intfloat's e5-small-v2: the mean of its token vectors, with "query: " and "passage: " as its model card asks.
    public static let e5Small = SentenceModel(
        name: "e5-small-v2", source: "intfloat/e5-small-v2",
        revision: "ffb93f3bd4047442299a41ebb6fa998a38507c52", license: "MIT",
        queryPrefix: "query: ", passagePrefix: "passage: ", maximumTokens: 512, dimension: 384)

    /// sentence-transformers' all-MiniLM-L6-v2, the baseline: the mean of its token vectors, no prefixes, and 256
    /// tokens, the length it was trained at.
    public static let miniLM = SentenceModel(
        name: "all-MiniLM-L6-v2", source: "sentence-transformers/all-MiniLM-L6-v2",
        revision: "1110a243fdf4706b3f48f1d95db1a4f5529b4d41", license: "Apache-2.0",
        queryPrefix: "", passagePrefix: "", maximumTokens: 256, dimension: 384)
}
