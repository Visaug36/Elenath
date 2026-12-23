import Foundation
import Testing

@testable import ElenathCore

/// Every text reaches the embedder with its role: what the index holds as passages, what is searched for as a
/// query. A model with prefixes reads the two differently, so a wrong role would quietly cost search by meaning.
@Suite("Meaning: a text's role")
struct TextRoleTests {
    /// Each text the embedder was given, with the role it came with.
    actor RoleLog {
        private(set) var seen: [(role: TextRole, text: String)] = []

        func add(_ texts: [String], as role: TextRole) {
            seen += texts.map { (role, $0) }
        }

        func texts(as role: TextRole) -> [String] {
            seen.filter { $0.role == role }.map(\.text)
        }
    }

    struct RoleRecordingEmbedder: Embedder {
        var base = HashingEmbedder()
        let log: RoleLog

        func models() async -> [EmbeddingModel] { await base.models() }

        func vectors(for texts: [String], as role: TextRole, with model: EmbeddingModel) async throws -> [[Float]?] {
            await log.add(texts, as: role)
            return try await base.vectors(for: texts, as: role, with: model)
        }
    }

    @Test("Notes are read as passages, questions as queries, and the background sentences as passages")
    func rolesReachTheEmbedder() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.space("Uni")
        try fixture.write("# Torque\n\nTorque turns a wheel around its axle.", to: "Uni/Physics.md")
        try fixture.write("# Bread\n\nFlour, water and salt, left to rise overnight.", to: "Uni/Bread.md")
        let log = RoleLog()
        let embedder = RoleRecordingEmbedder(log: log)
        let indexer = fixture.indexer()
        let retrieval = fixture.retrieval()
        await indexer.refreshAll()
        await indexer.setEmbedder(embedder)
        await retrieval.setEmbedder(embedder)
        await indexer.embedAll()

        let passagesIndexed = await log.texts(as: .passage)
        #expect(passagesIndexed.contains { $0.contains("Torque turns a wheel around its axle.") })
        #expect(passagesIndexed.contains { $0.contains("left to rise overnight") })
        #expect(await log.texts(as: .query).isEmpty)

        _ = try await retrieval.searchByMeaning(SearchQuery(text: "What makes a wheel spin?"), from: .everywhere)
        _ = try await retrieval.rankByMeaning("Which force turns an axle?", from: .everywhere, limit: 5)
        #expect(await log.texts(as: .query) == ["What makes a wheel spin?", "Which force turns an axle?"])
        // Search centers vectors on the background sentences' mean (the default settings), made as passages.
        let passages = await log.texts(as: .passage)
        #expect(Retrieval.defaultSettings.isCentered)
        #expect(Set(Retrieval.backgroundSentences).isSubset(of: Set(passages)))
        #expect(passages.count == passagesIndexed.count + Retrieval.backgroundSentences.count)
    }
}
