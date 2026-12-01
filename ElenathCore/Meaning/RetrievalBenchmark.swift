import Foundation

/// Questions about the demo library, each with the note or file it should find: how well search by meaning
/// works with this Mac's embedder, measured instead of assumed (CLAUDE.md, "The index"). The questions avoid the
/// words of what they should find, so keywords alone rarely find it. The library gets `fillerCount` notes about
/// other things, so "among the first five" means something and noise shows as it would in a real library.
/// The diagnostics report runs it; `sweep` compares embedders and relevance rules on the Mac and chose them.
public enum RetrievalBenchmark {
    public struct Question: Hashable, Sendable {
        public var text: String
        /// The title of the note, or the name of the file, that should be among the first results.
        public var expected: String
        /// Asked from inside the sealed space, a small workplace, instead of from everywhere.
        public var insideSealed = false
    }

    public struct Score: Hashable, Sendable {
        public var asked: Int
        public var found: Int
        /// The questions whose note or file wasn't among the first `topCount` results.
        public var missed: [String]
        /// Results found by meaning alone (not by words) for `questions`, in all: how much meaning adds.
        public var shown = 0
        /// Results found by meaning alone for `unrelatedQuestions` from everywhere, in all: noise, which should be
        /// none.
        public var noise = 0
        /// The same from small workplaces, the Inbox and the sealed space.
        public var smallNoise = 0
    }

    /// How far down the results the expected one may be.
    public static let topCount = 5
    /// Notes about other things added to the library's copy.
    public static let fillerCount = 240

    /// About notes and files in the demo's spaces that mix, asked from everywhere, and two about the sealed space,
    /// asked inside it. Invented, like the demo library.
    public static let questions: [Question] = [
        Question(text: "Why does a figure skater spin faster with her arms pulled in?", expected: "Lecture 8 notes"),
        Question(text: "What takes the place of mass for something that turns?", expected: "Lecture 7 notes"),
        Question(text: "When do I sit the physics test?", expected: "Pass Physics 1"),
        Question(text: "The yo-yo question I can't solve", expected: "Problem set 4"),
        Question(text: "Vectors a matrix only stretches", expected: "Eigenvalues"),
        Question(text: "Books still to finish", expected: "Reading list"),
        Question(text: "A tool that tidies away what I throw at it", expected: "Notes that file themselves"),
        Question(text: "Who explains which topic to the others", expected: "Study group app"),
        Question(text: "Finding the Pole Star from home", expected: "Night sky photos"),
        Question(text: "Inertia of a ring around its centre", expected: "Formula sheet.pdf"),
        Question(
            text: "What to do when a wound won't stop", expected: "Session 3 - Bleeding and shock", insideSealed: true),
        Question(text: "What to pack before going on duty", expected: "Equipment checklist", insideSealed: true),
    ]

    /// Questions about things neither the demo library nor the filler notes touch (no food, pets, travel, health,
    /// sport or chores, which everyday notes are about): whatever meaning search shows for them is noise.
    public static let unrelatedQuestions = [
        "How do volcanoes erupt?",
        "When did the Roman Empire fall?",
        "Which chess opening suits a beginner?",
        "How are glaciers formed?",
        "When were the pyramids of Giza built?",
    ]

    /// Writes the demo library into `folder` (empty, or not there yet), indexes it with `embedder`, and with
    /// `extractor` for its files, asks every question by meaning, and scores the answers with the default
    /// relevance. Nothing outside `folder` is read or written.
    public static func run(
        embedder: any Embedder, extractor: (any TextExtractor)?, in folder: URL, now: Date = Date()
    ) async throws -> Score {
        let library = try await prepare(embedder: embedder, extractor: extractor, in: folder, now: now)
        return try await score(library)
    }

    /// The score for each of `settings`, on one indexed copy of the demo library: what chose the defaults.
    public static func sweep(
        settings: [Retrieval.MeaningSettings], embedder: any Embedder, extractor: (any TextExtractor)?,
        in folder: URL, now: Date = Date()
    ) async throws -> [(settings: Retrieval.MeaningSettings, score: Score)] {
        let library = try await prepare(embedder: embedder, extractor: extractor, in: folder, now: now)
        var scores: [(settings: Retrieval.MeaningSettings, score: Score)] = []
        for each in settings {
            await library.retrieval.setMeaningSettings(each)
            scores.append((each, try await score(library)))
        }
        return scores
    }

    private struct Prepared {
        var retrieval: Retrieval
        var sealed: Workplace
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
        await indexer.embedAll()
        let retrieval = Retrieval(indexDirectory: index, spaces: { await catalog.spaces() })
        await retrieval.setEmbedder(embedder)
        let sealed = snapshot.spaces.first(where: \.isSealed).map { Workplace.space($0.id) } ?? .inbox
        return Prepared(retrieval: retrieval, sealed: sealed)
    }

    private static func score(_ library: Prepared) async throws -> Score {
        var score = Score(asked: 0, found: 0, missed: [])
        for question in questions {
            score.asked += 1
            let workplace = question.insideSealed ? library.sealed : .everywhere
            let hits = try await library.retrieval.searchByMeaning(
                SearchQuery(text: question.text, limit: topCount), from: workplace)
            if hits.prefix(topCount).contains(where: { $0.title == question.expected }) {
                score.found += 1
            } else {
                score.missed.append(question.text)
            }
            score.shown += try await meaningOnly(question.text, library.retrieval, from: workplace)
        }
        for question in unrelatedQuestions {
            score.noise += try await meaningOnly(question, library.retrieval, from: .everywhere)
            score.smallNoise += try await meaningOnly(question, library.retrieval, from: .inbox)
            score.smallNoise += try await meaningOnly(question, library.retrieval, from: library.sealed)
        }
        return score
    }

    /// How many results meaning search adds to those by words.
    private static func meaningOnly(
        _ text: String, _ retrieval: Retrieval, from workplace: Workplace
    ) async throws -> Int {
        let query = SearchQuery(text: text, limit: 50)
        let byWords = Set(try await retrieval.search(query, from: workplace).map(\.item))
        return try await retrieval.searchByMeaning(query, from: workplace).filter { !byWords.contains($0.item) }
            .count
    }

    /// Short notes about everyday things the questions aren't about, made the same way every time.
    static func fillerNotes() -> [(title: String, text: String)] {
        // Nothing here is about the questions, nor about the unrelated ones (volcanoes, Rome, chess, glaciers,
        // pyramids), and no word that carries meaning is shared with an unrelated question: a filler note that
        // came up for either would be counted wrongly.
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
