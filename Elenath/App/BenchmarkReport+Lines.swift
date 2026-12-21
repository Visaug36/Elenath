import ElenathCore
import Foundation

/// The retrieval benchmark's report as lines of text, for the diagnostics report and the crash check's log: recall
/// and MRR in each ranking, recall by level, and the strays (docs/ARCHITECTURE.md, "Measuring search by meaning").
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

    /// The questions whose answers its own ranking didn't put among the first `k`, with their levels.
    func missed(at k: Int) -> [String] {
        zip(RetrievalBenchmark.questions, own.entries).compactMap { question, entry in
            (entry.rank ?? .max) > k ? "\(question.level.rawValue): \(question.text)" : nil
        }
    }

    private static func percent(_ share: Double) -> String {
        "\(Int((share * 100).rounded()))%"
    }
}
