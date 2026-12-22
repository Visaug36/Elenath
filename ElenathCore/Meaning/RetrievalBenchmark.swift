import Foundation

/// How well search by meaning works with an embedder, measured instead of assumed (CLAUDE.md, "The index";
/// docs/ARCHITECTURE.md, "Measuring search by meaning"). The library is a copy of the demo library with `notes`
/// added and `fillerCount` notes about other things, so "among the first five" means something and strays show as
/// they would in a real library. Each of `questions` names the notes or files that answer it, and has a level set
/// by the words it shares with them; `unrelatedQuestions` are about nothing in it. Three rankings are scored
/// (`Report`). The diagnostics report and the crash check run it, and `sweep` compares settings on one indexed copy,
/// which is how embedders and their settings are chosen.
public enum RetrievalBenchmark {
    /// A question and the notes or files that answer it.
    public struct Question: Hashable, Sendable {
        public var text: String
        /// How far its words are from its answers' (`Level`).
        public var level: Level
        /// The titles of the notes, or the names of the files, that answer it: any one of them counts.
        public var answers: Set<String>
        /// Asked from inside the sealed space, a small workplace, instead of from everywhere.
        public var insideSealed: Bool

        init(_ text: String, _ level: Level, _ answers: String..., insideSealed: Bool = false) {
            self.text = text
            self.level = level
            self.answers = Set(answers)
            self.insideSealed = insideSealed
        }
    }

    /// One embedder at one setting: where each question's first answer came in each ranking, in the order of
    /// `questions`, and how many results each unrelated question got.
    public struct Report: Hashable, Sendable {
        /// The model the questions were asked with; nil when the embedder had none for them.
        public var model: EmbedderStamp?
        public var settings: Retrieval.MeaningSettings
        /// The embedder's own ranking: every note and file the workplace may read, by its closest chunk, with no
        /// threshold (compared as `settings` say, centered or not). What the model can do: the recall and MRR
        /// that compare models are read from it.
        public var own = RankingScore()
        /// As search shows it: words and meaning fused with `settings`, and the unrelated questions' strays asked
        /// from everywhere.
        public var shown = RankingScore()
        /// The unrelated questions' strays asked inside the sealed space, as search shows them.
        public var shownInsideSealed = RankingScore()
        /// Words alone: the baseline that meaning adds to.
        public var words = RankingScore()
        /// What the embedder cost while the report was made; nil when it had no model for the questions, and in
        /// reports made by hand.
        public var cost: Cost?
    }

    /// How far down each ranking is read: past MRR's ten, and far enough for strays to show when a setting lets
    /// everything through.
    public static let depth = 50
    /// Notes about other things added to the library's copy.
    public static let fillerCount = 240

    /// Writes the benchmark's library into `folder` (empty, or not there yet), indexes it with `embedder`, and with
    /// `extractor` for its files, and asks every question with the default settings. Nothing outside `folder` is
    /// read or written.
    public static func run(
        embedder: any Embedder, extractor: (any TextExtractor)?, in folder: URL, now: Date = Date()
    ) async throws -> Report {
        let library = try await prepare(embedder: embedder, extractor: extractor, in: folder, now: now)
        return try await report(library, settings: Retrieval.defaultSettings)
    }

    /// A report for each of `settings`, on one indexed copy of the library: what chooses a model's settings.
    public static func sweep(
        settings: [Retrieval.MeaningSettings], embedder: any Embedder, extractor: (any TextExtractor)?,
        in folder: URL, now: Date = Date()
    ) async throws -> [Report] {
        let library = try await prepare(embedder: embedder, extractor: extractor, in: folder, now: now)
        var reports: [Report] = []
        for each in settings {
            reports.append(try await report(library, settings: each))
        }
        return reports
    }

    private struct Prepared {
        var retrieval: Retrieval
        var sealed: Workplace
        var model: EmbedderStamp?
        /// The time and the memory of indexing; each report adds its own searching.
        var cost: Cost?
    }

