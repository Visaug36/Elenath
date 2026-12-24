import Foundation
import Testing

@testable import ElenathCore

@Suite("The text of PDFs, pictures and event files")
struct FileTextTests {
    // MARK: - Kinds and limits

    @Test("A file's kind comes from its extension")
    func kinds() {
        #expect(FileTextKind(fileName: "Slides.pdf") == .pdf)
        #expect(FileTextKind(fileName: "Slides.PDF") == .pdf)
        #expect(FileTextKind(fileName: "Board.jpeg") == .picture)
        #expect(FileTextKind(fileName: "IMG_0001.HEIC") == .picture)
        #expect(FileTextKind(fileName: "Rota.txt") == .plainText)
        #expect(FileTextKind(fileName: "Draft.md") == .plainText)
        #expect(FileTextKind(fileName: ".hidden.pdf") == nil)
        #expect(FileTextKind(fileName: "archive.zip") == nil)
        #expect(FileTextKind(fileName: "README") == nil)
        #expect(FileTextKind(fileName: ".pdf") == nil)
    }

    @Test("Text is kept to its limits: the first pages, and a page cut at a character")
    func limits() {
        let many = ExtractedText(pages: (1...300).map { "page \($0)" }, isPaged: true).limited()
        #expect(many.pages.count == FileTextLimits.maximumPages)
        let budget = FileTextLimits.maximumTextBytes
        // "é" is two bytes, and the budget ends between them: the half is dropped, not kept as garbage.
        let big = String(repeating: "a", count: budget - 1) + "é" + "tail"
        let cut = ExtractedText(pages: [big, "never read"], isPaged: true).limited()
        #expect(cut.pages.count == 1)
        #expect(cut.pages[0].utf8.count == budget - 1)
        #expect(cut.pages[0].unicodeScalars.allSatisfy { $0 == "a" })
        #expect(ExtractedText.plainText(Data([0x68, 0x69, 0xFF, 0x21])).pages == ["hi\u{FFFD}!"])
        #expect(!ExtractedText(pages: [" \n\t"], isPaged: false).hasText)
    }

    // MARK: - Files in a space

    /// A space with a PDF, a picture in an attachments folder, a text file and a file that isn't the PDF its name
    /// says, indexed and read with the fake extractor.
    private struct Library {
        let fixture: LibraryFixture
        let uni: Space
        let indexer: Indexer
        let retrieval: Retrieval
        let extractor: FakeTextExtractor

        init(extractor: FakeTextExtractor = FakeTextExtractor()) async throws {
            fixture = try await LibraryFixture()
            uni = try await fixture.space("Uni")
            try fixture.write("Notes about levers.\n\n![[Whiteboard.png]]\n", to: "Uni/Physics/Lecture 7.md")
            try fixture.write(
                FakeTextExtractor.pdf("Levers and pulleys", "The moment of inertia of a hoop"),
                to: "Uni/Physics/Torque.pdf")
            try fixture.write(
                FakeTextExtractor.picture("Free body diagram of a ladder"), to: "Uni/Physics/Attachments/Whiteboard.png"
            )
            try fixture.write("Pendulum period: two pi root l over g\n", to: "Uni/Physics/Formulas.txt")
            try fixture.write("not a pdf at all", to: "Uni/Broken.pdf")
            self.extractor = extractor
            indexer = fixture.indexer()
            retrieval = fixture.retrieval()
            await indexer.setTextExtractor(extractor)
            await indexer.refreshAll()
            await indexer.readAllFiles()
        }

        func hits(_ text: String, folder: String? = nil) async throws -> [SearchHit] {
            let query = SearchQuery(
                text: text, space: folder == nil ? nil : uni.id, folder: folder.flatMap { ItemPath($0) })
            return try await retrieval.search(query, from: .everywhere)
        }

        func file(_ path: String) -> SearchHit.Item {
            .file(.space(uni.id), ItemPath(path)!)
        }
    }

