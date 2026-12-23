import Foundation
import Testing

@testable import ElenathCore

@Suite("The retrieval benchmark")
struct RetrievalBenchmarkTests {
    /// Every note and file of the benchmark's library that a question may be about, with the space it is in and its
    /// text: the demo's notes, the lecture's note from the calendar, the benchmark's notes, and the files' text.
    static let library: [(space: String, title: String, text: String)] = {
        var all = (DemoLibrary.notes + [DemoLibrary.lectureNote]).map { ($0.place, $0.title, $0.body) }
        all += RetrievalBenchmark.notes.map { ($0.space, $0.title, $0.body) }
        all.append(("Uni", DemoFiles.formulaSheetName, DemoFiles.formulaSheetPages.joined().joined(separator: "\n")))
        all.append(("Uni", DemoFiles.whiteboardName, DemoFiles.whiteboardLines.joined(separator: "\n")))
        return all
    }()

    static let sealedSpace = DemoLibrary.spaces.first(where: \.sealed)?.name

    @Test("The questions are as many as the brief asks, in every level, and a few are asked inside the sealed space")
    func size() {
        let questions = RetrievalBenchmark.questions
        #expect(questions.count >= 50)
        #expect(RetrievalBenchmark.unrelatedQuestions.count == 20)
        for level in RetrievalBenchmark.Level.allCases {
            #expect(questions.filter { $0.level == level }.count >= 20, "\(level)")
        }
        #expect(questions.filter { $0.level == .hard }.count * 3 >= questions.count)
        #expect(questions.filter(\.insideSealed).count >= 10)
        #expect(Set(questions.map(\.text)).count == questions.count)
        #expect(Set(RetrievalBenchmark.unrelatedQuestions).count == RetrievalBenchmark.unrelatedQuestions.count)
        #expect(questions.allSatisfy { !$0.answers.isEmpty })
        // Every title is unique, so a question can name its answers by title.
        let titles = Self.library.map(\.title) + RetrievalBenchmark.fillerNotes().map(\.title)
        #expect(Set(titles).count == titles.count)
    }

    @Test(
        "Each answer is a note or file in the sealed space for the questions asked there, in a space that mixes for the rest"
    )
    func answers() throws {
        let sealed = try #require(Self.sealedSpace)
        let places = Dictionary(uniqueKeysWithValues: Self.library.map { ($0.title, $0.space) })
        for question in RetrievalBenchmark.questions {
            for answer in question.answers {
                let place = try #require(places[answer], "\(answer)")
                #expect((place == sealed) == question.insideSealed, "\(question.text): \(answer)")
                #expect(place != "Inbox", "\(answer)")
            }
        }
    }

