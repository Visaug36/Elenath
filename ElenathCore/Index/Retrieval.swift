import Foundation

/// A note as a query returns it.
public struct NoteHit: Hashable, Sendable {
    public var note: NoteRef
    public var title: String
    public var kind: NoteKind
    /// The first lines of the note as one line of plain text.
    public var preview: String
    public var modified: Date?
    public var created: Date?
}

/// Text with the stretches that matched a search.
public struct MarkedText: Hashable, Sendable {
    public var text: String
    /// In UTF-16 units of `text`.
    public var marks: [NSRange]

    public init(text: String, marks: [NSRange] = []) {
        self.text = text
        self.marks = marks
    }
}

public struct SearchQuery: Hashable, Sendable {
    /// The words to find. Empty means: everything the filters leave.
    public var text: String
    /// Only this space, when the workplace may read it.
    public var space: SpaceID?
    /// Only this folder and what is inside it. It is a folder of the workplace's own space, or of
    /// `space`.
    public var folder: ItemPath?
    public var tag: String?
    public var kind: NoteKind?
    public var modifiedAfter: Date?
    public var modifiedBefore: Date?
    public var limit: Int

    public init(
        text: String, space: SpaceID? = nil, folder: ItemPath? = nil, tag: String? = nil, kind: NoteKind? = nil,
        modifiedAfter: Date? = nil, modifiedBefore: Date? = nil, limit: Int = 50
    ) {
        self.text = text
        self.space = space
        self.folder = folder
        self.tag = tag
        self.kind = kind
        self.modifiedAfter = modifiedAfter
        self.modifiedBefore = modifiedBefore
        self.limit = limit
    }
}

public struct SearchHit: Hashable, Sendable {
    public enum Item: Hashable, Sendable {
        case note(NoteRef)
        /// A file that isn't a note, in a container's folder (attachments included), found by its name or its text.
        case file(Container, ItemPath)
        /// A file in an event's folder, found in the index of the event's home space: the path is relative to the
        /// calendar folder, and the hit opens the event's folder.
        case eventFile(Container, EventLink, ItemPath)
    }

    public var item: Item
    public var title: String
    public var snippet: MarkedText
    /// The words that were looked for, so the note can be opened at the first of them.
    public var matchedTerms: [String]
    public var modified: Date?
    /// The PDF page the match is on.
    public var page: Int? = nil
    /// A note's kind, for its symbol.
    public var kind: NoteKind? = nil
    /// Where a match by meaning is: its chunk, in UTF-16 units of the note's body (or of the PDF page's text). A
    /// note found by meaning opens there.
    public var range: NSRange? = nil
}

/// A link to a note, from another note.
public struct Backlink: Hashable, Sendable {
    public var source: NoteHit
    /// Where the link is in the source's body, in UTF-16 units.
    public var range: NSRange
    /// The line the link is on.
    public var context: String
}

public struct TagCount: Hashable, Sendable {
    /// The tag as it was first written, without "#".
    public var tag: String
    /// How many notes have it.
    public var count: Int
}

public struct TaskHit: Hashable, Sendable {
    public var note: NoteHit
    public var text: String
    /// Where the task's box is in the note's body, in UTF-16 units.
    public var location: Int
}

/// A place something can be filed: a space, with its folders unless it is sealed.
public struct FilingDestination: Hashable, Sendable {
    public var space: SpaceID
    public var name: String
    public var description: String
    public var keywords: [String]
    public var isSealed: Bool
    /// The space's folders. Always empty for a sealed space: only its name, description and keywords
    /// are known outside it.
    public var folders: [ItemPath]
}

/// What links in one container can resolve to: the notes its reach allows, and the names of the spaces
/// in that reach.
public struct LinkContext: Sendable {
    public var catalog: TitleCatalog
    public var spaceNames: [SpaceID: String]

    public var resolver: LinkResolver {
        LinkResolver(catalog: catalog, spaceNames: spaceNames)
    }

    /// The context once `old` has become `new`, for `LinkRewriter`.
    public func moving(_ old: NoteRef, to new: NoteRef) -> LinkContext {
        LinkContext(catalog: catalog.replacing(old, with: new), spaceNames: spaceNames)
    }

    /// The context once a note has left it: moved to where these links can't reach, or deleted.
    public func removing(_ note: NoteRef) -> LinkContext {
        var copy = self
        copy.catalog.remove(note)
        return copy
    }

    /// The context once a space has another name, for links written as `[[Space/Title]]`.
    public func renaming(_ space: SpaceID, to name: String) -> LinkContext {
        var copy = self
        if copy.spaceNames[space] != nil {
            copy.spaceNames[space] = name
        }
        return copy
    }
}

