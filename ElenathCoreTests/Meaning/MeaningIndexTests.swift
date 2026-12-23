import Foundation
import Testing

@testable import ElenathCore

/// Chunks and vectors in the index: made once, made again only for what changed or when a model changes,
/// left waiting when no model reads their script, and never while paused.
@Suite("Meaning: vectors in the index")
struct MeaningIndexTests {
    /// What the embedder was asked.
    actor Recorder {
        var requested: [String] = []
        var embedded = 0
        var rested = 0

        func request(_ script: String) { requested.append(script) }
        func count(_ texts: Int) { embedded += texts }
        func rest() { rested += 1 }
    }

    struct RecordingEmbedder: Embedder {
        var base = HashingEmbedder()
        let recorder: Recorder

        func models() async -> [EmbeddingModel] { await base.models() }

        func vectors(for texts: [String], as role: TextRole, with model: EmbeddingModel) async throws -> [[Float]?] {
            await recorder.count(texts.count)
            return try await base.vectors(for: texts, as: role, with: model)
        }

        func requestModel(for script: String) async { await recorder.request(script) }
        func rest() async { await recorder.rest() }
    }

    private struct Setup {
        let fixture: LibraryFixture
        let indexer: Indexer
        let uni: Container
        let recorder = Recorder()

        init() async throws {
            fixture = try await LibraryFixture()
            uni = .space(try await fixture.space("Uni").id)
            try fixture.write(
                "# Torque\n\nTorque turns things.\n\n# Momentum\n\nMomentum is conserved.", to: "Uni/Physics.md")
            try fixture.write("Bread needs flour and water.", to: "Uni/Bread.md")
            indexer = fixture.indexer()
            await indexer.refreshAll()
        }

        func useEmbedder(_ base: HashingEmbedder = HashingEmbedder()) async {
            await indexer.setEmbedder(RecordingEmbedder(base: base, recorder: recorder))
        }
    }

    @Test func everyChunkGetsOneVectorAndOnlyChangedNotesGetNewOnes() async throws {
        let setup = try await Setup()
        defer { setup.fixture.remove() }
        await setup.useEmbedder()
        #expect(try await setup.indexer.embed(setup.uni) == 3)
        #expect(try await setup.indexer.embed(setup.uni) == 0)

        try setup.fixture.write("# Torque\n\nTorque turns things around an axis.", to: "Uni/Physics.md")
        try await setup.indexer.update([ItemPath("Physics.md")!], in: setup.uni)
        #expect(try await setup.indexer.embed(setup.uni) == 1)
        #expect(await setup.recorder.embedded == 4)
    }

    @Test("Saving a long note embeds only the passages that changed; a note renamed in Finder keeps its vectors")
    func unchangedPassagesKeepTheirVectors() async throws {
        let setup = try await Setup()
        defer { setup.fixture.remove() }
        await setup.useEmbedder()
        let sections = (1...50).map { "# Section \($0)\n\nThe paragraph of section \($0), about torque and turning." }
        try setup.fixture.write(sections.joined(separator: "\n\n"), to: "Uni/Long.md")
        try await setup.indexer.update([ItemPath("Long.md")!], in: setup.uni)
        #expect(try await setup.indexer.embed(setup.uni) == 53)
        let before = await setup.recorder.embedded

        // One paragraph in the middle changes; every passage after it moves in the text.
        var edited = sections
        edited[9] = "# Section 10\n\nA rewritten paragraph about angular momentum, longer than it was before."
        try setup.fixture.write(edited.joined(separator: "\n\n"), to: "Uni/Long.md")
        try await setup.indexer.update([ItemPath("Long.md")!], in: setup.uni)
        #expect(try await setup.indexer.embed(setup.uni) == 1)
        #expect(await setup.recorder.embedded == before + 1)

        // Renamed in Finder: the same text under a new name.
        try FileManager.default.moveItem(
            at: setup.fixture.url("Uni/Long.md"), to: setup.fixture.url("Uni/Longer.md"))
        await setup.indexer.refreshAll()
        #expect(try await setup.indexer.embed(setup.uni) == 0)
        #expect(await setup.recorder.embedded == before + 1)
    }

    @Test(
        "A save isn't held up while the model reads a batch, and a passage that changed meanwhile isn't given the old vector"
    )
    func savesDontWaitForTheModel() async throws {
        let setup = try await Setup()
        defer { setup.fixture.remove() }
        let gate = Gate()
        await setup.indexer.setEmbedder(GatedEmbedder(gate: gate))
        let pass = Task { try await setup.indexer.embed(setup.uni) }
        await gate.waitUntilEntered()

        // While the model holds the batch, the note changes and is saved.
        try setup.fixture.write("# Torque\n\nTorque turns things around an axis.", to: "Uni/Physics.md")
        let done = Flag()
        let saved = Task {
            try await setup.indexer.update([ItemPath("Physics.md")!], in: setup.uni)
            done.set()
        }
        var finished = false
        for _ in 0..<500 where !finished {
            try await Task.sleep(for: .milliseconds(10))
            finished = done.isSet
        }
        #expect(finished, "the save waited for the model")
        await gate.open()
        _ = try await pass.value
        _ = try await saved.value

        // The changed passage waits for a vector of its own; the old one wasn't stored on it.
        await setup.indexer.setEmbedder(HashingEmbedder())
        #expect(try await setup.indexer.embed(setup.uni) == 1)
    }

    @Test func aModelsNewRevisionMakesItsVectorsAgain() async throws {
        let setup = try await Setup()
        defer { setup.fixture.remove() }
        await setup.useEmbedder()
        #expect(try await setup.indexer.embed(setup.uni) == 3)
        await setup.useEmbedder(HashingEmbedder(revision: 2))
        #expect(try await setup.indexer.embed(setup.uni) == 3)
        #expect(try await setup.indexer.embed(setup.uni) == 0)
    }