    @Test("A PDF is found by the words of one of its pages, and the hit says which page")
    func pdfPages() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        let hoop = try #require(try await library.hits("hoop").first)
        #expect(hoop.item == library.file("Physics/Torque.pdf"))
        #expect(hoop.title == "Torque.pdf")
        #expect(hoop.page == 2)
        #expect(hoop.snippet.text.contains("hoop"))
        #expect(hoop.snippet.marks.count == 1)
        #expect(try await library.hits("pulleys").first?.page == 1)
        // Words on two different pages are no match for one page.
        #expect(try await library.hits("pulleys hoop").isEmpty)
        // Inside a word, as for notes.
        #expect(try await library.hits("ertia").first?.item == library.file("Physics/Torque.pdf"))
    }

    @Test("A picture in an attachments folder is found by its text and its name; the folder is no folder of notes")
    func attachments() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        let whiteboard = library.file("Physics/Attachments/Whiteboard.png")
        let byText = try await library.hits("ladder")
        #expect(byText.map(\.item) == [whiteboard])
        #expect(byText.first?.page == nil)
        #expect(try await library.hits("whiteboard").contains { $0.item == whiteboard })
        #expect(try await library.hits("ladder", folder: "Physics").map(\.item) == [whiteboard])
        #expect(try await library.hits("ladder", folder: "Biology").isEmpty)
        #expect(
            try await library.retrieval.folders(of: .space(library.uni.id), from: .everywhere) == [ItemPath("Physics")!]
        )
        // A tag or a kind narrows a search to notes.
        #expect(try await library.retrieval.search(SearchQuery(text: "ladder", kind: .note), from: .everywhere).isEmpty)
    }

    @Test("Text files are read without an extractor; PDFs and pictures wait for one")
    func plainTextWithoutExtractor() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        try fixture.write("Pendulum period: two pi root l over g\n", to: "Uni/Formulas.txt")
        try fixture.write(FakeTextExtractor.pdf("The moment of inertia of a hoop"), to: "Uni/Torque.pdf")
        let indexer = fixture.indexer()
        let retrieval = fixture.retrieval()
        await indexer.refreshAll()
        #expect(await indexer.readAllFiles() == 1)
        let found = try await retrieval.search(SearchQuery(text: "pendulum"), from: .everywhere)
        #expect(found.map(\.item) == [.file(.space(uni.id), ItemPath("Formulas.txt")!)])
        #expect(try await retrieval.search(SearchQuery(text: "hoop"), from: .everywhere).isEmpty)
        await indexer.setTextExtractor(FakeTextExtractor())
        #expect(await indexer.readAllFiles() == 1)
        #expect(try await retrieval.search(SearchQuery(text: "hoop"), from: .everywhere).count == 1)
    }

    @Test("Only files that changed are read again, and a file that left keeps nothing behind")
    func incremental() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        #expect(library.extractor.askedNames.sorted() == ["Broken.pdf", "Torque.pdf", "Whiteboard.png"])
        await library.indexer.refreshAll()
        #expect(await library.indexer.readAllFiles() == 0)
        // The broken file isn't asked about again either.
        #expect(library.extractor.askedNames.count == 3)

        try library.fixture.write(FakeTextExtractor.pdf("A new first page about gears"), to: "Uni/Physics/Torque.pdf")
        await library.indexer.refreshAll()
        #expect(await library.indexer.readAllFiles() == 1)
        #expect(try await library.hits("hoop").isEmpty)
        #expect(try await library.hits("gears").map(\.item) == [library.file("Physics/Torque.pdf")])

        try FileManager.default.removeItem(at: library.fixture.url("Uni/Physics/Attachments/Whiteboard.png"))
        await library.indexer.refreshAll()
        #expect(try await library.hits("ladder").isEmpty)
        #expect(
            try await !library.hits("whiteboard").contains {
                $0.item == library.file("Physics/Attachments/Whiteboard.png")
            })
    }

    @Test("What was read of a file that changed meanwhile is thrown away, and the file is read again")
    func changedWhileRead() async throws {
        let once = Once()
        let extractor = FakeTextExtractor { url in
            if once.first() {
                try? Data(FakeTextExtractor.pdf("New words about lenses and mirrors").utf8).write(to: url)
            }
        }
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        try fixture.write(FakeTextExtractor.pdf("Old words about magnets"), to: "Uni/Optics.pdf")
        let indexer = fixture.indexer()
        let retrieval = fixture.retrieval()
        await indexer.setTextExtractor(extractor)
        await indexer.refreshAll()
        #expect(try await indexer.readFiles(.space(uni.id)) == 0)
        #expect(try await retrieval.search(SearchQuery(text: "magnets"), from: .everywhere).isEmpty)
        await indexer.refreshAll()
        #expect(try await indexer.readFiles(.space(uni.id)) == 1)
        #expect(try await retrieval.search(SearchQuery(text: "lenses"), from: .everywhere).count == 1)
    }

    @Test("A reading that takes too long is given up and tried again in later passes, three times at most")
    func timeout() async throws {
        let extractor = FakeTextExtractor(hanging: ["Torque.pdf"], hangSeconds: 60)
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        try fixture.write(FakeTextExtractor.pdf("The moment of inertia of a hoop"), to: "Uni/Torque.pdf")
        try fixture.write(FakeTextExtractor.picture("Free body diagram of a ladder"), to: "Uni/Ladder.png")
        let indexer = fixture.indexer()
        let retrieval = fixture.retrieval()
        await indexer.setTextExtractor(extractor)
        await indexer.setReadingTimeout(.milliseconds(200))
        await indexer.refreshAll()
        let started = Date()
        // The picture after it is read all the same, long before the hanging call would return (60 s). The
        // bound is loose on purpose: on the macOS 27 runner, with every other test running beside this one, the
        // pass took 4.7 s with its 200 ms deadline.
        #expect(try await indexer.readFiles(.space(uni.id)) == 1)
        #expect(Date().timeIntervalSince(started) < 30)
        #expect(await indexer.backlog().filesWaiting == 1)
        // A busy Mac may have been the reason: later passes try again, until the attempts run out.
        for _ in 1..<FileTextLimits.maximumAttempts {
            #expect(try await indexer.readFiles(.space(uni.id)) == 0)
        }
        #expect(try await indexer.readFiles(.space(uni.id)) == 0)
        #expect(extractor.askedNames.filter { $0 == "Torque.pdf" }.count == FileTextLimits.maximumAttempts)
        #expect(await indexer.backlog().filesWaiting == 0)
        #expect(await indexer.backlog().filesUnreadable == 1)

        extractor.stopHanging()
        try fixture.write(FakeTextExtractor.pdf("The moment of inertia of a hoop, again"), to: "Uni/Torque.pdf")
        await indexer.refreshAll()
        #expect(try await indexer.readFiles(.space(uni.id)) == 1)
        #expect(try await retrieval.search(SearchQuery(text: "hoop"), from: .everywhere).count == 1)
    }

    @Test("A file whose reading started and never ended, as when Elenath crashes, is tried three times at most")
    func crashGuard() async throws {
        // Each "launch" is a new indexer over the same index, while the reading before it hangs on, as a
        // crashed process's would never finish.
        let extractor = FakeTextExtractor(hanging: ["Torque.pdf"], hangSeconds: 60)
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        try fixture.write(FakeTextExtractor.pdf("The moment of inertia of a hoop"), to: "Uni/Torque.pdf")
        await fixture.indexer().refreshAll()
        var stuck: [Task<Int, any Error>] = []
        for launch in 1...FileTextLimits.maximumAttempts {
            let indexer = fixture.indexer()
            await indexer.setTextExtractor(extractor)
            stuck.append(Task { try await indexer.readFiles(.space(uni.id)) })
            for _ in 0..<500 where extractor.askedNames.count < launch {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        #expect(extractor.askedNames == Array(repeating: "Torque.pdf", count: FileTextLimits.maximumAttempts))
        let next = fixture.indexer()
        await next.setTextExtractor(extractor)
        #expect(try await next.readFiles(.space(uni.id)) == 0)
        #expect(extractor.askedNames.count == FileTextLimits.maximumAttempts)
        // The hanging readings are let go; what they bring back no longer matters.
        for task in stuck {
            task.cancel()
        }
    }

    @Test("A file whose contents are in iCloud only waits, without an attempt, until it is downloaded")
    func evictedFiles() async throws {
        let extractor = FakeTextExtractor()
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        try fixture.write(FakeTextExtractor.pdf("The moment of inertia of a hoop"), to: "Uni/Torque.pdf")
        let cloud = EvictingFileSystem(base: fixture.fileSystem)
        cloud.evict("Torque.pdf")
        let indexer = fixture.indexer(fileSystem: cloud)
        await indexer.setTextExtractor(extractor)
        await indexer.refreshAll()
        // However many passes run while it is in iCloud only, it isn't read, and it keeps waiting.
        for _ in 0...FileTextLimits.maximumAttempts {
            #expect(try await indexer.readFiles(.space(uni.id)) == 0)
        }
        #expect(extractor.askedNames.isEmpty)
        #expect(await indexer.backlog().filesWaiting == 1)
        cloud.download("Torque.pdf")
        #expect(try await indexer.readFiles(.space(uni.id)) == 1)
        #expect(try await fixture.retrieval().search(SearchQuery(text: "hoop"), from: .everywhere).count == 1)
    }

    @Test("A reading stopped by a quit doesn't count: the file is read at the next launch")
    func stoppedReadingsDontCount() async throws {
        let extractor = FakeTextExtractor(hanging: ["Torque.pdf"])
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        try fixture.write(FakeTextExtractor.pdf("The moment of inertia of a hoop"), to: "Uni/Torque.pdf")
        let indexer = fixture.indexer()
        await indexer.setTextExtractor(extractor)
        await indexer.refreshAll()
        // More quits than attempts, each while the reading is under way.
        for round in 1...(FileTextLimits.maximumAttempts + 1) {
            let pass = Task { try await indexer.readFiles(.space(uni.id)) }
            for _ in 0..<500 where extractor.askedNames.count < round {
                try await Task.sleep(for: .milliseconds(10))
            }
            pass.cancel()
            _ = await pass.result
        }
        extractor.stopHanging()
        #expect(try await indexer.readFiles(.space(uni.id)) == 1)
        #expect(extractor.askedNames.count == FileTextLimits.maximumAttempts + 2)
    }

    // MARK: - Meaning

    @Test("Meaning search and related notes find files, and leave out the files a note embeds")
    func filesByMeaning() async throws {
        let library = try await Library()
        defer { library.fixture.remove() }
        try library.fixture.write(
            FakeTextExtractor.picture("Free body diagram of a ladder against a wall"), to: "Uni/Physics/Ladder.png")
        try library.fixture.write("Free body diagram of a ladder, leaning.\n", to: "Uni/Physics/Ladders.md")
        await library.indexer.refreshAll()
        await library.indexer.readAllFiles()
        await library.indexer.setEmbedder(HashingEmbedder())
        await library.retrieval.setEmbedder(HashingEmbedder())
        await library.indexer.embedAll()

        let meaning = try await library.retrieval.searchByMeaning(
            SearchQuery(text: "inertia of a hoop"), from: .everywhere)
        let torque = try #require(meaning.first { $0.item == library.file("Physics/Torque.pdf") })
        #expect(torque.page == 2)

        let note = NoteRef(container: .space(library.uni.id), path: ItemPath("Physics/Ladders.md")!)
        let related = try await library.retrieval.related(to: note, from: .everywhere, limit: 10)
        #expect(related.contains { $0.item == library.file("Physics/Ladder.png") })
        #expect(related.contains { $0.item == library.file("Physics/Attachments/Whiteboard.png") })
        // Lecture 7 embeds the whiteboard: it isn't offered as related to it.
        let lecture = NoteRef(container: .space(library.uni.id), path: ItemPath("Physics/Lecture 7.md")!)
        let fromLecture = try await library.retrieval.related(to: lecture, from: .everywhere, limit: 10)
        #expect(!fromLecture.contains { $0.item == library.file("Physics/Attachments/Whiteboard.png") })
    }

    // MARK: - Event files

    @Test("Event files are indexed into their subject's home, follow it when it moves, and go nowhere without one")
    func eventFiles() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        let ideas = try await fixture.space("Ideas")
        let store = fixture.calendarStore()
        _ = try await store.load()
        let lectures = Subject(name: "Lectures", color: .palette(.teal))
        var settings = CalendarSettings()
        settings.setHome(SubjectHome(space: uni.id, folder: ItemPath("Physics")!), forSubject: lectures.id)
        try await fixture.catalog.saveCalendarSettings(settings, changedFrom: CalendarSettings())
        let start = CalendarFixtures.lectureStart
        let lecture = Event(
            title: "Physics", timing: .timed(start: start, end: start.addingTimeInterval(3600), timeZone: .gmt),
            subjectID: lectures.id)
        let dentist = Event(
            title: "Dentist",
            timing: .timed(start: start.addingTimeInterval(7200), end: start.addingTimeInterval(9000), timeZone: .gmt))
        let calendar = CalendarDocument(subjects: [lectures], events: [lecture, dentist])
        try await store.save(calendar)
        let occurrence = CalendarFixtures.firstOccurrence(of: lecture)
        let lectureFolder = try await store.eventFolders.ensureFolder(for: occurrence)
        try Data(FakeTextExtractor.pdf("Slides on angular momentum").utf8).write(
            to: lectureFolder.appending(component: "Slides.pdf"))
        let dentistFolder = try await store.eventFolders.ensureFolder(
            for: CalendarFixtures.firstOccurrence(of: dentist))
        try Data(FakeTextExtractor.pdf("A walrus questionnaire").utf8).write(
            to: dentistFolder.appending(component: "Form.pdf"))

        func homes() async -> [EventFolderHome] {
            let reach = CalendarReach(
                workplace: .everywhere, spaces: await fixture.catalog.spaces(),
                settings: await fixture.catalog.calendarSettings())
            return reach.indexedHomes(
                of: await store.eventFolders.markedFolders(), in: calendar,
                calendarFolder: LibraryLayout.calendarFolder(in: fixture.root))
        }
        let found = await homes()
        #expect(found.count == 1)
        let home = try #require(found.first)
        #expect(home.space == uni.id)
        #expect(home.homeFolder == ItemPath("Physics")!)
        #expect(home.occurrence == EventLink(occurrence))
        #expect(home.folder.components.count == 2)

        let indexer = fixture.indexer()
        let retrieval = fixture.retrieval(calendar: { calendar })
        await indexer.setTextExtractor(FakeTextExtractor())
        await indexer.setEventFolders(found)
        await indexer.refreshAll()
        await indexer.readAllFiles()
        let slides = try #require(home.folder.appending("Slides.pdf"))
        func items(_ text: String, folder: String? = nil) async throws -> [SearchHit.Item] {
            let query = SearchQuery(
                text: text, space: folder == nil ? nil : uni.id, folder: folder.flatMap { ItemPath($0) })
            return try await retrieval.search(query, from: .everywhere).map(\.item)
        }
        #expect(try await items("angular") == [.eventFile(.space(uni.id), EventLink(occurrence), slides)])
        #expect(try await items("slides") == [.eventFile(.space(uni.id), EventLink(occurrence), slides)])
        // Found in its home's folder, as the event's notes are.
        #expect(try await items("angular", folder: "Physics").count == 1)
        #expect(try await items("angular", folder: "Biology").isEmpty)
        // The event without a home has its files indexed nowhere.
        #expect(try await items("walrus").isEmpty)
        #expect(try await items("form").isEmpty)

        // The subject's home moves to Ideas: at once the files aren't found in Uni, though its index still holds
        // them; then they leave Uni and arrive in Ideas.
        settings.setHome(SubjectHome(space: ideas.id), forSubject: lectures.id)
        try await fixture.catalog.saveCalendarSettings(
            settings, changedFrom: await fixture.catalog.calendarSettings())
        #expect(try await items("angular").isEmpty)
        #expect(try await items("slides").isEmpty)
        await indexer.setEventFolders(await homes())
        // Uni no longer has the text; Ideas has the file by its name until its text is read there.
        #expect(try await items("angular").isEmpty)
        #expect(try await items("slides") == [.eventFile(.space(ideas.id), EventLink(occurrence), slides)])
        await indexer.readAllFiles()
        #expect(try await items("angular") == [.eventFile(.space(ideas.id), EventLink(occurrence), slides)])

        // Without a home, nowhere; a refresh doesn't bring them back.
        settings.setHome(nil, forSubject: lectures.id)
        try await fixture.catalog.saveCalendarSettings(
            settings, changedFrom: await fixture.catalog.calendarSettings())
        await indexer.setEventFolders(await homes())
        await indexer.refreshAll()
        #expect(try await items("angular").isEmpty)
        #expect(try await items("slides").isEmpty)
    }

    @Test("Event folders outside the calendar folder, or claimed by no event, are indexed nowhere")
    func strayEventFolders() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        let lectures = Subject(name: "Lectures", color: .palette(.teal))
        var settings = CalendarSettings()
        settings.setHome(SubjectHome(space: uni.id), forSubject: lectures.id)
        let start = CalendarFixtures.lectureStart
        let lecture = Event(
            title: "Physics", timing: .timed(start: start, end: start.addingTimeInterval(3600), timeZone: .gmt),
            subjectID: lectures.id)
        let calendar = CalendarDocument(subjects: [lectures], events: [lecture])
        let occurrence = CalendarFixtures.firstOccurrence(of: lecture).id
        let calendarFolder = LibraryLayout.calendarFolder(in: fixture.root)
        let reach = CalendarReach(workplace: .space(uni.id), spaces: await fixture.catalog.spaces(), settings: settings)
        let elsewhere = fixture.root.deletingLastPathComponent().appending(
            component: "Elsewhere/2026-10-06/14.00 Physics")
        let unknown = Occurrence.ID(eventID: UUID(), date: occurrence.date)
        let inside = calendarFolder.appending(component: "2026-10-06/14.00 Physics")
        let homes = reach.indexedHomes(
            of: [occurrence: elsewhere, unknown: inside], in: calendar, calendarFolder: calendarFolder)
        #expect(homes.isEmpty)
        #expect(
            reach.indexedHomes(of: [occurrence: inside], in: calendar, calendarFolder: calendarFolder).map(\.space)
                == [uni.id])
    }
}

