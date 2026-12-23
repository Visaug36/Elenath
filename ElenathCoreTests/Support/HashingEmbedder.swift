import ElenathCore
import Foundation

/// A stand-in for the real embedder: each word (lowercased letters and digits) that isn't a small function word
/// ("the", "of", "is") counts in a slot of its own (`WordSlots`), and the counts are normalized. Texts come out
/// close only when they share words that carry meaning, the same on every machine, without a model: a bland
/// sentence ("The meeting was moved to Tuesday") isn't close to a question just because both say "the", and no
/// two words fall into one slot by chance, as they would when hashed.
///
/// With a `bias`, every vector also leans the same way, as a contextual embedding's do: then texts that share
/// no word still come out fairly close (about bias² / (1 + bias²)), and only a closeness that stands out tells.
struct HashingEmbedder: Embedder {
    var dimension = 4_096
    var scripts: [String] = [Script.latin]
    var revision = 1
    var bias: Float = 0

    func models() async -> [EmbeddingModel] {
        scripts.map {
            EmbeddingModel(
                stamp: EmbedderStamp(identifier: "hashing-\($0)", revision: revision), script: $0, dimension: dimension)
        }
    }

    /// Questions and passages alike.
    func vectors(for texts: [String], as role: TextRole, with model: EmbeddingModel) async throws -> [[Float]?] {
        texts.map { text in
            var vector = [Float](repeating: 0, count: model.dimension)
            for word in Self.words(in: text) {
                vector[WordSlots.shared.slot(of: word, dimension: model.dimension)] += 1
            }
            guard bias > 0, let own = VectorMath.normalized(vector) else { return VectorMath.normalized(vector) }
            // The same direction for every text: all slots alike.
            let shared = bias / Float(model.dimension).squareRoot()
            return VectorMath.normalized(own.map { $0 + shared })
        }
    }

    static func words(in text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !functionWords.contains($0) }
    }

    /// Words that say little about what a text is about.
    static let functionWords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "of", "to", "in", "on", "at", "by", "for", "with", "from", "as", "into",
        "is", "are", "was", "were", "be", "been", "am", "it", "its", "this", "that", "these", "those", "i", "you", "he",
        "she", "we", "they", "me", "my", "your", "our", "their", "her", "his", "do", "does", "did", "how", "what",
        "when", "where", "which", "who", "why", "should", "would", "could", "can", "will", "not", "no", "so", "if",
        "then", "than", "there", "here", "about", "up", "out", "all", "some", "any", "more", "most", "very", "just",
        "have", "has", "had", "s", "t",
    ]

    static func fnv1a(_ word: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in word.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

/// The slot of each word, the same for every stand-in embedder in the test process, so the index's vectors and
/// the questions' agree: words get slots in the order they are first seen. Which slot a word gets doesn't change
/// any closeness; only once every slot is taken do words share one, by their hash.
final class WordSlots: @unchecked Sendable {
    static let shared = WordSlots()
    private let lock = NSLock()
    private var slots: [String: Int] = [:]

    func slot(of word: String, dimension: Int) -> Int {
        lock.withLock {
            if let slot = slots[word] {
                return slot % dimension
            }
            guard slots.count < dimension else { return Int(HashingEmbedder.fnv1a(word) % UInt64(dimension)) }
            let slot = slots.count
            slots[word] = slot
            return slot
        }
    }
}