    @Test func textWithoutAModelWaitsAndAsksForOne() async throws {
        let setup = try await Setup()
        defer { setup.fixture.remove() }
        try setup.fixture.write("Момент силы вращает тело.", to: "Uni/Physics in Russian.md")
        await setup.indexer.refreshAll()
        await setup.useEmbedder()
        #expect(try await setup.indexer.embed(setup.uni) == 3)
        #expect(await setup.recorder.requested == [Script.cyrillic])

        await setup.useEmbedder(HashingEmbedder(scripts: [Script.latin, Script.cyrillic]))
        #expect(try await setup.indexer.embed(setup.uni) == 1)
    }

    @Test func embeddingEverythingLetsTheModelsRest() async throws {
        let setup = try await Setup()
        defer { setup.fixture.remove() }
        await setup.useEmbedder()
        #expect(await setup.indexer.embedAll() == 3)
        #expect(await setup.recorder.rested == 1)
    }

    @Test func nothingIsEmbeddedWhilePaused() async throws {
        let setup = try await Setup()
        defer { setup.fixture.remove() }
        await setup.useEmbedder()
        await setup.indexer.pause()
        let indexer = setup.indexer
        let uni = setup.uni
        let running = Task { try await indexer.embed(uni) }
        try await Task.sleep(for: .milliseconds(400))
        #expect(await setup.recorder.embedded == 0)
        await indexer.resume()
        #expect(try await running.value == 3)
    }

    @Test func withoutAnEmbedderNothingHappens() async throws {
        let setup = try await Setup()
        defer { setup.fixture.remove() }
        #expect(try await setup.indexer.embed(setup.uni) == 0)
        #expect(await setup.indexer.embedAll() == 0)
    }
}

/// Opened once by the test; the embedder below waits for it.
actor Gate {
    private var entered = false
    private var isOpen = false
    private var enterWaiters: [CheckedContinuation<Void, Never>] = []
    private var openWaiters: [CheckedContinuation<Void, Never>] = []

    func enter() {
        entered = true
        enterWaiters.forEach { $0.resume() }
        enterWaiters = []
    }

    func waitUntilEntered() async {
        guard !entered else { return }
        await withCheckedContinuation { enterWaiters.append($0) }
    }

    func open() {
        isOpen = true
        openWaiters.forEach { $0.resume() }
        openWaiters = []
    }

    func waitUntilOpen() async {
        guard !isOpen else { return }
        await withCheckedContinuation { openWaiters.append($0) }
    }
}

/// A hashing embedder whose every reading waits at the gate, as a slow model would.
struct GatedEmbedder: Embedder {
    let gate: Gate
    var base = HashingEmbedder()

    func models() async -> [EmbeddingModel] { await base.models() }

    func vectors(for texts: [String], as role: TextRole, with model: EmbeddingModel) async throws -> [[Float]?] {
        await gate.enter()
        await gate.waitUntilOpen()
        return try await base.vectors(for: texts, as: role, with: model)
    }
}

/// Set once, read from any thread.
final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() {
        lock.withLock { value = true }
    }

    var isSet: Bool {
        lock.withLock { value }
    }
}

@Suite("What a save costs the index")
struct SaveCostTests {
    @Test("Passages waiting for a vector are found through an index of their own, not by reading every chunk")
    func waitingChunksIndex() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let folder = try TempFolder()
        defer { folder.remove() }
        let index = try SpaceIndex(url: folder.child("Uni.sqlite"), container: .inbox)
        let plans = [
            try index.queryPlan(
                "SELECT id FROM chunks WHERE vector IS NULL AND script IN (?) ORDER BY id LIMIT 16", [.text("Latn")]),
            try index.queryPlan("SELECT count(*) FROM chunks WHERE vector IS NULL AND script IN (?)", [.text("Latn")]),
            try index.queryPlan("SELECT DISTINCT script FROM chunks WHERE vector IS NULL"),
        ]
        for plan in plans {
            #expect(plan.contains { $0.contains("chunks_waiting") }, "\(plan)")
        }
    }

    @Test(
        "Writing a note's text keeps the paths version, so links aren't worked out again; adding, moving and removing change it"
    )
    func pathsVersion() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        try fixture.write("Torque.\n", to: "Uni/Lecture 7.md")
        let indexer = fixture.indexer()
        await indexer.refreshAll()
        let retrieval = fixture.retrieval()
        let first = try await retrieval.linkContextVersion(for: .space(uni.id))
        try fixture.write("Torque turns a wheel.\n", to: "Uni/Lecture 7.md")
        try await indexer.update([ItemPath("Lecture 7.md")!], in: .space(uni.id))
        #expect(try await retrieval.linkContextVersion(for: .space(uni.id)) == first)
        try fixture.write("Momentum.\n", to: "Uni/Lecture 8.md")
        try await indexer.update([ItemPath("Lecture 8.md")!], in: .space(uni.id))
        let added = try await retrieval.linkContextVersion(for: .space(uni.id))
        #expect(added != first)
        // The context itself follows: the new note can be linked to.
        let context = try await retrieval.linkContext(for: .space(uni.id), from: .space(uni.id))
        #expect(context.catalog.notes.map(\.title).sorted() == ["Lecture 7", "Lecture 8"])
        try FileManager.default.removeItem(at: fixture.url("Uni/Lecture 8.md"))
        try await indexer.update([ItemPath("Lecture 8.md")!], in: .space(uni.id))
        #expect(try await retrieval.linkContextVersion(for: .space(uni.id)) != added)
    }
}