    private static func prepare(
        embedder: any Embedder, extractor: (any TextExtractor)?, in folder: URL, now: Date
    ) async throws -> Prepared {
        let fileSystem = LocalFileSystem()
        let root = folder.appending(component: "Library", directoryHint: .isDirectory)
        let safety = folder.appending(component: "Safety", directoryHint: .isDirectory)
        let index = folder.appending(component: "Index", directoryHint: .isDirectory)
        try fileSystem.createDirectory(at: root)
        try await DemoLibrary.write(
            to: root, safetyDirectory: safety, now: now, timeZone: .gmt, fileSystem: fileSystem)
        try write(notes, in: root, fileSystem: fileSystem)
        let scraps = root.appending(path: "Ideas/Scraps", directoryHint: .isDirectory)
        try fileSystem.createDirectory(at: scraps)
        for (title, text) in fillerNotes() {
            try fileSystem.writeAtomically(
                Data(text.utf8), to: scraps.appending(component: title + ".md", directoryHint: .notDirectory))
        }
        let catalog = LibraryCatalog(
            root: root, safetyDirectory: safety, fileSystem: fileSystem, timeSource: FixedTimeSource(now))
        let snapshot = try await catalog.open()
        let indexer = Indexer(catalog: catalog, indexDirectory: index, fileSystem: fileSystem, timeZone: { .gmt })
        await indexer.setTextExtractor(extractor)
        await indexer.setEmbedder(embedder)
        await indexer.refreshAll()
        await indexer.readAllFiles()
        let models = await embedder.models()
        let model = questions.first.flatMap { embedder.model(for: $0.text, among: models) }
        // The memory while the library's passages get their vectors and the timed passages are made: the
        // embedder's model is loaded for both.
        let memoryBefore = readMemory()
        let (time, memoryIndexing) = try await PeakMemory.measure(every: memoryInterval, reading: readMemory) {
            await indexer.embedAll()
            guard let model else { return Duration?.none }
            return try await timeEmbedding(with: embedder, model: model)
        }
        let retrieval = Retrieval(indexDirectory: index, spaces: { await catalog.spaces() })
        await retrieval.setEmbedder(embedder)
        let sealed = snapshot.spaces.first(where: \.isSealed).map { Workplace.space($0.id) } ?? .inbox
        let cost = time.map {
            Cost(embeddingTime: $0, memoryBefore: memoryBefore, memoryIndexing: memoryIndexing)
        }
        return Prepared(retrieval: retrieval, sealed: sealed, model: model?.stamp, cost: cost)
    }

    /// Elenath's memory now, as the cost reads it.
    static let readMemory: @Sendable () -> UInt64? = { MemoryFootprint.current() }

    /// Writes each note as `<space>/<folder>/<title>.md`, plain Markdown, the folders made as needed.
    static func write(_ notes: [Note], in root: URL, fileSystem: any FileSystem) throws {
        for note in notes {
            var folder = root.appending(component: note.space, directoryHint: .isDirectory)
            if !note.folder.isEmpty {
                folder = folder.appending(path: note.folder, directoryHint: .isDirectory)
            }
            try fileSystem.createDirectory(at: folder)
            try fileSystem.writeAtomically(
                Data((note.body + "\n").utf8),
                to: folder.appending(component: note.title + ".md", directoryHint: .notDirectory))
        }
    }

    /// Every question asked in the three rankings, and every unrelated one as search shows it, with `settings`, and
    /// the cost with the memory while they were asked.
    private static func report(_ library: Prepared, settings: Retrieval.MeaningSettings) async throws -> Report {
        await library.retrieval.setMeaningSettings(settings)
        let asked = try await PeakMemory.measure(every: memoryInterval, reading: readMemory) {
            try await ask(library, settings: settings)
        }
        var report = asked.result
        report.cost = library.cost
        report.cost?.memorySearching = asked.highest
        return report
    }

