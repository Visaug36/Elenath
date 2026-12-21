import Foundation

/// The settings each model is measured at, and the ones it is judged by (docs/ARCHITECTURE.md, "Measuring search by
/// meaning"): models are compared at their own best, so one isn't judged at settings chosen for another.
extension RetrievalBenchmark {
    /// What `sweep` tries for a model: the default; stricter and looser, by standing out more or less or by a higher
    /// or lower least closeness; and the plain closeness above the background sentences that the default replaced.
    public static let settingsGrid: [Retrieval.MeaningSettings] = [
        Retrieval.defaultSettings,
        Retrieval.MeaningSettings(relevance: .standOut(1.5), isCentered: true, minimum: 0.35),
        Retrieval.MeaningSettings(relevance: .standOut(2.5), isCentered: true, minimum: 0.35),
        Retrieval.MeaningSettings(relevance: .standOut(3), isCentered: true, minimum: 0.35),
        Retrieval.MeaningSettings(relevance: .standOut(2), isCentered: true, minimum: 0.25),
        Retrieval.MeaningSettings(relevance: .standOut(2), isCentered: true, minimum: 0.45),
        Retrieval.MeaningSettings(relevance: .standOut(2), isCentered: true, minimum: 0.55),
        Retrieval.MeaningSettings(relevance: .aboveBackground(0.05)),
    ]

    /// The most strays per unrelated question that a model's settings may show to be the ones it is judged by.
    public static let strayLimit = 1.0

    /// The report a model is judged by, among a sweep's: the best recall@5 as search shows it, keeping to
    /// `strayLimit`. Equal recall goes to the higher MRR as search shows it, then to fewer strays, then to the
    /// earlier report. Nil when none keeps to the limit.
    public static func best(of reports: [Report]) -> Report? {
        var best: Report?
        for report in reports where report.strays <= strayLimit {
            if let current = best, !report.isBetter(than: current) {
                continue
            }
            best = report
        }
        return best
    }
}

extension RetrievalBenchmark.Report {
    /// Strays per unrelated question as search shows them: the more of from everywhere and inside the sealed space.
    public var strays: Double {
        max(shown.straysPerUnrelatedQuestion, shownInsideSealed.straysPerUnrelatedQuestion)
    }

    /// Ordered by recall@5 as search shows it, then MRR as search shows it, then fewer strays.
    func isBetter(than other: Self) -> Bool {
        (shown.recall(at: 5), shown.meanReciprocalRank(), -strays)
            > (other.shown.recall(at: 5), other.shown.meanReciprocalRank(), -other.strays)
    }
}
