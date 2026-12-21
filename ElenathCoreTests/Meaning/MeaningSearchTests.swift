import Foundation
import Testing

@testable import ElenathCore

/// Search by meaning fused with keyword search, and related notes, with the stand-in embedder: texts that
/// share words are close.
@Suite("Meaning: search and related notes")
struct MeaningSearchTests {
    private struct Library {
        let fixture: LibraryFixture
        let uni: Space
        let ideas: Space
        let indexer: Indexer
        let retrieval: Retrieval

        init(embedder: HashingEmbedder? = HashingEmbedder()) async throws {
            fixture = try await LibraryFixture()
            uni = try await fixture.space("Uni")
            ideas = try await fixture.space("Ideas")
            try fixture.write(
                "---\ntags: [physics]\n---\n# Rotation\n\nMomentum is conserved when no torque acts on a spinning wheel.\n",
                to: "Uni/Physics/Momentum.md")
            try fixture.write(
                "# Angular momentum\n\nAngular momentum and torque of a spinning wheel. See [[Momentum]].\n",
                to: "Uni/Physics/Angular.md")
            try fixture.write("# Bread\n\nFlour, water, salt and a slow rise overnight.\n", to: "Ideas/Bread.md")
            try fixture.write(
                "---\nkind: idea\n---\nA spinning wheel that keeps its momentum, as a toy.\n", to: "Ideas/Toy.md")
            indexer = fixture.indexer()
            retrieval = fixture.retrieval()
            await indexer.refreshAll()
            if let embedder {
                await indexer.setEmbedder(embedder)
                await retrieval.setEmbedder(embedder)
                await indexer.embedAll()
            }
        }

        func titles(_ text: String, _ build: (inout SearchQuery) -> Void = { _ in }) async throws -> [String] {
            var query = SearchQuery(text: text, limit: 20)
            build(&query)
            return try await retrieval.searchByMeaning(query, from: .everywhere).map(\.title)
        }
    }

