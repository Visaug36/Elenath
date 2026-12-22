import ElenathCore
import Foundation

/// The retrieval benchmark's report as lines of text, for the diagnostics report and the crash check's log: recall
/// and MRR in each ranking, recall by level, the strays and the cost (docs/ARCHITECTURE.md, "Measuring search by
/// meaning").
/// The benchmark's library is invented, so the lines name nothing of the user's.
extension RetrievalBenchmark.Report {
    func lines(indent: String = "") -> [String] {
        let questions = RetrievalBenchmark.questions
        let levels = RetrievalBenchmark.Level.allCases.map { level in
            "\(questions.filter { $0.level == level }.count) \(level.rawValue)"
        }
        var lines = [
            "Model: \(model?.key ?? "none"); settings: \(settings)",
            "Questions: \(questions.count) (\(levels.joined(separator: ", "))), and "
                + "\(RetrievalBenchmark.unrelatedQuestions.count) unrelated",
        ]
        for (name, score) in [("Its own ranking", own), ("As search shows it", shown), ("Words alone", words)] {
            let byLevel = RetrievalBenchmark.Level.allCases.map {
                "\($0.rawValue) \(Self.percent(score.recall(at: 5, level: $0)))"
            }
            lines.append(
                "\(name): recall@1 \(Self.percent(score.recall(at: 1))), recall@5 \(Self.percent(score.recall(at: 5))), "
                    + "MRR \(String(format: "%.2f", score.meanReciprocalRank())); recall@5 by level: "
                    + byLevel.joined(separator: ", "))
        }
        lines.append(
            "Strays per unrelated question: \(String(format: "%.1f", shown.straysPerUnrelatedQuestion)) from everywhere, "
                + "\(String(format: "%.1f", shownInsideSealed.straysPerUnrelatedQuestion)) inside the sealed space")
        return lines.map { indent + $0 }
    }

    /// What the embedder cost while the report was made: the time for the timed passages and Elenath's memory before
    /// indexing, while indexing and while searching.
    func costLine(indent: String = "") -> String {
        guard let cost else { return indent + "Cost: not measured (no model for the questions)" }
        let seconds = cost.embeddingTime / .seconds(1)
        let time = "\(RetrievalBenchmark.timedPassages) passages in \(String(format: "%.1f", seconds)) s"
        guard let before = cost.memoryBefore, let indexing = cost.memoryIndexing, let searching = cost.memorySearching
        else { return indent + "Cost: \(time); memory can't be read" }
        return indent
            + "Cost: \(time); memory \(Self.megabytes(before)) before indexing, at most \(Self.megabytes(indexing)) "
            + "while indexing, at most \(Self.megabytes(searching)) while searching"
    }

    /// The questions whose answers its own ranking didn't put among the first `k`, with their levels.
    func missed(at k: Int) -> [String] {
        zip(RetrievalBenchmark.questions, own.entries).compactMap { question, entry in
            (entry.rank ?? .max) > k ? "\(question.level.rawValue): \(question.text)" : nil
        }
    }

    static func megabytes(_ bytes: UInt64) -> String {
        "\(bytes / 1_048_576) MB"
    }

    private static func percent(_ share: Double) -> String {
        "\(Int((share * 100).rounded()))%"
    }
}
