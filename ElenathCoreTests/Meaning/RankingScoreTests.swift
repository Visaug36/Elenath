import ElenathCore
import Testing

/// recall@1, recall@5, MRR and strays per unrelated question: the numbers that choose between embedders, worked
/// out from rankings with nothing else involved.
struct RankingScoreTests {
    @Test("The rank is where the first of the answers comes, counted from 1")
    func ranks() {
        var score = RankingScore()
        #expect(score.add(ranking: ["a", "b", "c"], answers: ["a"], level: .easy) == 1)
        #expect(score.add(ranking: ["a", "b", "c"], answers: ["c"], level: .easy) == 3)
        #expect(score.add(ranking: ["a", "b", "c"], answers: ["c", "b"], level: .medium) == 2)
        #expect(score.add(ranking: ["a", "b", "c"], answers: ["z"], level: .hard) == nil)
        #expect(score.add(ranking: [], answers: ["a"], level: .hard) == nil)
        #expect(score.add(ranking: ["a", "b"], answers: [], level: .hard) == nil)
        #expect(score.entries.map(\.rank) == [1, 3, 2, nil, nil, nil])
        #expect(score.entries.map(\.level) == [.easy, .easy, .medium, .hard, .hard, .hard])
        #expect(score.asked() == 6)
    }

    @Test("Recall at k is the share of questions with an answer among the first k")
    func recall() {
        var score = RankingScore()
        for rank in [1, 3, 5, 6] {
            score.add(ranking: ranking(answerAt: rank), answers: ["answer"], level: .medium)
        }
        score.add(ranking: ["other"], answers: ["answer"], level: .medium)
        #expect(score.recall(at: 1) == 0.2)
        #expect(score.recall(at: 5) == 0.6)
        #expect(score.recall(at: 6) == 0.8)
        #expect(score.recall(at: 100) == 0.8)
        #expect(score.recall(at: 0) == 0)
    }

    @Test("MRR is the mean of 1 / rank within the first ten, with 0 below them and for nothing found")
    func reciprocalRank() {
        var score = RankingScore()
        for rank in [1, 2, 10, 11] {
            score.add(ranking: ranking(answerAt: rank), answers: ["answer"], level: .hard)
        }
        score.add(ranking: [], answers: ["answer"], level: .hard)
        #expect(RankingScore.depth == 10)
        #expect(abs(score.meanReciprocalRank() - (1 + 0.5 + 0.1 + 0 + 0) / 5) < 1e-12)
    }

    @Test("Each number can be taken by level, and over all questions")
    func byLevel() {
        var score = RankingScore()
        score.add(ranking: ranking(answerAt: 1), answers: ["answer"], level: .easy)
        score.add(ranking: ranking(answerAt: 2), answers: ["answer"], level: .easy)
        score.add(ranking: ranking(answerAt: 4), answers: ["answer"], level: .medium)
        score.add(ranking: ranking(answerAt: 20), answers: ["answer"], level: .hard)
        score.add(ranking: [], answers: ["answer"], level: .hard)
        #expect(score.asked(level: .easy) == 2)
        #expect(score.asked(level: .medium) == 1)
        #expect(score.asked(level: .hard) == 2)
        #expect(score.recall(at: 1, level: .easy) == 0.5)
        #expect(score.recall(at: 5, level: .easy) == 1)
        #expect(score.recall(at: 5, level: .medium) == 1)
        #expect(score.recall(at: 5, level: .hard) == 0)
        #expect(score.recall(at: 5) == 0.6)
        #expect(score.meanReciprocalRank(level: .easy) == 0.75)
        #expect(score.meanReciprocalRank(level: .medium) == 0.25)
        #expect(score.meanReciprocalRank(level: .hard) == 0)
        #expect(abs(score.meanReciprocalRank() - (1 + 0.5 + 0.25) / 5) < 1e-12)
    }

    @Test("Strays per unrelated question is the mean number of results shown for one")
    func strays() {
        var score = RankingScore()
        #expect(score.straysPerUnrelatedQuestion == 0)
        for shown in [0, 3, 0, 1] {
            score.addUnrelated(shown: shown)
        }
        #expect(score.strays == [0, 3, 0, 1])
        #expect(score.straysPerUnrelatedQuestion == 1)
        // Unrelated questions aren't questions with answers: they change no recall.
        #expect(score.asked() == 0)
        #expect(score.recall(at: 5) == 0)
    }

    @Test("A score with nothing asked gives 0 everywhere, never NaN")
    func empty() {
        let score = RankingScore()
        #expect(score.asked() == 0)
        #expect(score.recall(at: 1) == 0)
        #expect(score.recall(at: 5, level: .hard) == 0)
        #expect(score.meanReciprocalRank() == 0)
        #expect(score.meanReciprocalRank(level: .easy) == 0)
        #expect(score.straysPerUnrelatedQuestion == 0)
    }

    @Test("Merging keeps both scores' questions in order, and the numbers are those of all of them")
    func merging() {
        var first = RankingScore()
        first.add(ranking: ranking(answerAt: 1), answers: ["answer"], level: .easy)
        first.addUnrelated(shown: 2)
        var second = RankingScore()
        second.add(ranking: ranking(answerAt: 7), answers: ["answer"], level: .hard)
        second.addUnrelated(shown: 0)
        var all = first
        all.merge(second)
        #expect(all.entries == first.entries + second.entries)
        #expect(all.strays == [2, 0])
        #expect(all.recall(at: 5) == 0.5)
        #expect(abs(all.meanReciprocalRank() - (1 + 1.0 / 7) / 2) < 1e-12)
        #expect(all.straysPerUnrelatedQuestion == 1)
    }

    @Test("For any rankings, recall@1 ≤ MRR ≤ recall within the depth, and recall never falls as k grows")
    func bounds() {
        var generator = SplitMix(seed: 0x5EED)
        for _ in 0..<200 {
            var score = RankingScore()
            for _ in 0..<Int.random(in: 1...30, using: &generator) {
                let items = (0..<Int.random(in: 0...15, using: &generator)).map { "item \($0)" }.shuffled(
                    using: &generator)
                let answers = Set(
                    (0..<Int.random(in: 0...3, using: &generator)).map { _ in
                        "item \(Int.random(in: 0...20, using: &generator))"
                    })
                let level = RetrievalBenchmark.Level.allCases.randomElement(using: &generator) ?? .easy
                score.add(ranking: items, answers: answers, level: level)
            }
            let mrr = score.meanReciprocalRank()
            #expect(score.recall(at: 1) <= mrr + 1e-12)
            #expect(mrr <= score.recall(at: RankingScore.depth) + 1e-12)
            for k in 1..<20 {
                #expect(score.recall(at: k) <= score.recall(at: k + 1))
            }
            #expect((0...1).contains(mrr))
        }
    }

    /// A ranking with "answer" at `rank` (1-based) and other items before it.
    private func ranking(answerAt rank: Int) -> [String] {
        (1..<rank).map { "other \($0)" } + ["answer", "after"]
    }
}

/// A small seeded generator, so a randomized test is the same on every run and machine.
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