    @Test("Each question's level is the one the words it shares with its answers give")
    func levels() {
        let texts = Dictionary(uniqueKeysWithValues: Self.library.map { ($0.title, $0.title + "\n" + $0.text) })
        for question in RetrievalBenchmark.questions {
            let answers = question.answers.compactMap { texts[$0] }
            let shared = answers.map { BenchmarkWords.shared(question.text, $0) }
            #expect(
                BenchmarkWords.level(of: question.text, answers: answers) == question.level,
                "\(question.text): \(question.level), sharing \(shared)")
        }
    }

    @Test("The unrelated questions share no word with anything in the library, the filler notes included")
    func unrelated() {
        var texts = Self.library.flatMap { [$0.space, $0.title, $0.text] }
        texts += (DemoLibrary.notes + [DemoLibrary.lectureNote]).map(\.folder)
        texts += RetrievalBenchmark.notes.map(\.folder)
        texts += RetrievalBenchmark.fillerNotes().flatMap { [$0.title, $0.text] }
        let stems = texts.reduce(into: Set<String>()) { $0.formUnion(BenchmarkWords.stems(in: $1)) }
        // The stand-in embedder counts every word but a few function words, so it is checked on its own words too:
        // the sweep's test expects nothing to stand out for these questions.
        let words = Set(texts.flatMap(HashingEmbedder.words(in:)))
        for question in RetrievalBenchmark.unrelatedQuestions {
            let shared = BenchmarkWords.stems(in: question).filter { mine in
                stems.contains { BenchmarkWords.matches(mine, $0) }
            }
            #expect(shared.isEmpty, "\(question): \(shared.sorted())")
            #expect(Set(HashingEmbedder.words(in: question)).isDisjoint(with: words), "\(question)")
        }
    }

    @Test("The level rule compares stems: plurals, -ing, -ed and the start of a longer word count as one word")
    func wordRule() {
        #expect(BenchmarkWords.stem("spinning") == "spin")
        #expect(BenchmarkWords.stem("pulled") == BenchmarkWords.stem("pulls"))
        #expect(Set(["studies", "studied", "study"].map(BenchmarkWords.stem)).count == 1)
        #expect(BenchmarkWords.stem("matrices") == "matrix")
        #expect(BenchmarkWords.stem("falling") == "fall")
        #expect(BenchmarkWords.stem("bring") == "bring")
        #expect(BenchmarkWords.matches("talk", "talki"))
        #expect(!BenchmarkWords.matches("arm", "army"))
        #expect(BenchmarkWords.words(in: "How do I get to the yo-yo?") == ["yo", "yo"])
        #expect(
            BenchmarkWords.shared("Why does a skater spin with arms pulled in?", "The skater pulls her arms in") == [
                "arm", "pull", "skater",
            ])
        #expect(
            BenchmarkWords.level(of: "Books still to finish", answers: ["Six Easy Pieces, chapters 1 to 3"]) == .hard)
        #expect(BenchmarkWords.level(of: "A heavy box", answers: ["Pushing a heavy crate", "A box"]) == .medium)
        #expect(BenchmarkWords.level(of: "A heavy box", answers: ["A heavy box"]) == .easy)
    }

    @Test(
        "A run asks every question in the three rankings and every unrelated one, from everywhere and inside the seal")
    func run() async throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let embedder = HashingEmbedder()
        let report = try await RetrievalBenchmark.run(
            embedder: embedder, extractor: nil, in: folder.child("Benchmark"),
            now: Date(timeIntervalSince1970: 1_794_321_000))
        let count = RetrievalBenchmark.questions.count
        #expect(report.model == (await embedder.models()).first?.stamp)
        #expect(report.settings == Retrieval.defaultSettings)
        for score in [report.own, report.shown, report.words] {
            #expect(score.asked() == count)
            #expect(zip(score.entries, RetrievalBenchmark.questions).allSatisfy { $0.level == $1.level })
        }
        #expect(report.shown.strays.count == RetrievalBenchmark.unrelatedQuestions.count)
        #expect(report.shownInsideSealed.strays.count == RetrievalBenchmark.unrelatedQuestions.count)
        #expect(report.shownInsideSealed.asked() == 0)
        // The stand-in embedder knows words, not meaning: it ranks the answers of questions that share their words
        // far better than those of questions that don't. The real embedders are measured on a Mac.
        #expect(report.own.recall(at: 5, level: .easy) > report.own.recall(at: 5, level: .hard) + 0.3)
        // Words alone need every word of a question, so they find few answers.
        #expect(report.words.recall(at: 5) < report.own.recall(at: 5))
        // What it cost: the timed passages, and memory where it can be read.
        let cost = try #require(report.cost)
        #expect(cost.embeddingTime > .zero)
        let memory = [cost.memoryBefore, cost.memoryIndexing, cost.memorySearching]
        #if canImport(Darwin)
            #expect(memory.allSatisfy { ($0 ?? 0) > 1_048_576 })
        #else
            #expect(memory.allSatisfy { $0 == nil })
        #endif

        // The benchmark's notes are written where their questions say: the sealed space's in it, the rest in
        // spaces that mix.
        let root = folder.child("Benchmark/Library")
        for note in RetrievalBenchmark.notes {
            let path = [note.space, note.folder, note.title + ".md"].filter { !$0.isEmpty }.joined(separator: "/")
            #expect(FileManager.default.fileExists(atPath: root.appending(path: path).path), "\(path)")
        }
    }

    @Test(
        "A sweep reports each setting on one indexed copy; the minimum alone lets strays through, the default doesn't")
    func sweep() async throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let rules = [Retrieval.MeaningSettings(relevance: .anyAboveMinimum), Retrieval.defaultSettings]
        let reports = try await RetrievalBenchmark.sweep(
            settings: rules, embedder: HashingEmbedder(bias: 1.5), extractor: nil, in: folder.child("Sweep"),
            now: Date(timeIntervalSince1970: 1_794_321_000))
        #expect(reports.map(\.settings) == rules)
        let (open, cut) = (reports[0], reports[1])
        #expect(open.shown.straysPerUnrelatedQuestion > 0)
        #expect(open.shownInsideSealed.straysPerUnrelatedQuestion > 0)
        #expect(cut.shown.straysPerUnrelatedQuestion == 0)
        #expect(cut.shownInsideSealed.straysPerUnrelatedQuestion == 0)
        // The ranking by words doesn't depend on the settings.
        #expect(open.words == cut.words)
        // A model is judged at settings that keep to the stray limit: here the default, never the open one.
        #expect(open.strays > RetrievalBenchmark.strayLimit)
        #expect(RetrievalBenchmark.best(of: reports) == cut)
        // One indexing, so one time and one reading of its memory; each setting's questions read their own.
        let (first, second) = (try #require(open.cost), try #require(cut.cost))
        #expect(first.embeddingTime == second.embeddingTime)
        #expect(first.memoryBefore == second.memoryBefore && first.memoryIndexing == second.memoryIndexing)
        #if canImport(Darwin)
            #expect(first.memorySearching != nil && second.memorySearching != nil)
        #endif
    }

    @Test("An embedder without a model for the questions has no cost to report")
    func withoutModel() async throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let report = try await RetrievalBenchmark.run(
            embedder: HashingEmbedder(scripts: []), extractor: nil, in: folder.child("Benchmark"),
            now: Date(timeIntervalSince1970: 1_794_321_000))
        #expect(report.model == nil)
        #expect(report.cost == nil)
    }

    @Test("The filler notes are many, made the same way every time, and about none of the questions")
    func fillers() {
        let fillers = RetrievalBenchmark.fillerNotes()
        #expect(fillers.count == RetrievalBenchmark.fillerCount)
        #expect(Set(fillers.map(\.title)).count == fillers.count)
        #expect(RetrievalBenchmark.fillerNotes().map(\.text) == fillers.map(\.text))
        let words = [
            "spin", "inertia", "matrix", "star", "pendulum", "acid", "enzyme", "bleeding", "burn", "telescope",
        ]
        for (_, text) in fillers {
            #expect(!words.contains { text.lowercased().contains($0) }, "\(text)")
        }
    }

    @Test("A model that arrives after the first pass is used by the next one; until then its passages wait for it")
    func lateModel() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.space("Uni")
        try fixture.write("Angular momentum is conserved.\n", to: "Uni/Lecture 8.md")
        try fixture.write("Torque turns a wheel.\n", to: "Uni/Lecture 7.md")
        let embedder = LateEmbedder()
        let indexer = fixture.indexer()
        await indexer.setEmbedder(embedder)
        await indexer.refreshAll()
        #expect(await indexer.embedAll() == 0)
        #expect(await indexer.backlog() == IndexBacklog(passagesWithoutModel: 2))
        embedder.arrive()
        #expect(await indexer.backlog() == IndexBacklog(passagesWaiting: 2))
        #expect(await indexer.embedAll() == 2)
        #expect(await indexer.backlog() == IndexBacklog())
    }

    @Test("The backlog counts the files and passages still to do, and empties as they are done")
    func backlog() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.space("Uni")
        try fixture.write(FakeTextExtractor.pdf("The moment of inertia of a hoop"), to: "Uni/Torque.pdf")
        try fixture.write("Angular momentum is conserved.\n", to: "Uni/Lecture 8.md")
        let indexer = fixture.indexer()
        await indexer.setEmbedder(HashingEmbedder())
        await indexer.refreshAll()
        #expect(await indexer.backlog() == IndexBacklog(filesWaiting: 1, passagesWaiting: 1))
        await indexer.setTextExtractor(FakeTextExtractor())
        await indexer.readAllFiles()
        #expect(await indexer.backlog() == IndexBacklog(filesWaiting: 0, passagesWaiting: 2, filesRead: 1))
        await indexer.embedAll()
        #expect(await indexer.backlog() == IndexBacklog(filesRead: 1))
    }
}

/// An embedder whose model isn't on the Mac until `arrive()`, as when macOS delivers it after launch.
private final class LateEmbedder: Embedder, @unchecked Sendable {
    private let lock = NSLock()
    private var hasArrived = false
    private let inner = HashingEmbedder()

    func arrive() {
        lock.withLock { hasArrived = true }
    }

    func models() async -> [EmbeddingModel] {
        lock.withLock { hasArrived } ? await inner.models() : []
    }

    func vectors(for texts: [String], as role: TextRole, with model: EmbeddingModel) async throws -> [[Float]?] {
        try await inner.vectors(for: texts, as: role, with: model)
    }
}