    @Test("When every text looks somewhat alike, only what stands out comes out by meaning")
    func onlyWhatStandsOut() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.space("Uni")
        try fixture.write("Momentum of a spinning wheel is conserved.\n", to: "Uni/Momentum.md")
        let others = [
            "Bread": "Flour, water and salt, left to rise overnight.",
            "Lisbon": "Trams climb the hills above the river.",
            "Puppy": "Vaccinations at eight and twelve weeks.",
            "Garden": "Tomatoes want sun and a deep watering.",
            "Chess": "Control the centre and castle early.",
            "Coffee": "Grind just before brewing, two minutes steeping.",
            "Bikes": "Patch the inner tube, then check the tyre wall.",
            "Soup": "Lentils, carrots and cumin simmered slowly.",
            "Taxes": "Receipts kept in one folder until April.",
            "Choir": "Tenors breathe before the long phrase.",
        ]
        for (title, text) in others {
            try fixture.write(text + "\n", to: "Uni/\(title).md")
        }
        let indexer = fixture.indexer()
        let retrieval = fixture.retrieval()
        let embedder = HashingEmbedder(bias: 1.5)
        await indexer.refreshAll()
        await indexer.setEmbedder(embedder)
        await retrieval.setEmbedder(embedder)
        await indexer.embedAll()
        let query = SearchQuery(text: "spinning wheel conserved", limit: 20)
        // The default rule: closer than any bland background sentence, by a margin.
        #expect(try await retrieval.searchByMeaning(query, from: .everywhere).map(\.title) == ["Momentum"])
        // The stand-out rule finds the same here.
        await retrieval.setRelevance(.standOut(1.5))
        #expect(try await retrieval.searchByMeaning(query, from: .everywhere).map(\.title) == ["Momentum"])
        // Plain closeness with the minimum alone lets every unrelated note through: what this test guards.
        await retrieval.setMeaningSettings(Retrieval.MeaningSettings(relevance: .anyAboveMinimum))
        let everything = try await retrieval.searchByMeaning(query, from: .everywhere).map(\.title)
        #expect(everything.count == others.count + 1)
        // Centered on what every text shares, the minimum alone tells them apart again.
        await retrieval.setMeaningSettings(Retrieval.MeaningSettings(relevance: .anyAboveMinimum, isCentered: true))
        #expect(try await retrieval.searchByMeaning(query, from: .everywhere).map(\.title) == ["Momentum"])
        let momentum = NoteRef(
            container: .space(try #require(await fixture.catalog.spaces().first).id), path: ItemPath("Momentum.md")!)
        #expect(try await retrieval.related(to: momentum, from: .everywhere, limit: 5).isEmpty)
    }

    @Test("Centered closeness: the shared lean is taken away, and what texts share stays close")
    func centeredComparison() {
        let shared: [Float] = Array(repeating: 0.5, count: 4)
        func lean(_ own: [Float]) -> [Float] { VectorMath.normalized(zip(own, shared).map { $0 + $1 })! }
        let mean = VectorMath.mean([lean([1, 0, 0, 0]), lean([0, 1, 0, 0]), lean([0, 0, 1, 0]), lean([0, 0, 0, 1])])
        let query = lean([1, 0, 0, 0])
        let plain = Retrieval.Comparison(query: query, mean: nil)
        let centered = Retrieval.Comparison(query: query, mean: mean)
        // Unrelated texts look close as they are, not once centered.
        #expect(plain.similarity(lean([0, 1, 0, 0])) > 0.5)
        #expect(centered.similarity(lean([0, 1, 0, 0])) < 0)
        #expect(abs(centered.similarity(query) - 1) < 0.001)
        // A mean of another length is no mean.
        #expect(Retrieval.Comparison(query: query, mean: [1, 2]).similarity(query) == plain.similarity(query))
    }

    @Test("In a small workplace too, nothing unrelated comes out by meaning, and Related stays empty")
    func smallWorkplaces() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let shifts = try await fixture.space("Red Cross", sealed: true)
        try fixture.write("Bandages and gloves for the first aid kit.\n", to: "Red Cross/Kit.md")
        try fixture.write("The rota for the night shifts in March.\n", to: "Red Cross/Rota.md")
        try fixture.write("Radio channels for the harbour post.\n", to: "Red Cross/Radio.md")
        try fixture.write("Lentils and carrots for the soup.\n", to: "Inbox/Soup.md")
        try fixture.write("Call the bank about the card.\n", to: "Inbox/Bank.md")
        let indexer = fixture.indexer()
        let retrieval = fixture.retrieval()
        let embedder = HashingEmbedder(bias: 1.5)
        await indexer.refreshAll()
        await indexer.setEmbedder(embedder)
        await retrieval.setEmbedder(embedder)
        await indexer.embedAll()
        let query = SearchQuery(text: "spinning wheel conserved", limit: 20)
        for workplace: Workplace in [.space(shifts.id), .inbox] {
            #expect(try await retrieval.searchByMeaning(query, from: workplace).isEmpty, "\(workplace)")
        }
        let kit = NoteRef(container: .space(shifts.id), path: ItemPath("Kit.md")!)
        #expect(try await retrieval.related(to: kit, from: .space(shifts.id), limit: 5).isEmpty)
        // Under the old stand-out rule, on plain closeness, a workplace this small had no cut at all.
        await retrieval.setMeaningSettings(Retrieval.MeaningSettings(relevance: .standOut(1.5)))
        #expect(try await retrieval.searchByMeaning(query, from: .space(shifts.id)).count == 3)
    }

