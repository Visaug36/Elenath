import Foundation

extension RetrievalBenchmark {
    /// How far a question's words are from its answers': the content words (stems, without "the", "of" and the
    /// like) it shares with the closest of them. Easy shares two or more, medium one, hard none.
    public enum Level: String, CaseIterable, Hashable, Sendable {
        case easy, medium, hard
    }
}

/// Where each question's first answer came in a ranking, and how many results each unrelated question got: what
/// recall@k, MRR and strays per unrelated question are computed from (CLAUDE.md, "The index"). Pure, so the numbers
/// mean the same for every embedder and on every machine.
public struct RankingScore: Hashable, Sendable {
    public struct Entry: Hashable, Sendable {
        public var level: RetrievalBenchmark.Level
        /// 1-based; nil when no answer came back.
        public var rank: Int?

        public init(level: RetrievalBenchmark.Level, rank: Int?) {
            self.level = level
            self.rank = rank
        }
    }

    /// How far down MRR looks: an answer below this rank counts as not found.
    public static let depth = 10

    /// One per question, in the order asked.
    public private(set) var entries: [Entry] = []
    /// One per unrelated question: the number of results shown for it.
    public private(set) var strays: [Int] = []

    public init() {}

    /// Records the rank of the first of `answers` in `ranking` (best first) and returns it. With no answers the
    /// question counts as not found.
    @discardableResult
    public mutating func add<Item: Hashable>(
        ranking: [Item], answers: Set<Item>, level: RetrievalBenchmark.Level
    ) -> Int? {
        let rank = ranking.firstIndex { answers.contains($0) }.map { $0 + 1 }
        entries.append(Entry(level: level, rank: rank))
        return rank
    }

    /// Records how many results were shown for an unrelated question, where every one is a stray.
    public mutating func addUnrelated(shown: Int) {
        strays.append(shown)
    }

    /// Adds another score's questions and unrelated questions after this one's.
    public mutating func merge(_ other: RankingScore) {
        entries += other.entries
        strays += other.strays
    }

    /// How many questions were scored, of `level` or all.
    public func asked(level: RetrievalBenchmark.Level? = nil) -> Int {
        scored(level).count
    }

    /// The share of questions (of `level`, or all) with an answer among the first `k`; 0 when none were asked.
    public func recall(at k: Int, level: RetrievalBenchmark.Level? = nil) -> Double {
        let scored = scored(level)
        guard !scored.isEmpty else { return 0 }
        let found = scored.filter { entry in entry.rank.map { $0 <= k } ?? false }.count
        return Double(found) / Double(scored.count)
    }

    /// The mean of 1 / rank of each question's first answer (of `level`, or all), counting 0 for an answer below
    /// `depth` or none; 0 when none were asked.
    public func meanReciprocalRank(level: RetrievalBenchmark.Level? = nil) -> Double {
        let scored = scored(level)
        guard !scored.isEmpty else { return 0 }
        let sum = scored.reduce(0.0) { sum, entry in
            guard let rank = entry.rank, rank <= RankingScore.depth else { return sum }
            return sum + 1 / Double(rank)
        }
        return sum / Double(scored.count)
    }

    /// The mean number of results shown for an unrelated question; 0 when none were asked.
    public var straysPerUnrelatedQuestion: Double {
        guard !strays.isEmpty else { return 0 }
        return Double(strays.reduce(0, +)) / Double(strays.count)
    }

    private func scored(_ level: RetrievalBenchmark.Level?) -> [Entry] {
        guard let level else { return entries }
        return entries.filter { $0.level == level }
    }
}