    private static func ask(_ library: Prepared, settings: Retrieval.MeaningSettings) async throws -> Report {
        let retrieval = library.retrieval
        var report = Report(model: library.model, settings: settings)
        for question in questions {
            let workplace = question.insideSealed ? library.sealed : .everywhere
            let query = SearchQuery(text: question.text, limit: depth)
            let words = try await retrieval.search(query, from: workplace)
            let shown = try await retrieval.searchByMeaning(query, from: workplace, keyword: words)
            let own = try await retrieval.rankByMeaning(question.text, from: workplace, limit: depth)
            report.words.add(ranking: words.map(\.title), answers: question.answers, level: question.level)
            report.shown.add(ranking: shown.map(\.title), answers: question.answers, level: question.level)
            report.own.add(ranking: own.map(\.title), answers: question.answers, level: question.level)
        }
        for text in unrelatedQuestions {
            let query = SearchQuery(text: text, limit: depth)
            report.shown.addUnrelated(shown: try await retrieval.searchByMeaning(query, from: .everywhere).count)
            report.shownInsideSealed.addUnrelated(
                shown: try await retrieval.searchByMeaning(query, from: library.sealed).count)
        }
        return report
    }

    /// Short notes about everyday things the questions aren't about, made the same way every time.
    static func fillerNotes() -> [(title: String, text: String)] {
        // Nothing here is about the questions, and no word that carries meaning is shared with an unrelated
        // question (`RetrievalBenchmarkTests` checks it): a filler note that came up for either would be counted
        // wrongly.
        let topics: [(name: String, lines: [String])] = [
            (
                "Groceries",
                [
                    "Buy rice, onions and a bag of lemons.", "The market sells cheap apples on Saturdays.",
                    "We are out of olive oil and coffee filters.", "Get oat milk and a jar of honey.",
                ]
            ),
            (
                "Garden",
                [
                    "The roses want pruning before the frost.", "Water the basil every second evening.",
                    "Snails ate half of the lettuce again.", "Plant the tulip bulbs along the fence.",
                ]
            ),
            (
                "Flat",
                [
                    "The landlord will fix the dripping tap on Friday.", "Paint the hallway a lighter grey.",
                    "The fridge door no longer closes properly.", "Measure the window for new curtains.",
                ]
            ),
            (
                "Football",
                [
                    "Training moved to the indoor pitch this week.", "Our team lost two nil in the rain.",
                    "Bring shin pads and a spare pair of socks.", "The final is on the last Sunday of the month.",
                ]
            ),
            (
                "Money",
                [
                    "Rent is due on the first of the month.", "Cancel the streaming subscription I never use.",
                    "Put a little aside every week for a rainy day.", "The phone bill was higher than usual.",
                ]
            ),
            (
                "Music",
                [
                    "Practise the scales before the lesson.", "The concert tickets go on sale at noon.",
                    "Learn the chords for the new song on guitar.", "The choir sings carols in December.",
                ]
            ),
            (
                "Friends",
                [
                    "Ask Sam about the birthday dinner.", "Send photos from the weekend to the group.",
                    "Movie night at Alex's place on Thursday.", "Return the borrowed camping chairs.",
                ]
            ),
            (
                "Dentist",
                [
                    "Book a check-up for next month.", "Floss in the evening, not only in the morning.",
                    "The dentist moved to a new practice in town.", "Ask about whitening at the next appointment.",
                ]
            ),
            (
                "Car",
                [
                    "Renew the car insurance before it runs out.", "The windscreen wiper leaves streaks.",
                    "Apply for a parking permit for the new street.", "Get the oil changed at the garage.",
                ]
            ),
            (
                "Cleaning",
                [
                    "Descale the kettle and wipe the oven.", "Vacuum under the sofa this weekend.",
                    "Wash the bathroom mat on a hot cycle.", "Sort the cupboard under the sink.",
                ]
            ),
            (
                "Computer",
                [
                    "Back up the photos to the external drive.", "Install the system update tonight.",
                    "The keyboard's space bar sticks.", "Delete old downloads to free up room.",
                ]
            ),
            (
                "Laundry",
                [
                    "Dark clothes go on a cold wash.", "The new towels shed fluff in the dryer.",
                    "Iron the white shirt for Monday.", "Buy more pegs for the washing line.",
                ]
            ),
        ]
        return (0..<fillerCount).map { number in
            let topic = topics[number % topics.count]
            let first = topic.lines[(number / topics.count) % topic.lines.count]
            let second = topic.lines[(number / topics.count + 1 + number % 3) % topic.lines.count]
            return ("\(topic.name) \(number + 1)", "\(first) \(second)\n")
        }
    }
}
