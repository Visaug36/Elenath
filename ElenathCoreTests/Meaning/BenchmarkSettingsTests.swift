import Foundation
import Testing

@testable import ElenathCore

@Suite("The settings a model is judged at")
struct BenchmarkSettingsTests {
    typealias Report = RetrievalBenchmark.Report

    /// A report whose search showed an answer of each question at `ranks` (nil: not among the results), and
    /// `strays` results for each unrelated question from everywhere, `sealedStrays` inside the sealed space.
    static func report(
        _ ranks: [Int?], strays: [Int], sealedStrays: [Int] = [0], settings: Int = 0
    ) -> Report {
        var report = Report(model: nil, settings: RetrievalBenchmark.settingsGrid[settings])
        for rank in ranks {
            let ranking = (1...10).map { (place: Int) in place == rank ? "answer" : "other \(place)" }
            report.shown.add(ranking: ranking, answers: ["answer"], level: .easy)
        }
        for count in strays {
            report.shown.addUnrelated(shown: count)
        }
        for count in sealedStrays {
            report.shownInsideSealed.addUnrelated(shown: count)
        }
        return report
    }

    @Test("A model is judged at the best recall@5 as search shows it, among the settings that keep to the stray limit")
    func best() {
        #expect(RetrievalBenchmark.strayLimit == 1)
        let half = Self.report([1, nil], strays: [0, 1], settings: 0)
        let tooManyStrays = Self.report([2, 4], strays: [1, 2], settings: 1)
        let atTheLimit = Self.report([3, 5], strays: [1, 1], settings: 2)
        let tooManyInsideTheSeal = Self.report([1, 1], strays: [0, 0], sealedStrays: [2, 2], settings: 3)
        let reports = [half, tooManyStrays, atTheLimit, tooManyInsideTheSeal]
        #expect(RetrievalBenchmark.best(of: reports) == atTheLimit)
        #expect(RetrievalBenchmark.best(of: [half, tooManyStrays]) == half)
    }

    @Test("Equal recall goes to the higher MRR, then to fewer strays, then to the earlier settings")
    func ties() {
        let firstAndFifth = Self.report([1, 5], strays: [1, 1], settings: 0)  // MRR 0.6
        let secondTwice = Self.report([2, 2], strays: [0, 0], settings: 1)  // MRR 0.5, no strays
        #expect(RetrievalBenchmark.best(of: [secondTwice, firstAndFifth]) == firstAndFifth)
        let fewerStrays = Self.report([1, 5], strays: [0, 1], settings: 2)
        #expect(RetrievalBenchmark.best(of: [firstAndFifth, fewerStrays]) == fewerStrays)
        let sameAgain = Self.report([1, 5], strays: [1, 1], settings: 3)
        #expect(RetrievalBenchmark.best(of: [firstAndFifth, sameAgain]) == firstAndFifth)
        #expect(RetrievalBenchmark.best(of: [sameAgain, firstAndFifth]) == sameAgain)
    }

    @Test("When no settings keep to the limit, none is judged")
    func none() {
        #expect(RetrievalBenchmark.best(of: [Self.report([1, 1], strays: [2, 1])]) == nil)
        #expect(RetrievalBenchmark.best(of: []) == nil)
    }

    @Test("Strays are the more of those from everywhere and those inside the sealed space")
    func strays() {
        #expect(Self.report([1], strays: [3, 1], sealedStrays: [1, 1]).strays == 2)
        #expect(Self.report([1], strays: [1, 0], sealedStrays: [4, 2]).strays == 3)
        #expect(Report(model: nil, settings: Retrieval.defaultSettings).strays == 0)
    }

    @Test("The grid starts with the default, holds no settings twice, and goes stricter and looser both ways")
    func grid() {
        let grid = RetrievalBenchmark.settingsGrid
        #expect(grid.first == Retrieval.defaultSettings)
        #expect(Set(grid).count == grid.count)
        guard case .standOut(let deviations) = Retrieval.defaultSettings.relevance else {
            Issue.record("the default no longer stands out; the grid's neighbours need choosing again")
            return
        }
        let standOuts = grid.compactMap { settings -> (Float, Float)? in
            guard case .standOut(let each) = settings.relevance, settings.isCentered else { return nil }
            return (each, settings.minimum)
        }
        let minimum = Retrieval.defaultSettings.minimum
        #expect(standOuts.contains { $0.0 > deviations && $0.1 == minimum })
        #expect(standOuts.contains { $0.0 < deviations && $0.1 == minimum })
        #expect(standOuts.contains { $0.0 == deviations && $0.1 > minimum })
        #expect(standOuts.contains { $0.0 == deviations && $0.1 < minimum })
        // The plain closeness the default replaced stays, as the baseline.
        #expect(grid.contains { !$0.isCentered })
    }
}
