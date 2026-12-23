import Foundation

/// How one call's texts go to a sentence model, and how its vectors come back (docs/ARCHITECTURE.md, "The bundled
/// model › Reading"). Pure, so it is tested on Linux; `CoreAIEmbedder` runs the batches.
///
/// Each text gets its role's prefix and becomes ids, cut to the model's length. The texts are sorted by how many
/// ids they have, so that a batch pads little, and cut into batches of at most `batchSize`, each padded to its
/// longest row. The vectors come back in the call's order. A text with nothing to read (empty, or only white space)
/// is in no batch and gets nil.
struct SentenceBatches: Equatable {
    /// One batch: rows of the texts at `positions`, each `length` ids, padding at the end of the shorter ones.
    struct Batch: Equatable {
        /// Where each row's text is in the call.
        var positions: [Int]
        /// The longest row's ids: every row is this long. At least 2 (`[CLS]` and `[SEP]`).
        var length: Int
        /// Row after row: a text's ids, then `[PAD]` to `length`.
        var ids: [Int32]
        /// 1 for each of a text's ids, 0 for padding.
        var mask: [Int32]

        var rows: Int { positions.count }
    }

    /// The model's output doesn't fit the batches it was given.
    enum Mismatch: Error, Equatable {
        /// `outputs` had `found` batches where `expected` were run.
        case batches(expected: Int, found: Int)
        /// Batch `batch` gave `found` floats where its rows times the dimension were `expected`.
        case floats(batch: Int, expected: Int, found: Int)
    }

    /// How many texts the call had.
    let count: Int
    let batches: [Batch]

    init(
        texts: [String], as role: TextRole, model: SentenceModel, tokenizer: WordPieceTokenizer,
        batchSize: Int = Indexer.embeddingBatch
    ) {
        precondition(batchSize >= 1, "a batch holds at least one text")
        count = texts.count
        var rows: [(position: Int, ids: [Int32])] = []
        for (position, text) in texts.enumerated() {
            guard text.contains(where: { !$0.isWhitespace }) else { continue }
            rows.append((position, tokenizer.ids(for: model.text(text, as: role), maximumLength: model.maximumTokens)))
        }
        // Shortest first; texts of one length keep the call's order, so the same texts always make the same batches.
        rows.sort { ($0.ids.count, $0.position) < ($1.ids.count, $1.position) }
        var batches: [Batch] = []
        for first in stride(from: 0, to: rows.count, by: batchSize) {
            let group = rows[first..<min(first + batchSize, rows.count)]
            let length = group.map(\.ids.count).max() ?? 2
            var ids: [Int32] = []
            var mask: [Int32] = []
            ids.reserveCapacity(group.count * length)
            mask.reserveCapacity(group.count * length)
            for row in group {
                let padding = length - row.ids.count
                ids += row.ids
                ids += repeatElement(tokenizer.paddingID, count: padding)
                mask += repeatElement(1, count: row.ids.count)
                mask += repeatElement(0, count: padding)
            }
            batches.append(Batch(positions: group.map(\.position), length: length, ids: ids, mask: mask))
        }
        self.batches = batches
    }

    /// The vectors in the call's order, from `outputs[i]`, batch i's output: its rows one after another,
    /// `dimension` floats each. Throws when the outputs don't fit the batches; a row that isn't a vector of
    /// length 1 (`checked`) is nil.
    func vectors(from outputs: [[Float]], dimension: Int) throws -> [[Float]?] {
        guard outputs.count == batches.count else {
            throw Mismatch.batches(expected: batches.count, found: outputs.count)
        }
        var vectors = [[Float]?](repeating: nil, count: count)
        for (number, (batch, output)) in zip(batches, outputs).enumerated() {
            guard output.count == batch.rows * dimension else {
                throw Mismatch.floats(batch: number, expected: batch.rows * dimension, found: output.count)
            }
            for (row, position) in batch.positions.enumerated() {
                vectors[position] = Self.checked(output[(row * dimension)..<((row + 1) * dimension)])
            }
        }
        return vectors
    }

    /// The lengths a model's normalized vector may come back with: float16 weights round it a little.
    static let normRange: ClosedRange<Float> = 0.99...1.01

    /// A row of the model's output as the index keeps it: normalized again, or nil when a value isn't finite or
    /// its length is outside `normRange` (the model normalizes its vectors, so anything else went wrong).
    static func checked(_ row: ArraySlice<Float>) -> [Float]? {
        guard !row.isEmpty, row.allSatisfy(\.isFinite) else { return nil }
        let length = row.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot()
        guard normRange.contains(length) else { return nil }
        return row.map { $0 / length }
    }
}
