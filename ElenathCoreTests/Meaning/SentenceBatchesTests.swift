import Foundation
import Testing

@testable import ElenathCore

/// How a call's texts become the sentence model's batches, and how its vectors come back.
@Suite("Meaning: batches for a sentence model")
struct SentenceBatchesTests {
    /// [PAD] 0, [UNK] 1, [CLS] 2, [SEP] 3, then q 4, torque 5, turns 6, a 7, wheel 8.
    static let tokenizer = Result {
        try WordPieceTokenizer(vocabulary: "[PAD]\n[UNK]\n[CLS]\n[SEP]\nq\ntorque\nturns\na\nwheel\n")
    }

    /// Reads six ids at most, and puts "q " before a question.
    static let model = SentenceModel(
        name: "test", source: "test/test", revision: String(repeating: "0", count: 40), license: "MIT",
        queryPrefix: "q ", passagePrefix: "", maximumTokens: 6, dimension: 3)

    static let texts = [
        "torque turns a wheel",  // 6 ids
        "",
        "wheel",  // 3
        "a wheel",  // 4
        "   \n",
        "torque turns a wheel a wheel",  // 8 ids, cut to 6
        "turns",  // 3
    ]

    @Test("Texts are sorted by length and cut into batches, each padded to its longest; empty texts are left out")
    func batches() throws {
        let batches = SentenceBatches(
            texts: Self.texts, as: .passage, model: Self.model, tokenizer: try Self.tokenizer.get(), batchSize: 2)
        #expect(batches.count == 7)
        #expect(
            batches.batches == [
                .init(positions: [2, 6], length: 3, ids: [2, 8, 3, 2, 6, 3], mask: [1, 1, 1, 1, 1, 1]),
                .init(
                    positions: [3, 0], length: 6, ids: [2, 7, 8, 3, 0, 0, 2, 5, 6, 7, 8, 3],
                    mask: [1, 1, 1, 1, 0, 0, 1, 1, 1, 1, 1, 1]),
                .init(positions: [5], length: 6, ids: [2, 5, 6, 7, 8, 3], mask: [1, 1, 1, 1, 1, 1]),
            ])
        // The same texts make the same batches.
        #expect(
            batches
                == SentenceBatches(
                    texts: Self.texts, as: .passage, model: Self.model, tokenizer: try Self.tokenizer.get(),
                    batchSize: 2))
    }

    @Test("A question gets its prefix; at the indexer's batch size, sixteen texts are one batch")
    func questionsAndBatchSize() throws {
        let tokenizer = try Self.tokenizer.get()
        let question = SentenceBatches(texts: ["wheel"], as: .query, model: Self.model, tokenizer: tokenizer)
        #expect(question.batches.map(\.ids) == [[2, 4, 8, 3]])

        let sixteen = SentenceBatches(
            texts: Array(repeating: "a wheel", count: 16), as: .passage, model: Self.model, tokenizer: tokenizer)
        #expect(sixteen.batches.map(\.rows) == [16])
        let seventeen = SentenceBatches(
            texts: Array(repeating: "a wheel", count: 17), as: .passage, model: Self.model, tokenizer: tokenizer)
        #expect(seventeen.batches.map(\.rows) == [16, 1])
        #expect(Indexer.embeddingBatch == 16)
    }

    @Test("Vectors come back in the call's order, and texts with nothing to read get none")
    func vectorsInOrder() throws {
        let batches = SentenceBatches(
            texts: Self.texts, as: .passage, model: Self.model, tokenizer: try Self.tokenizer.get(), batchSize: 2)
        // Each text gets a vector of its own, so a row read out of place shows.
        let rows: [Int: [Float]] = [
            2: [1, 0, 0], 6: [0, 1, 0], 3: [0, 0, 1], 0: [0.6, 0.8, 0], 5: [0, 0.6, 0.8],
        ]
        let outputs = batches.batches.map { batch in batch.positions.flatMap { rows[$0]! } }
        let vectors = try batches.vectors(from: outputs, dimension: 3)
        #expect(vectors.count == 7)
        #expect(vectors[1] == nil && vectors[4] == nil)
        for (position, expected) in rows {
            let vector = try #require(vectors[position], "position \(position)")
            #expect(zip(vector, expected).allSatisfy { abs($0 - $1) < 1e-6 }, "position \(position)")
        }
    }

    @Test("Outputs that don't fit the batches are refused, never read out of place")
    func mismatches() throws {
        let batches = SentenceBatches(
            texts: Self.texts, as: .passage, model: Self.model, tokenizer: try Self.tokenizer.get(), batchSize: 2)
        #expect(throws: SentenceBatches.Mismatch.batches(expected: 3, found: 2)) {
            try batches.vectors(from: [[1, 0, 0, 0, 1, 0], [0, 0, 1, 1, 0, 0]], dimension: 3)
        }
        #expect(throws: SentenceBatches.Mismatch.floats(batch: 1, expected: 6, found: 5)) {
            try batches.vectors(from: [[1, 0, 0, 0, 1, 0], [0, 0, 1, 1, 0], [1, 0, 0]], dimension: 3)
        }
        // A call with nothing to read runs nothing.
        let empty = SentenceBatches(
            texts: ["", " "], as: .query, model: Self.model, tokenizer: try Self.tokenizer.get())
        #expect(empty.batches.isEmpty)
        #expect(try empty.vectors(from: [], dimension: 3) == [nil, nil])
    }

    @Test("A row is kept only when it is a vector of length about 1, and is normalized again")
    func checkedRows() throws {
        #expect(SentenceBatches.checked([1, .nan, 0]) == nil)
        #expect(SentenceBatches.checked([.infinity, 0, 0]) == nil)
        #expect(SentenceBatches.checked([0, 0, 0]) == nil)
        #expect(SentenceBatches.checked([0.5, 0, 0]) == nil)
        #expect(SentenceBatches.checked([1.02, 0, 0]) == nil)
        #expect(SentenceBatches.checked([]) == nil)
        let rounded = try #require(SentenceBatches.checked([0, 1.005, 0]))
        #expect(rounded[0] == 0 && abs(rounded[1] - 1) < 1e-6 && rounded[2] == 0)
        // A row is read where it lies in the batch's output.
        let output: [Float] = [9, 0.6, 0.8, 9]
        let row = try #require(SentenceBatches.checked(output[1...2]))
        #expect(abs(VectorMath.dot(row, row) - 1) < 1e-6 && row[0] < row[1])
    }
}