    @Test("A note found by meaning alone comes after every note found by words, and opens at its passage")
    func meaningHits() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        let query = SearchQuery(text: "spinning wheel toy", limit: 20)
        let hits = try await library.retrieval.searchByMeaning(query, from: .everywhere)
        let byWords = try await library.retrieval.search(query, from: .everywhere)
        #expect(!byWords.isEmpty)
        // The ones found by words come first, in their order.
        #expect(Array(hits.prefix(byWords.count)).map(\.item) == byWords.map(\.item))
        let byMeaning = hits.dropFirst(byWords.count)
        #expect(!byMeaning.isEmpty)
        for hit in byMeaning {
            // Nothing matched a word: no marks, no terms to select, and the passage it opens at.
            #expect(hit.snippet.marks.isEmpty)
            #expect(hit.matchedTerms.isEmpty)
            #expect(hit.range != nil)
            #expect(hit.kind != nil)
        }
        #expect(byWords.allSatisfy { $0.kind != nil })
        #expect(byWords.first { $0.title == "Toy" }?.kind == .idea)
    }

    @Test("The benchmark's own ranking: every note the workplace may read, closest first, with no threshold")
    func ownRanking() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        let question = "spinning wheel toy"
        let ranking = try await library.retrieval.rankByMeaning(question, from: .everywhere, limit: 20)
        // All four notes, the bread too, which shares no word with the question and which search leaves out.
        #expect(Set(ranking.map(\.title)) == ["Momentum", "Angular", "Bread", "Toy"])
        #expect(ranking.first?.title == "Toy")
        #expect(ranking.last?.title == "Bread")
        #expect(try await !library.titles(question).contains("Bread"))
        #expect(try await library.retrieval.rankByMeaning(question, from: .everywhere, limit: 2).count == 2)
        // Nothing a workplace may not read, and nothing without an embedder.
        #expect(try await library.retrieval.rankByMeaning(question, from: .inbox, limit: 20).isEmpty)
        await library.retrieval.setEmbedder(nil)
        #expect(try await library.retrieval.rankByMeaning(question, from: .everywhere, limit: 20).isEmpty)
    }

    @Test("A filter narrows meaning search before its limit, so the one note it allows is found")
    func filterBeforeLimit() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.space("Uni")
        for number in 1...30 {
            try fixture.write("Momentum of a spinning wheel, take \(number).\n", to: "Uni/Untagged \(number).md")
        }
        try fixture.write("---\ntags: [exam]\n---\nMomentum of a spinning wheel.\n", to: "Uni/Tagged.md")
        let indexer = fixture.indexer()
        let retrieval = fixture.retrieval()
        await indexer.refreshAll()
        await indexer.setEmbedder(HashingEmbedder())
        await retrieval.setEmbedder(HashingEmbedder())
        await indexer.embedAll()
        let query = SearchQuery(text: "spinning wheel momentum conserved", tag: "exam", limit: 5)
        #expect(try await retrieval.searchByMeaning(query, from: .everywhere).map(\.title) == ["Tagged"])
    }

    @Test("Related leaves out the notes linked to or from the note in any space the workplace reads")
    func relatedSkipsLinksAcrossSpaces() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        let angular = NoteRef(container: .space(library.uni.id), path: ItemPath("Physics/Angular.md")!)
        let before = try await library.retrieval.related(to: angular, from: .everywhere, limit: 10).map(\.title)
        #expect(before.contains("Toy"))
        try library.fixture.write(
            "# Angular momentum\n\nAngular momentum and torque of a spinning wheel. See [[Momentum]] and [[Ideas/Toy]].\n",
            to: "Uni/Physics/Angular.md")
        await library.indexer.refreshAll()
        await library.indexer.embedAll()
        let after = try await library.retrieval.related(to: angular, from: .everywhere, limit: 10).map(\.title)
        #expect(!after.contains("Toy"))
        #expect(!after.contains("Momentum"))
    }

    @Test("The stand-out cut: mean plus that many standard deviations, and nothing for too few scores")
    func standOutCut() {
        #expect(Retrieval.standOutCut([0.5, 0.6, 0.7], by: 1.5) == -.infinity)
        let scores: [Float] = [0.6, 0.6, 0.6, 0.6, 0.8, 0.8, 0.8, 0.8]
        #expect(abs(Retrieval.standOutCut(scores, by: 1.5) - (0.7 + 1.5 * 0.1)) < 0.0001)
        #expect(Retrieval.standOutCut(scores, by: 0) == -.infinity)
    }

    @Test func meaningFindsWhatEveryWordWouldMiss() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        // Keyword search wants every word; "conserved wheel momentum toy" is in no single note.
        let keyword = try await library.retrieval.search(
            SearchQuery(text: "conserved wheel momentum toy", limit: 20), from: .everywhere)
        #expect(keyword.isEmpty)
        let found = try await library.titles("conserved wheel momentum toy")
        #expect(Set(found.prefix(3)) == ["Momentum", "Toy", "Angular"])
        #expect(!found.contains("Bread"))
    }

    @Test func aNoteBothRankingsFindComesFirst() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        let found = try await library.titles("spinning wheel")
        #expect(found.count >= 3)
        // Every one has both words; the meaning ranking breaks the tie.
        #expect(Set(found) == ["Momentum", "Angular", "Toy"])
    }

    @Test func shortQuestionsAndNoEmbedderAreKeywordSearch() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        for text in ["sp", "", "Тест кириллицей"] {
            let query = SearchQuery(text: text, limit: 20)
            let keyword = try await library.retrieval.search(query, from: .everywhere)
            #expect(try await library.retrieval.searchByMeaning(query, from: .everywhere) == keyword, "\(text)")
        }
        let without = try await Library(embedder: nil)
        defer { without.fixture.remove() }
        let query = SearchQuery(text: "conserved wheel momentum toy", limit: 20)
        #expect(try await without.retrieval.searchByMeaning(query, from: .everywhere).isEmpty)
    }

    @Test func filtersHoldForMeaningToo() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        #expect(try await library.titles("conserved wheel momentum toy") { $0.kind = .idea } == ["Toy"])
        #expect(try await library.titles("conserved wheel momentum toy") { $0.tag = "physics" } == ["Momentum"])
        #expect(
            try await library.titles("conserved wheel momentum toy") { $0.space = library.ideas.id } == ["Toy"])
        let inFolder = try await library.titles("conserved wheel momentum toy") {
            $0.space = library.uni.id
            $0.folder = ItemPath("Physics")
        }
        #expect(Set(inFolder) == ["Momentum", "Angular"])
    }

    @Test func relatedNotesShareMeaningAndLeaveOutLinkedOnes() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        let toy = NoteRef(container: .space(library.ideas.id), path: ItemPath("Toy.md")!)
        let related = try await library.retrieval.related(to: toy, from: .everywhere, limit: 5).map(\.title)
        #expect(related.first == "Momentum" || related.first == "Angular")
        #expect(Set(related) == ["Momentum", "Angular"])
        #expect(!related.contains("Toy") && !related.contains("Bread"))

        // "Angular" links to "Momentum": neither is related to the other, they are linked already.
        let angular = NoteRef(container: .space(library.uni.id), path: ItemPath("Physics/Angular.md")!)
        let fromAngular = try await library.retrieval.related(to: angular, from: .everywhere, limit: 5).map(\.title)
        #expect(fromAngular == ["Toy"])
        let momentum = NoteRef(container: .space(library.uni.id), path: ItemPath("Physics/Momentum.md")!)
        #expect(try await library.retrieval.related(to: momentum, from: .everywhere, limit: 5).map(\.title) == ["Toy"])
        #expect(try await library.retrieval.related(to: toy, from: .everywhere, limit: 0).isEmpty)
    }

    @Test func relatedNotesFollowTheChangedText() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        let bread = NoteRef(container: .space(library.ideas.id), path: ItemPath("Bread.md")!)
        #expect(try await library.retrieval.related(to: bread, from: .everywhere, limit: 5).isEmpty)
        try library.fixture.write("Bread rises like a spinning wheel keeps its momentum.\n", to: "Ideas/Bread.md")
        try await library.indexer.update([ItemPath("Bread.md")!], in: .space(library.ideas.id))
        try await library.indexer.embed(.space(library.ideas.id))
        #expect(!(try await library.retrieval.related(to: bread, from: .everywhere, limit: 5)).isEmpty)
    }
}