/// The only way to read the index, and the choke point of sealing (docs/ARCHITECTURE.md).
///
/// Every query names the `Workplace` it is asked from. `Retrieval` builds the `Reach` itself, from the
/// spaces as they are at that moment, and opens only the databases that reach allows: a caller can't
/// hand it a wider one. Queries about one note use the note's own container as the workplace.
///
/// So a sealed space's notes, tags, tasks, file names and folder names come out only when the question
/// is asked from inside that space, and nothing else comes out there. Every query takes the workplace it
/// is asked from, also those about one note: asked about a note the workplace may not read, a query
/// answers with nothing, so a caller that passes the wrong note can't reach across a seal. `SealingLeakTests` plants marker
/// words and checks every query below; `scripts/check-rules.sh` fails when a query is missing there.
public actor Retrieval {
    private static let log = CoreLog(category: "Retrieval")
    private let indexDirectory: URL
    private let spaces: @Sendable () async -> [Space]
    /// Where each event's files may be found now (`CalendarReach.eventHomeSpaces`); nil while there is no
    /// calendar to ask, and then no event file is found at all.
    private let eventHomes: @Sendable () async -> [UUID: SpaceID]?
    private var indexes: [Container: SpaceIndex] = [:]
    private var contexts: [Set<Container>: CachedContext] = [:]
    private var embedder: (any Embedder)?
    /// Each index's vectors of one model, with the index's chunk version they were read at.
    private var vectors: [VectorKey: CachedVectors] = [:]

    private struct VectorKey: Hashable {
        var container: Container
        var model: String
    }

    private struct CachedVectors {
        var version: Int64
        var vectors: [ChunkVector]
    }

    /// The least closeness that can count (the dot product of normalized vectors), whatever `relevance` says.
    public static let minimumSimilarity: Float = 0.35
    /// Fewer chunks than this tell too little to say what stands out (`Relevance.standOut`).
    static let standOutMinimumCount = 8
    /// Reciprocal rank fusion's constant: a hit's score is the sum of weight / (k + rank) over the rankings.
    static let fusionConstant = 60.0
    /// The meaning list's weight: under the words' for any of `SearchQuery.limit`'s ranks (0.5 / 61 < 1 / 120).
    static let meaningWeight = 0.5

    private struct CachedContext {
        var versions: [Container: String]
        var context: LinkContext
    }

    /// - Parameters:
    ///   - indexDirectory: Where this library's databases are: `Index/<library id>` in Elenath's container.
    ///   - spaces: The library's spaces as they are now, sealed or not.
    ///   - eventHomes: Where each event's files may be found now, by event: an event file is found only in the
    ///     space of its event's home as it is at the moment of the query, whatever the index still holds. The
    ///     default finds no event file anywhere.
    public init(
        indexDirectory: URL, spaces: @escaping @Sendable () async -> [Space],
        eventHomes: @escaping @Sendable () async -> [UUID: SpaceID]? = { nil }
    ) {
        self.eventHomes = eventHomes
        self.indexDirectory = indexDirectory
        self.spaces = spaces
    }

    // MARK: - Search

    /// Notes that have every word of the query, best match first. Titles count most. The last word may
    /// be the start of a word, for search as you type. When words alone find little, text that merely
    /// contains the letters is found too, and files by their names.
    public func search(_ query: SearchQuery, from workplace: Workplace) async throws -> [SearchHit] {
        let terms = SearchTerms(query.text)
        let homes = await eventHomes()
        var ranked: [(hit: SearchHit, rank: Double)] = []
        var loose: [SearchHit] = []
        var files: [SearchHit] = []
        for index in try await readable(from: workplace) {
            guard let filter = Retrieval.filter(for: query, in: index.container, from: workplace) else { continue }
            guard let match = terms.fullTextQuery else {
                for row in try index.notes(filter: filter, limit: query.limit) {
                    let note = Retrieval.hit(row, in: index.container)
                    var hit = SearchHit(
                        item: .note(note.note), title: note.title, snippet: MarkedText(text: note.preview),
                        matchedTerms: [], modified: note.modified)
                    hit.kind = note.kind
                    ranked.append((hit, 0))
                }
                continue
            }
            var found = Set<ItemPath>()
            for row in try index.search(match: match, filter: filter, limit: query.limit) {
                found.insert(row.note.path)
                var hit = SearchHit(
                    item: .note(NoteRef(container: index.container, path: row.note.path)), title: row.note.title,
                    snippet: KeywordSnippet.make(of: row.text, words: terms.words), matchedTerms: terms.words,
                    modified: row.note.modified)
                hit.kind = row.note.kind
                ranked.append((hit, row.rank))
            }
            // Files by the words of a page, ranked with the notes.
            var foundFiles = Set<Int64>()
            for row in try index.searchFiles(match: match, filter: filter, limit: query.limit) {
                let snippet = KeywordSnippet.make(of: row.text, words: terms.words)
                guard
                    let hit = Retrieval.hit(
                        row.file, in: index.container, snippet: snippet, terms: terms.words, homes: homes)
                else { continue }
                foundFiles.insert(row.file.id)
                ranked.append((Retrieval.onPage(row.page, hit), row.rank))
            }
            if found.count + foundFiles.count < query.limit {
                for (row, body) in try index.searchSubstrings(terms.substringWords, filter: filter, limit: query.limit)
                where !found.contains(row.path) {
                    var hit = SearchHit(
                        item: .note(NoteRef(container: index.container, path: row.path)), title: row.title,
                        snippet: Retrieval.snippet(of: body, around: terms.words), matchedTerms: terms.words,
                        modified: row.modified)
                    hit.kind = row.kind
                    loose.append(hit)
                }
                for row in try index.searchFileSubstrings(terms.substringWords, filter: filter, limit: query.limit)
                where !foundFiles.contains(row.file.id) {
                    let snippet = Retrieval.snippet(of: row.text, around: terms.words)
                    guard
                        let hit = Retrieval.hit(
                            row.file, in: index.container, snippet: snippet, terms: terms.words, homes: homes)
                    else { continue }
                    foundFiles.insert(row.file.id)
                    loose.append(Retrieval.onPage(row.page, hit))
                }
            }
            for file in try index.files(named: terms.words.map(NameSanitizer.key), filter: filter, limit: query.limit)
            where !foundFiles.contains(file.id) {
                let snippet = MarkedText(text: file.path.folder.description)
                if let hit = Retrieval.hit(
                    file, in: index.container, snippet: snippet, terms: terms.words, homes: homes)
                {
                    files.append(hit)
                }
            }
        }
        ranked.sort { first, second in
            if first.rank != second.rank {
                return first.rank < second.rank
            }
            return Retrieval.isNewer(first.hit.modified, than: second.hit.modified)
        }
        loose.sort { Retrieval.isNewer($0.modified, than: $1.modified) }
        files.sort { Retrieval.isNewer($0.modified, than: $1.modified) }
        return Array((ranked.map(\.hit) + loose + files).prefix(query.limit))
    }

    /// The filter `query` puts on one container's notes, or nil when the query leaves the container out: another
    /// space than the one named, or a folder that belongs to another space.
    private static func filter(
        for query: SearchQuery, in container: Container, from workplace: Workplace
    )
        -> IndexFilter?
    {
        if let space = query.space, container != .space(space) {
            return nil
        }
        var filter = IndexFilter(
            tag: query.tag, kind: query.kind, modifiedAfter: query.modifiedAfter, modifiedBefore: query.modifiedBefore)
        if let folder = query.folder, !folder.isRoot {
            // A folder belongs to one space: the one named, or the one the user is in.
            let owner: Container?
            if let space = query.space {
                owner = .space(space)
            } else if case .space(let id) = workplace {
                owner = .space(id)
            } else {
                owner = workplace == .inbox ? .inbox : nil
            }
            guard container == owner else { return nil }
            filter.folder = folder
        }
        return filter
    }

    // MARK: - Meaning

    /// The embedder whose vectors meaning search and related notes use; nil leaves them out.
    public func setEmbedder(_ embedder: (any Embedder)?) {
        self.embedder = embedder
        vectors = [:]
    }

    /// `search(_:from:)`'s keyword ranking fused with a meaning ranking: the question's vector against every
    /// chunk the workplace may read, best chunk per note or file, only those that pass `relevance` and the
    /// query's filters, fused by reciprocal rank fusion with half the weight of the words (`fused`). Keyword only
    /// for a question of fewer than three characters or one no model reads, and without an embedder.
    ///
    /// `keyword`: what `search(query, from: workplace)` just returned, when the caller has it (search shows the
    /// words first), so the words aren't looked up twice. Only its hits the workplace may read are kept.
    public func searchByMeaning(
        _ query: SearchQuery, from workplace: Workplace, keyword given: [SearchHit]? = nil
    ) async throws -> [SearchHit] {
        let keyword: [SearchHit]
        if let given {
            let reach = Reach(workplace: workplace, spaces: await spaces())
            keyword = given.filter { reach.allows(Retrieval.container(of: $0.item)) }
        } else {
            keyword = try await search(query, from: workplace)
        }
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3, let embedder else { return keyword }
        guard let model = embedder.model(for: text, among: await embedder.models()),
            let vector = try await embedder.vectors(for: [text], as: .query, with: model).first ?? nil
        else { return keyword }
        var searched: [(index: SpaceIndex, filter: IndexFilter)] = []
        for index in try await readable(from: workplace) {
            if let filter = Retrieval.filter(for: query, in: index.container, from: workplace) {
                searched.append((index, filter))
            }
        }
        let comparison = try await comparison(with: vector, model: model)
        let threshold = try await threshold(for: comparison, model: model)
        let matches = try bestChunks(
            in: searched.map(\.index), model: model, comparing: comparison, threshold: threshold, skipping: [:])
        let homes = await eventHomes()
        var scored: [(score: Float, hit: SearchHit)] = []
        for (index, filter) in searched {
            scored += try Retrieval.hits(
                for: matches[ObjectIdentifier(index)] ?? [], in: index, filter: filter, limit: query.limit,
                homes: homes)
        }
        scored.sort { $0.score > $1.score }
        return Retrieval.fused(keyword, scored.prefix(query.limit).map(\.hit), limit: query.limit)
    }

    /// For the benchmark (`RetrievalBenchmark`): every note and file the workplace may read, by its closest chunk to
    /// `text`, best first, with no threshold and no words: how the embedder alone ranks them, compared as `settings`
    /// say (centered or not). Equal scores keep the title order. Empty without an embedder or a model for `text`.
    public func rankByMeaning(_ text: String, from workplace: Workplace, limit: Int) async throws -> [SearchHit] {
        guard let embedder, limit > 0, let model = embedder.model(for: text, among: await embedder.models()),
            let vector = try await embedder.vectors(for: [text], as: .query, with: model).first ?? nil
        else { return [] }
        let readable = try await readable(from: workplace)
        let comparison = try await comparison(with: vector, model: model)
        let matches = try bestChunks(
            in: readable, model: model, comparing: comparison, threshold: .fixed(-.infinity), skipping: [:])
        let homes = await eventHomes()
        var scored: [(score: Float, hit: SearchHit)] = []
        for index in readable {
            scored += try Retrieval.hits(
                for: matches[ObjectIdentifier(index)] ?? [], in: index, filter: IndexFilter(), limit: limit,
                homes: homes)
        }
        return scored.sorted { first, second in
            first.score != second.score ? first.score > second.score : first.hit.title < second.hit.title
        }.prefix(limit).map(\.hit)
    }

    /// Notes and files about the same things as `note`, best first: those with chunks close to the note's own (the
    /// mean of its chunks' vectors) that pass `relevance`, leaving out the note, the notes it links to or that link
    /// to it in any space the workplace reads, and the files it links to or embeds. Each hit's snippet is its
    /// closest chunk. Only from containers the workplace may read, and nothing for a note it may not.
    public func related(to note: NoteRef, from workplace: Workplace, limit: Int) async throws -> [SearchHit] {
        guard let embedder, limit > 0, await allows(note.container, from: workplace) else { return [] }
        let readable = try await readable(from: workplace)
        guard let home = readable.first(where: { $0.container == note.container }),
            let rowID = try home.rowID(of: note.path)
        else { return [] }
        let skipping = try await linkedRows(of: note, rowID: rowID, in: home, readable: readable, from: workplace)
        let homes = await eventHomes()
        var best: [SearchHit.Item: (score: Float, hit: SearchHit)] = [:]
        for model in await embedder.models() {
            let own = try cachedVectors(home, model: model).filter { $0.note == rowID }.map(\.vector)
            guard let mean = VectorMath.mean(own).flatMap(VectorMath.normalized) else { continue }
            let comparison = try await comparison(with: mean, model: model)
            let threshold = try await threshold(for: comparison, model: model)
            let matches = try bestChunks(
                in: readable, model: model, comparing: comparison, threshold: threshold, skipping: skipping)
            for index in readable {
                for (score, hit) in try Retrieval.hits(
                    for: matches[ObjectIdentifier(index)] ?? [], in: index, filter: IndexFilter(), limit: limit,
                    homes: homes)
                where score > (best[hit.item]?.score ?? -1) {
                    best[hit.item] = (score, hit)
                }
            }
        }
        return best.values.sorted { first, second in
            first.score != second.score ? first.score > second.score : first.hit.title < second.hit.title
        }.prefix(limit).map(\.hit)
    }

    /// What `related` leaves out, by index: the note itself and the files it links to (in its own index), and the
    /// notes it links to or that link to it, wherever they are among the indexes the workplace reads.
    private func linkedRows(
        of note: NoteRef, rowID: Int64, in home: SpaceIndex, readable: [SpaceIndex], from workplace: Workplace
    ) async throws -> [ObjectIdentifier: (notes: Set<Int64>, files: Set<Int64>)] {
        var skipping: [ObjectIdentifier: (notes: Set<Int64>, files: Set<Int64>)] = [:]
        skipping[ObjectIdentifier(home)] = (
            try home.linkedRows(around: rowID).union([rowID]), try home.linkedFileRows(of: rowID)
        )
        var linked = Set(try await backlinks(to: note, from: workplace).map(\.source.note))
        let resolver = try await linkContext(for: note.container, from: workplace).resolver
        for link in try home.linkTargets(ofRow: rowID) {
            let resolution: LinkResolution
            if link.isMarkdown {
                resolution = resolver.resolve(markdownDestination: link.target, from: note)
            } else {
                resolution = resolver.resolve(
                    WikiLink(target: link.target, heading: link.heading, isEmbed: link.isEmbed), from: note)
            }
            if case .resolved(let target) = resolution {
                linked.insert(target)
            }
        }
        for index in readable {
            for other in linked where other.container == index.container {
                if let row = try index.rowID(of: other.path) {
                    skipping[ObjectIdentifier(index), default: ([], [])].notes.insert(row)
                }
            }
        }
        return skipping
    }

    /// What a chunk belongs to.
    private enum ChunkOwner: Hashable {
        case note(Int64)
        case file(Int64)
    }

    private typealias ChunkMatch = (owner: ChunkOwner, chunk: ChunkVector, score: Float)

    // MARK: - Relevance

    /// How a match by meaning is told from a closeness that means nothing. Contextual embeddings make most texts
    /// look fairly close to each other, so `minimumSimilarity` alone lets everything through.
    public enum Relevance: Hashable, Sendable {
        /// `minimumSimilarity` alone.
        case anyAboveMinimum
        /// At least this many standard deviations above the mean closeness of every chunk the question may read
        /// (`standOutCut`); grows with the library, so it lets a share of a big one through.
        case standOut(Float)
        /// Closer to the question than any of `backgroundSentences` is, by at least this margin: the same bar in a
        /// library of five notes or of five thousand.
        case aboveBackground(Float)
    }

    /// How vectors are compared and which matches count. `RetrievalBenchmark.sweep` measures each on the real
    /// embedders (CLAUDE.md, "Phase 5 as built").
    public struct MeaningSettings: Hashable, Sendable, CustomStringConvertible {
        public var relevance: Relevance
        /// Whether what every text shares (the mean of `backgroundSentences`' vectors) is taken away before
        /// comparing: contextual embeddings point mostly the same way, which makes every text look close.
        public var isCentered: Bool
        /// The least closeness that can count, whatever `relevance` says.
        public var minimum: Float

        public init(relevance: Relevance, isCentered: Bool = false, minimum: Float = Retrieval.minimumSimilarity) {
            self.relevance = relevance
            self.isCentered = isCentered
            self.minimum = minimum
        }

        public var description: String {
            "\(relevance)\(isCentered ? " centered" : ""), at least \(minimum)"
        }
    }

    /// What search by meaning and Related use, chosen in phase 5 with `RetrievalBenchmark.sweep` on the macOS 26
    /// runner's contextual embedder (CLAUDE.md, "Phase 5 as built"): centered, standing out by two standard
    /// deviations, at least 0.35. On phase 6's benchmark, on the macOS 27 runner, search shows an answer among the
    /// first five for 34% of the questions, with 4 stray results per unrelated question. Tuned again with the model
    /// phase 6 chooses.
    public static let defaultSettings = MeaningSettings(relevance: .standOut(2), isCentered: true, minimum: 0.35)
    private var settings = Retrieval.defaultSettings
    /// The background sentences' vectors, by model.
    private var backgrounds: [String: [[Float]]] = [:]

    /// Bland sentences about nothing in particular: how close an unrelated text can come to a question.
    static let backgroundSentences = [
        "The meeting was moved to Tuesday afternoon.", "Please remember to close the window before leaving.",
        "It rained for most of the day.", "This is a short note with a few words in it.",
        "The file was saved a little earlier.", "We will talk about it again next week.",
        "Some of the items on the list are done.", "The shop on the corner opens at nine.",
        "There is more to say about this later.", "She sent a message to say she would be late.",
        "The train was ten minutes late this morning.", "Here are a few things to keep in mind.",
        "I wrote this down so I would not forget it.", "The weather should be better tomorrow.",
        "Thanks for the help with this yesterday.", "Let me know what you think about it.",
        "Most of the work is finished now.", "The numbers are in the table below.",
        "Call back when you have a moment.", "Nothing much happened over the weekend.",
    ]

    /// For the benchmark and tests: how vectors are compared and matches judged (`defaultSettings`).
    func setMeaningSettings(_ settings: MeaningSettings) {
        self.settings = settings
    }

    /// For tests: `setMeaningSettings` with only the relevance changed.
    func setRelevance(_ relevance: Relevance) {
        settings.relevance = relevance
    }

    /// How close a chunk must be, by `settings`.
    private func threshold(for comparison: Comparison, model: EmbeddingModel) async throws -> Threshold {
        switch settings.relevance {
        case .anyAboveMinimum:
            return .fixed(settings.minimum)
        case .standOut(let deviations):
            return .standOut(deviations)
        case .aboveBackground(let margin):
            let background = try await backgroundVectors(for: model)
            guard let closest = background.map(comparison.similarity).max() else {
                return .fixed(settings.minimum)
            }
            return .fixed(max(settings.minimum, closest + margin))
        }
    }

    /// How a question's vector is compared, by `settings`: centered on the background sentences' mean, or not.
    private func comparison(with vector: [Float], model: EmbeddingModel) async throws -> Comparison {
        guard settings.isCentered else { return Comparison(query: vector, mean: nil) }
        return Comparison(query: vector, mean: VectorMath.mean(try await backgroundVectors(for: model)))
    }

    /// Closeness to a question's vector (normalized vectors): their dot product, or, centered, the cosine of what
    /// is left of each once `mean` is taken away. The centered one costs one more dot product per chunk:
    /// (q − m)·(c − m) = q·c − q·m − c·m + m·m, and |c − m|² = 1 − 2 c·m + m·m.
    struct Comparison {
        let query: [Float]
        let mean: [Float]?
        private let queryMean: Float
        private let meanSquare: Float
        private let queryNorm: Float

        init(query: [Float], mean: [Float]?) {
            self.query = query
            let mean = mean.flatMap { $0.count == query.count ? $0 : nil }
            self.mean = mean
            queryMean = mean.map { VectorMath.dot(query, $0) } ?? 0
            meanSquare = mean.map { VectorMath.dot($0, $0) } ?? 0
            queryNorm = max(1 - 2 * queryMean + meanSquare, 0).squareRoot()
        }

        func similarity(_ vector: [Float]) -> Float {
            let dot = VectorMath.dot(query, vector)
            guard let mean else { return dot }
            let vectorMean = VectorMath.dot(vector, mean)
            let vectorNorm = max(1 - 2 * vectorMean + meanSquare, 0).squareRoot()
            guard queryNorm > 1e-6, vectorNorm > 1e-6 else { return 0 }
            return (dot - queryMean - vectorMean + meanSquare) / (queryNorm * vectorNorm)
        }
    }

    private enum Threshold {
        case fixed(Float)
        case standOut(Float)
    }

    private func backgroundVectors(for model: EmbeddingModel) async throws -> [[Float]] {
        if let cached = backgrounds[model.stamp.key] {
            return cached
        }
        guard let embedder else { return [] }
        // As passages: they stand for what the index holds, and centering takes their mean from both sides.
        let made = try await embedder.vectors(for: Retrieval.backgroundSentences, as: .passage, with: model)
            .compactMap { $0 }.filter { $0.count == model.dimension }
        backgrounds[model.stamp.key] = made
        return made
    }

    /// The notes and files of each index with a chunk close enough by `comparison`, best chunk each, best first,
    /// by the index's identity. One threshold for them all; for `standOut`, judged among every chunk of `indexes`
    /// the question may read, so a small space is judged with the rest. What `skipping` names is left out.
    private func bestChunks(
        in indexes: [SpaceIndex], model: EmbeddingModel, comparing comparison: Comparison, threshold: Threshold,
        skipping: [ObjectIdentifier: (notes: Set<Int64>, files: Set<Int64>)]
    ) throws -> [ObjectIdentifier: [ChunkMatch]] {
        var scored: [(index: ObjectIdentifier, owner: ChunkOwner, chunk: ChunkVector, score: Float)] = []
        for index in indexes {
            let skips = skipping[ObjectIdentifier(index)]
            for chunk in try cachedVectors(index, model: model) {
                let owner: ChunkOwner
                if let note = chunk.note {
                    guard !(skips?.notes.contains(note) ?? false) else { continue }
                    owner = .note(note)
                } else if let file = chunk.file {
                    guard !(skips?.files.contains(file) ?? false) else { continue }
                    owner = .file(file)
                } else {
                    continue
                }
                scored.append((ObjectIdentifier(index), owner, chunk, comparison.similarity(chunk.vector)))
            }
        }
        let cut: Float
        switch threshold {
        case .fixed(let value):
            cut = value
        case .standOut(let deviations):
            cut = max(settings.minimum, Retrieval.standOutCut(scored.map(\.score), by: deviations))
        }
        var best: [ObjectIdentifier: [ChunkOwner: (chunk: ChunkVector, score: Float)]] = [:]
        for match in scored where match.score >= cut {
            if match.score > (best[match.index]?[match.owner]?.score ?? -1) {
                best[match.index, default: [:]][match.owner] = (match.chunk, match.score)
            }
        }
        // Equal scores in the order of the chunks, so they come out the same way at every run.
        return best.mapValues { chunks in
            chunks.map { (owner: $0.key, chunk: $0.value.chunk, score: $0.value.score) }.sorted {
                $0.score != $1.score ? $0.score > $1.score : $0.chunk.chunk < $1.chunk.chunk
            }
        }
    }

    /// The closeness a chunk needs to stand out among `scores`: their mean plus `standOut` standard deviations.
    /// Nothing (minus infinity) when there are too few to tell, or `standOut` isn't positive.
    static func standOutCut(_ scores: [Float], by standOut: Float) -> Float {
        guard scores.count >= standOutMinimumCount, standOut > 0 else { return -.infinity }
        let count = Float(scores.count)
        let mean = scores.reduce(0, +) / count
        let variance = scores.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / count
        return mean + standOut * variance.squareRoot()
    }

    /// Search hits for the best `limit` chunk matches that pass the filter, best first: filtered before the
    /// limit, so a filter never empties what it should narrow. Each hit's snippet is its chunk's start, without
    /// marks (nothing matched a word), and it carries the chunk's range, where it opens.
    private static func hits(
        for matches: [ChunkMatch], in index: SpaceIndex, filter: IndexFilter, limit: Int, homes: [UUID: SpaceID]?
    ) throws -> [(score: Float, hit: SearchHit)] {
        var noteIDs: [Int64] = []
        var fileIDs: [Int64] = []
        for match in matches {
            switch match.owner {
            case .note(let id): noteIDs.append(id)
            case .file(let id): fileIDs.append(id)
            }
        }
        let notes = try index.noteRows(ids: noteIDs, filter: filter)
        let files = try index.fileRows(ids: fileIDs, filter: filter)
        var result: [(score: Float, hit: SearchHit)] = []
        for match in matches {
            guard result.count < limit else { break }
            switch match.owner {
            case .note(let id):
                guard let row = notes[id] else { continue }
                let text = try index.chunkText(match.chunk.chunk)?.text ?? ""
                var hit = SearchHit(
                    item: .note(NoteRef(container: index.container, path: row.path)), title: row.title,
                    snippet: Retrieval.snippet(of: text, around: []), matchedTerms: [], modified: row.modified)
                hit.kind = row.kind
                hit.range = match.chunk.range
                result.append((match.score, hit))
            case .file(let id):
                guard let row = files[id] else { continue }
                let text = try index.chunkText(match.chunk.chunk)?.text ?? ""
                guard
                    var hit = Retrieval.hit(
                        row, in: index.container, snippet: Retrieval.snippet(of: text, around: []), terms: [],
                        homes: homes)
                else { continue }
                hit.page = match.chunk.page
                hit.range = match.chunk.range
                result.append((match.score, hit))
            }
        }
        return result
    }

    /// An index's vectors of one model, read again only when its chunks changed.
    private func cachedVectors(_ index: SpaceIndex, model: EmbeddingModel) throws -> [ChunkVector] {
        let key = VectorKey(container: index.container, model: model.stamp.key)
        let version = try index.chunksVersion()
        if let cached = vectors[key], cached.version == version {
            return cached.vectors
        }
        let read = try index.chunkVectors(model: model.stamp, dimension: model.dimension)
        vectors[key] = CachedVectors(version: version, vectors: read)
        return read
    }

    /// Reciprocal rank fusion of two rankings: a hit's score is the sum of weight / (k + rank) over the lists it is
    /// in, the meaning list at `meaningWeight`, so a hit found by meaning alone never comes before one found by
    /// words, and meaning reorders what words found. Equal scores keep the keyword order, then the meaning order;
    /// a hit in both keeps its keyword snippet and marks.
    static func fused(_ keyword: [SearchHit], _ meaning: [SearchHit], limit: Int) -> [SearchHit] {
        var scores: [SearchHit.Item: Double] = [:]
        var order: [SearchHit.Item] = []
        var hits: [SearchHit.Item: SearchHit] = [:]
        for (list, weight) in [(keyword, 1.0), (meaning, meaningWeight)] {
            for (rank, hit) in list.enumerated() {
                if hits[hit.item] == nil {
                    hits[hit.item] = hit
                    order.append(hit.item)
                } else if hits[hit.item]?.range == nil, let range = hit.range {
                    hits[hit.item]?.range = range
                }
                scores[hit.item, default: 0] += weight / (fusionConstant + Double(rank + 1))
            }
        }
        let position = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
        return order.sorted { first, second in
            let a = scores[first] ?? 0
            let b = scores[second] ?? 0
            return a != b ? a > b : (position[first] ?? 0) < (position[second] ?? 0)
        }.prefix(limit).compactMap { hits[$0] }
    }

    /// Notes whose title contains `text`, those that start with it first: for "[[" and for jumping to a
    /// note. Empty text gives the most recent notes.
    public func titles(matching text: String, from workplace: Workplace, limit: Int) async throws -> [NoteHit] {
        let key = NameSanitizer.key(text.trimmingCharacters(in: .whitespaces))
        var hits: [NoteHit] = []
        for index in try await readable(from: workplace) {
            hits += try index.titles(containing: key, limit: limit).map { Retrieval.hit($0, in: index.container) }
        }
        hits.sort { first, second in
            let firstStarts = NameSanitizer.key(first.title).hasPrefix(key)
            let secondStarts = NameSanitizer.key(second.title).hasPrefix(key)
            if firstStarts != secondStarts {
                return firstStarts
            }
            return Retrieval.isNewer(first.modified, than: second.modified)
        }
        return Array(hits.prefix(limit))
    }

    // MARK: - Lists

    /// The notes directly inside a folder of a space or of the Inbox, by title.
    public func notes(
        in folder: ItemPath, of container: Container, from workplace: Workplace
    ) async throws
        -> [NoteHit]
    {
        var hits: [NoteHit] = []
        for index in try await readable(from: workplace) where index.container == container {
            hits += try index.notes(inFolder: folder).map { Retrieval.hit($0, in: container) }
        }
        return hits
    }

    /// The folders of a space or of the Inbox, by path, for a workplace that may read it. Nothing for
    /// any other: a sealed space's folder names stay inside it.
    public func folders(of container: Container, from workplace: Workplace) async throws -> [ItemPath] {
        for index in try await readable(from: workplace) where index.container == container {
            return try index.folders()
        }
        return []
    }

    public func recentNotes(from workplace: Workplace, limit: Int) async throws -> [NoteHit] {
        var hits: [NoteHit] = []
        for index in try await readable(from: workplace) {
            hits += try index.notes(filter: IndexFilter(), limit: limit).map { Retrieval.hit($0, in: index.container) }
        }
        hits.sort { Retrieval.isNewer($0.modified, than: $1.modified) }
        return Array(hits.prefix(limit))
    }

    /// Every tag the workplace may see, with how many notes have it, by name.
    public func tags(from workplace: Workplace) async throws -> [TagCount] {
        var counts: [String: TagCount] = [:]
        for index in try await readable(from: workplace) {
            for (key, tag, count) in try index.tagCounts() {
                counts[key, default: TagCount(tag: tag, count: 0)].count += count
            }
        }
        return counts.values.sorted {
            $0.tag.compare($1.tag, options: [.caseInsensitive, .numeric]) == .orderedAscending
        }
    }

    /// The notes with a tag, or with one nested under it ("uni" finds "uni/physics"), newest first.
    public func notes(tagged tag: String, from workplace: Workplace) async throws -> [NoteHit] {
        var hits: [NoteHit] = []
        for index in try await readable(from: workplace) {
            hits += try index.notes(filter: IndexFilter(tag: tag), limit: 10_000).map {
                Retrieval.hit($0, in: index.container)
            }
        }
        hits.sort { Retrieval.isNewer($0.modified, than: $1.modified) }
        return hits
    }

    /// The notes for one event occurrence (front matter `event`), newest first: "Notes for this lecture".
    /// Like every query, only from the containers the workplace may read; the calendar shows them only
    /// where the event's own content may be read (`CalendarReach.mayReadContent(of:)`).
    public func notes(linkedTo event: EventLink, from workplace: Workplace) async throws -> [NoteHit] {
        var hits: [NoteHit] = []
        for index in try await readable(from: workplace) {
            hits += try index.notes(filter: IndexFilter(event: event), limit: 1_000).map {
                Retrieval.hit($0, in: index.container)
            }
        }
        hits.sort { Retrieval.isNewer($0.modified, than: $1.modified) }
        return hits
    }

    /// Tasks that aren't done, those in the most recently changed notes first.
    public func openTasks(from workplace: Workplace, limit: Int) async throws -> [TaskHit] {
        var hits: [TaskHit] = []
        for index in try await readable(from: workplace) {
            hits += try index.openTasks(limit: limit).map {
                TaskHit(note: Retrieval.hit($0.note, in: index.container), text: $0.text, location: $0.location)
            }
        }
        // A stable sort keeps the tasks of one note in their order.
        let ordered = hits.enumerated().sorted { first, second in
            if first.element.note.modified != second.element.note.modified {
                return Retrieval.isNewer(first.element.note.modified, than: second.element.note.modified)
            }
            return first.offset < second.offset
        }
        return Array(ordered.map(\.element).prefix(limit))
    }

    // MARK: - Links

    /// What links written in a container can resolve to. Use it to resolve many links at once, and with
    /// `LinkRewriter` when a note is renamed or moved. Empty for a container the workplace may not read.
    public func linkContext(for container: Container, from workplace: Workplace) async throws -> LinkContext {
        let allSpaces = await spaces()
        guard Reach(workplace: workplace, spaces: allSpaces).allows(container) else {
            return LinkContext(catalog: TitleCatalog(), spaceNames: [:])
        }
        let readable = try self.readable(from: workplace, spaces: allSpaces)
        var versions: [Container: String] = [:]
        for index in readable {
            versions[index.container] = try index.pathsVersion()
        }
        var names: [SpaceID: String] = [:]
        for space in allSpaces where versions[.space(space.id)] != nil {
            names[space.id] = space.name
        }
        let key = Set(versions.keys)
        if let cached = contexts[key], cached.versions == versions, cached.context.spaceNames == names {
            return cached.context
        }
        var catalog = TitleCatalog()
        for index in readable {
            for path in try index.allNotePaths() {
                catalog.insert(NoteRef(container: index.container, path: path))
            }
        }
        let context = LinkContext(catalog: catalog, spaceNames: names)
        contexts[key] = CachedContext(versions: versions, context: context)
        return context
    }

    /// For tests: the version the link context of a container is kept under (`SpaceIndex.pathsVersion`).
    func linkContextVersion(for container: Container) async throws -> String? {
        try await readable(from: .everywhere).first { $0.container == container }?.pathsVersion()
    }

    /// The note a link written in `source` points at.
    public func resolve(
        _ link: WikiLink, in source: NoteRef, from workplace: Workplace
    ) async throws
        -> LinkResolution
    {
        try await linkContext(for: source.container, from: workplace).resolver.resolve(link, from: source)
    }

    /// The links that point at a note, from the notes its own container may read.
    public func backlinks(to note: NoteRef, from workplace: Workplace) async throws -> [Backlink] {
        guard await allows(note.container, from: workplace) else { return [] }
        let resolver = try await linkContext(for: note.container, from: workplace).resolver
        var result: [Backlink] = []
        for index in try await readable(from: workplace) {
            for row in try index.links(toTitleKey: NameSanitizer.key(note.title)) {
                let source = NoteRef(container: index.container, path: row.source.path)
                guard source != note else { continue }
                let resolution: LinkResolution
                if row.link.isMarkdown {
                    resolution = resolver.resolve(markdownDestination: row.link.target, from: source)
                } else {
                    let link = WikiLink(target: row.link.target, heading: row.link.heading, isEmbed: row.link.isEmbed)
                    resolution = resolver.resolve(link, from: source)
                }
                guard resolution == .resolved(note) else { continue }
                result.append(
                    Backlink(
                        source: Retrieval.hit(row.source, in: index.container),
                        range: NSRange(location: row.link.location, length: row.link.length),
                        context: row.link.context))
            }
        }
        return result
    }

    /// The notes with a link whose target starts with a folder or space name, as `[[Uni/Reading list]]`
    /// starts with "Uni": the ones to look at when that folder or space is renamed.
    public func notesLinking(throughFolderNamed name: String, from workplace: Workplace) async throws -> [NoteRef] {
        var result: [NoteRef] = []
        for index in try await readable(from: workplace) {
            result += try index.noteLinking(throughFolderNamed: name).map {
                NoteRef(container: index.container, path: $0)
            }
        }
        return result
    }

    /// The files a note refers to that other notes in its space (or the Inbox) refer to as well, by
    /// name key: what moving the note must copy rather than move.
    public func attachmentNamesShared(by note: NoteRef, from workplace: Workplace) async throws -> Set<String> {
        for index in try await readable(from: workplace) where index.container == note.container {
            return try index.linkKeysShared(with: note.path)
        }
        return []
    }

    /// The notes that link to a note, each once: the ones `LinkRewriter` has to look at when it moves.
    public func linkingNotes(to note: NoteRef, from workplace: Workplace) async throws -> [NoteRef] {
        var seen = Set<NoteRef>()
        return try await backlinks(to: note, from: workplace).map(\.source.note).filter { seen.insert($0).inserted }
    }

    /// The notes whose links pointed at notes that have since been renamed or moved outside Elenath (in
    /// Finder, or by another app), each once: what `LinkRewriter` repairs once the index has followed the
    /// moves. The links are judged as they were, with every moved note back in its old place, from each
    /// moved note's own container. A moved note that links to itself or to another moved note is named
    /// by its old place, as `LinkRewriter` expects. Moves in a container the workplace may not read are
    /// left out.
    public func linkingNotes(toMoved moves: [NoteMove], from workplace: Workplace) async throws -> [NoteRef] {
        var seen = Set<NoteRef>()
        var result: [NoteRef] = []
        for (container, group) in Dictionary(grouping: moves, by: \.from.container)
        where group.allSatisfy({ $0.to.container == container }) {
            guard await allows(container, from: workplace) else { continue }
            var context = try await linkContext(for: container, from: workplace)
            for move in group {
                context = context.moving(move.to, to: move.from)
            }
            let resolver = context.resolver
            let old = Set(group.map(\.from))
            let oldPlace = Dictionary(group.map { ($0.to, $0.from) }, uniquingKeysWith: { first, _ in first })
            let keys = Set(group.map { NameSanitizer.key($0.from.title) })
            for index in try await readable(from: workplace) {
                for key in keys.sorted() {
                    for row in try index.links(toTitleKey: key) {
                        let current = NoteRef(container: index.container, path: row.source.path)
                        let source = oldPlace[current] ?? current
                        let resolution: LinkResolution
                        if row.link.isMarkdown {
                            resolution = resolver.resolve(markdownDestination: row.link.target, from: source)
                        } else {
                            let link = WikiLink(
                                target: row.link.target, heading: row.link.heading, isEmbed: row.link.isEmbed)
                            resolution = resolver.resolve(link, from: source)
                        }
                        guard case .resolved(let target) = resolution, old.contains(target) else { continue }
                        if seen.insert(source).inserted {
                            result.append(source)
                        }
                    }
                }
            }
        }
        return result
    }

    // MARK: - One note

    /// A note's text as it was last indexed, for anything other than showing the note to the user: a
    /// summary, related notes, whatever is put in front of the model. Nil for a note the workplace may
    /// not read.
    public func text(of note: NoteRef, from workplace: Workplace) async throws -> String? {
        for index in try await readable(from: workplace) where index.container == note.container {
            return try index.body(of: note.path)
        }
        return nil
    }

    /// What the index holds about one note.
    public func note(_ note: NoteRef, from workplace: Workplace) async throws -> NoteHit? {
        for index in try await readable(from: workplace) where index.container == note.container {
            return try index.note(at: note.path).map { Retrieval.hit($0, in: note.container) }
        }
        return nil
    }

    /// Whether the note is a duplicated file: an older note beside it in the same space carries the same
    /// `id`. The next save gives it an id of its own.
    public func hasDuplicatedIdentity(_ note: NoteRef, from workplace: Workplace) async throws -> Bool {
        for index in try await readable(from: workplace) where index.container == note.container {
            return try index.isLaterDuplicate(note.path)
        }
        return false
    }

    // MARK: - Filing

    /// How many items wait in the Inbox. A number, never content, so it may be shown anywhere.
    public func inboxCount() async throws -> Int {
        try index(for: .inbox).topLevelItemCount()
    }

    /// Where something can be filed: every space by name, description and keywords, sealed ones too.
    /// This is the one crossing of a seal, and it carries no content: a sealed space gives no folder
    /// names.
    public func filingDestinations() async -> [FilingDestination] {
        var destinations: [FilingDestination] = []
        for space in await spaces() {
            var folders: [ItemPath] = []
            if !space.isSealed {
                folders = (try? index(for: .space(space.id)).folders()) ?? []
            }
            destinations.append(
                FilingDestination(
                    space: space.id, name: space.name, description: space.description, keywords: space.keywords,
                    isSealed: space.isSealed, folders: folders))
        }
        return destinations
    }

    // MARK: - Private: the choke point

    /// The databases a workplace may read, spaces in sidebar order, then the Inbox. Every query that
    /// returns content gets its databases here and nowhere else.
    private func readable(from workplace: Workplace) async throws -> [SpaceIndex] {
        try readable(from: workplace, spaces: await spaces())
    }

    /// Whether a workplace may read a container, with the spaces as they are now.
    private func allows(_ container: Container, from workplace: Workplace) async -> Bool {
        Reach(workplace: workplace, spaces: await spaces()).allows(container)
    }

    /// A database that can't be opened is left out, so one damaged space doesn't empty every search; the
    /// indexer replaces it at its next pass.
    private func readable(from workplace: Workplace, spaces: [Space]) throws -> [SpaceIndex] {
        let reach = Reach(workplace: workplace, spaces: spaces)
        let containers = spaces.map { Container.space($0.id) } + [.inbox]
        var result: [SpaceIndex] = []
        for container in containers where reach.allows(container) {
            do {
                result.append(try index(for: container))
            } catch {
                Retrieval.log.error("Could not open an index", private: String(describing: error))
            }
        }
        return result
    }

    private func index(for container: Container) throws -> SpaceIndex {
        let url = indexDirectory.appending(component: SpaceIndex.fileName(for: container), directoryHint: .notDirectory)
        // The indexer replaces a damaged database with a new file; a handle on the old one is let go.
        if let index = indexes[container], index.isStillOpen(at: url) {
            return index
        }
        indexes[container] = nil
        // A new file starts its chunk versions over: what was read from the old one must not pass for current.
        vectors = vectors.filter { $0.key.container != container }
        try FileManager.default.createDirectory(at: indexDirectory, withIntermediateDirectories: true, attributes: nil)
        let index = try SpaceIndex(url: url, container: container)
        indexes[container] = index
        return index
    }

    // MARK: - Private: results

    /// A file's search hit: in the container's folder, or in an event's folder. Nil for an event file whose
    /// occurrence can't be read, or whose event isn't homed in this space now (`homes`, the one place every event
    /// file passes): its row may still be here while the index moves it, after its home moved into a seal.
    private static func hit(
        _ file: IndexedFileRow, in container: Container, snippet: MarkedText, terms: [String],
        homes: [UUID: SpaceID]?
    ) -> SearchHit? {
        let item: SearchHit.Item
        switch file.origin {
        case .folder:
            item = .file(container, file.path)
        case .event:
            guard let event = file.event, case .space(let space) = container, homes?[event.eventID] == space
            else { return nil }
            item = .eventFile(container, event, file.path)
        }
        return SearchHit(
            item: item, title: file.path.name, snippet: snippet, matchedTerms: terms, modified: file.modified)
    }

    /// The container a hit is in.
    public static func container(of item: SearchHit.Item) -> Container {
        switch item {
        case .note(let note): note.container
        case .file(let container, _): container
        case .eventFile(let container, _, _): container
        }
    }

    /// The hit with the PDF page its match is on.
    private static func onPage(_ page: Int?, _ hit: SearchHit) -> SearchHit {
        var hit = hit
        hit.page = page
        return hit
    }

    private static func hit(_ row: IndexedNoteRow, in container: Container) -> NoteHit {
        NoteHit(
            note: NoteRef(container: container, path: row.path), title: row.title, kind: row.kind,
            preview: row.preview, modified: row.modified, created: row.created)
    }

    private static func isNewer(_ first: Date?, than second: Date?) -> Bool {
        (first ?? .distantPast) > (second ?? .distantPast)
    }

    /// A stretch of `body` around the first of `terms`, with every term in it marked.
    private static func snippet(of body: String, around terms: [String]) -> MarkedText {
        let flat = body.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let first = terms.compactMap { flat.range(of: $0, options: options)?.lowerBound }.min() ?? flat.startIndex
        let start = flat.index(first, offsetBy: -40, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(first, offsetBy: 140, limitedBy: flat.endIndex) ?? flat.endIndex
        var text = String(flat[start..<end]).trimmingCharacters(in: .whitespaces)
        if start > flat.startIndex {
            text = "…" + text
        }
        if end < flat.endIndex {
            text += "…"
        }
        var marks: [NSRange] = []
        let whole = text as NSString
        for term in terms {
            var searchRange = NSRange(location: 0, length: whole.length)
            while searchRange.length > 0 {
                let found = whole.range(
                    of: term, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
                guard found.location != NSNotFound, found.length > 0 else { break }
                marks.append(found)
                searchRange = NSRange(location: NSMaxRange(found), length: whole.length - NSMaxRange(found))
            }
        }
        return MarkedText(text: text, marks: marks.sorted { $0.location < $1.location })
    }
}

/// The words of a search, and the full-text query made of them.
struct SearchTerms {
    /// Words after this many are left out. A longer search is pasted text, and every word makes the
    /// full-text query bigger: a thousand would be more than SQLite takes.
    static let maximumWords = 32

    /// What was typed, split at spaces, without quotes and control characters, and without anything that
    /// has no letter or digit.
    var words: [String]

    init(_ text: String) {
        var words: [String] = []
        for part in text.split(whereSeparator: \.isWhitespace) {
            var kept = String.UnicodeScalarView()
            kept.append(
                contentsOf: part.unicodeScalars.filter { $0 != "\"" && $0.properties.generalCategory != .control })
            let word = String(kept)
            guard word.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            words.append(word)
            if words.count == SearchTerms.maximumWords {
                break
            }
        }
        self.words = words
    }

    /// Every word must match, the last one as the start of a word, unless it is a single character: as
    /// the start of a word, one letter matches nearly every note, and the search would be slow for nothing.
    /// Nil when there are no words.
    var fullTextQuery: String? {
        guard let last = words.last else { return nil }
        let prefix = last.unicodeScalars.count > 1 ? "*" : ""
        return words.map { "\"\($0)\"" }.joined(separator: " ") + prefix
    }

    /// The words to look for inside other words and in text without spaces: those of three characters and
    /// more, and shorter ones in scripts written without spaces. One or two letters of a language with
    /// spaces are inside too many words to mean anything, and finding them means reading every note.
    var substringWords: [String] {
        words.filter { $0.unicodeScalars.count >= 3 || $0.unicodeScalars.contains { $0.value >= 0x2E80 } }
    }
}