/// True the first time only, from any thread.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func first() -> Bool {
        lock.withLock {
            defer { done = true }
            return !done
        }
    }
}

@Suite("Drawing a page without text")
struct PageRasterTests {
    @Test("A page is drawn with its longer side at the target, upright, and never past the limits")
    func sizes() throws {
        let a4 = try #require(PageRaster.size(width: 595, height: 842, rotation: 0))
        #expect(a4.height == PageRaster.targetSide)
        #expect(a4.width < a4.height)
        let turned = try #require(PageRaster.size(width: 595, height: 842, rotation: 90))
        #expect(turned.width == PageRaster.targetSide && turned.height == a4.width)
        #expect(PageRaster.size(width: 595, height: 842, rotation: -270)?.width == PageRaster.targetSide)
        // A stamp-sized page isn't blown up past the scale limit.
        let stamp = try #require(PageRaster.size(width: 10, height: 10, rotation: 0))
        #expect(stamp.width == 80 && stamp.height == 80)
        // A sliver: one side at the target, the other at least a pixel.
        let sliver = try #require(PageRaster.size(width: 1e9, height: 1, rotation: 0))
        #expect(sliver.width == PageRaster.targetSide && sliver.height == 1)
    }

    @Test("A box that isn't a finite size of at least a point is no page to draw")
    func hostileBoxes() {
        for (width, height) in [
            (Double.nan, 842.0), (595, .nan), (.infinity, 842), (595, .infinity), (-595, 842), (0, 842), (0.5, 0.5),
            (.greatestFiniteMagnitude, .greatestFiniteMagnitude),
        ] {
            if let size = PageRaster.size(width: width, height: height, rotation: 0) {
                #expect(size.width >= 1 && size.width <= FileTextLimits.decodedSide, "\(width) × \(height)")
                #expect(size.height >= 1 && size.height <= FileTextLimits.decodedSide, "\(width) × \(height)")
            }
        }
        #expect(PageRaster.size(width: .nan, height: 842, rotation: 0) == nil)
        #expect(PageRaster.size(width: .infinity, height: 842, rotation: 0) == nil)
        #expect(PageRaster.size(width: 0.5, height: 842, rotation: 0) == nil)
        #expect(PageRaster.size(width: 595, height: 842, rotation: .min) != nil)
    }
}

@Suite("Event folders given to the index again")
struct EventFolderRelistingTests {
    /// A real file system that counts the folders it lists.
    final class Counter: @unchecked Sendable {
        let lock = NSLock()
        var listed: [String] = []
    }

    struct CountingFileSystem: FileSystem {
        let base: any FileSystem
        let counter = Counter()

        func contentsOfDirectory(at url: URL) throws -> [URL] {
            counter.lock.withLock { counter.listed.append(url.lastPathComponent) }
            return try base.contentsOfDirectory(at: url)
        }
        func fileExists(at url: URL) -> Bool { base.fileExists(at: url) }
        func isDirectory(at url: URL) -> Bool { base.isDirectory(at: url) }
        func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
        func readData(at url: URL) throws -> Data { try base.readData(at: url) }
        func readData(at url: URL, upTo maximumByteCount: Int) throws -> Data {
            try base.readData(at: url, upTo: maximumByteCount)
        }
        func writeAtomically(_ data: Data, to url: URL) throws { try base.writeAtomically(data, to: url) }
        func copyItem(at source: URL, to destination: URL) throws { try base.copyItem(at: source, to: destination) }
        func moveItem(at source: URL, to destination: URL) throws { try base.moveItem(at: source, to: destination) }
        func removeItem(at url: URL) throws { try base.removeItem(at: url) }
        func trashItem(at url: URL) throws { try base.trashItem(at: url) }
        func modificationDate(at url: URL) -> Date? { base.modificationDate(at: url) }
        func info(at url: URL) -> FileInfo? { base.info(at: url) }
    }

    @Test("The same folders with nothing new in them aren't listed again; new contents or a new home are")
    func relisting() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni")
        let ideas = try await fixture.space("Ideas")
        let calendarFolder = LibraryLayout.calendarFolder(in: fixture.root)
        let eventFolder = calendarFolder.appending(path: "2026-11-16/14.00 Physics", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: eventFolder, withIntermediateDirectories: true)
        try Data("slides".utf8).write(to: eventFolder.appending(component: "Slides.txt"))
        let link = EventLink(eventID: UUID(), day: "2026-11-16")
        let folder = ItemPath("2026-11-16/14.00 Physics")!
        let inUni = [EventFolderHome(occurrence: link, folder: folder, space: uni.id, homeFolder: .root)]
        let counting = CountingFileSystem(base: fixture.fileSystem)
        let indexer = fixture.indexer(fileSystem: counting)
        await indexer.refreshAll()
        func listings() -> Int {
            counting.counter.lock.withLock { counting.counter.listed.filter { $0 == "14.00 Physics" }.count }
        }
        await indexer.setEventFolders(inUni)
        let first = listings()
        #expect(first > 0)
        // An event was dragged: the same folders, nothing came or went.
        await indexer.setEventFolders(inUni, relisting: false)
        #expect(listings() == first)
        // A file was dropped in: listed again.
        await indexer.setEventFolders(inUni, relisting: true)
        #expect(listings() > first)
        // The home moved to Ideas: listed into Ideas even without new contents.
        let afterDrop = listings()
        let inIdeas = [EventFolderHome(occurrence: link, folder: folder, space: ideas.id, homeFolder: .root)]
        await indexer.setEventFolders(inIdeas, relisting: false)
        #expect(listings() > afterDrop)
    }
}
