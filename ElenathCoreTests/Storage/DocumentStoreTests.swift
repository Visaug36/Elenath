import ElenathCore
import Foundation
import Testing

/// The store that saves library.json and space.json: Ithil's LibraryStore with the document type taken out.
struct DocumentStoreTests {
    /// Tuesday 2026-11-10 14:30:00 UTC.
    private static let start = Date(timeIntervalSince1970: 1_794_321_000)

    private struct Fixture {
        let folder: TempFolder
        let owner: URL
        let safety: URL
        let clock: TestClock

        init() throws {
            folder = try TempFolder()
            owner = try folder.makeDirectory("Library")
            safety = folder.child("Safety")
            clock = TestClock(DocumentStoreTests.start)
        }

        var metadata: URL { owner.appending(component: ".elenath", directoryHint: .isDirectory) }
        var file: URL { metadata.appending(component: "library.json", directoryHint: .notDirectory) }
        var backups: URL { metadata.appending(component: "backups", directoryHint: .isDirectory) }
        var backupNames: [String] { TestFiles.names(in: backups).sorted() }
        /// The damaged files that were set aside.
        var namesSetAside: Set<String> { TestFiles.names(in: metadata).filter { $0.hasPrefix("library.corrupt-") } }

        func store(
            knownID: UUID? = nil, fileSystem: any FileSystem = LocalFileSystem(), backupInterval: TimeInterval = 3600,
            maxBackups: Int = 10
        ) -> DocumentStore<LibraryDocument> {
            DocumentStore(
                owner: owner, metadataFolderName: ".elenath", safetyDirectory: safety, knownDocumentID: knownID,
                fileSystem: fileSystem, timeSource: clock, backupInterval: backupInterval, maxBackups: maxBackups)
        }

        func safetyCopy(of document: LibraryDocument) -> URL {
            safety.appending(component: "\(document.documentID.uuidString).json", directoryHint: .notDirectory)
        }
    }

    private static func sample(spaces: Int = 2) -> LibraryDocument {
        LibraryDocument(
            id: LibraryID(UUID(uuidString: "5F0C1B7E-3A0D-4B0E-9C59-0F5B6E1D2A31")!),
            spaces: (0..<spaces).map { _ in SpaceID() },
            settings: ["later": .object(["kept": .bool(true), "count": .number(3)])])
    }

    private static func isUnreadable(_ error: (any Error)?) -> Bool {
        guard let storeError = error as? DocumentStoreError, case .unreadable = storeError else { return false }
        return true
    }

    // MARK: - Create, save and load

    @Test func createThenLoadRoundTrips() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = Self.sample()
        try await fixture.store().create(document)
        let loaded = try await fixture.store().load()
        #expect(loaded.document == document)
        #expect(loaded.recovery == nil)
    }

    @Test func theFileIsPrettyJSONWithSortedKeysAndItsSchemaVersion() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        try await fixture.store().create(Self.sample())
        let text = try String(contentsOf: fixture.file, encoding: .utf8)
        #expect(text.contains("\n"))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(object["schemaVersion"] as? Int == 1)
        #expect(object["savedAt"] as? String == "2026-11-10T14:30:00Z")
        #expect(object["id"] as? String == "5F0C1B7E-3A0D-4B0E-9C59-0F5B6E1D2A31")
        let keys = ["\"id\"", "\"savedAt\"", "\"schemaVersion\"", "\"settings\"", "\"spaces\""]
        let positions = keys.compactMap { text.range(of: $0)?.lowerBound }
        #expect(positions.count == keys.count)
        #expect(positions == positions.sorted())
    }

    @Test func savesLeaveNoStrayFilesAndKeepTheSafetyCopyInStep() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store()
        var document = Self.sample()
        try await store.create(document)
        for _ in 0..<3 {
            fixture.clock.advance(by: 60)
            document.spaces.append(SpaceID())
            try await store.save(document)
            let saved = try Data(contentsOf: fixture.file)
            let safetyCopy = try Data(contentsOf: fixture.safetyCopy(of: document))
            #expect(saved == safetyCopy)
        }
        #expect(TestFiles.names(in: fixture.metadata) == ["library.json", "backups"])
        #expect(TestFiles.names(in: fixture.owner) == [".elenath"])
    }

    @Test func createRefusesAnExistingDocumentAndAMissingFolder() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let first = Self.sample()
        try await fixture.store().create(first)
        await #expect(throws: (any Error).self) {
            try await fixture.store().create(LibraryDocument())
        }
        #expect(try await fixture.store().load().document == first)

        let gone = DocumentStore<LibraryDocument>(
            owner: fixture.folder.child("Gone"), metadataFolderName: ".elenath", safetyDirectory: fixture.safety,
            knownDocumentID: nil, fileSystem: LocalFileSystem(), timeSource: fixture.clock, backupInterval: 3600,
            maxBackups: 10)
        await #expect(throws: (any Error).self) {
            try await gone.create(Self.sample())
        }
        #expect(!TestFiles.exists(fixture.folder.child("Gone")))
    }

    // MARK: - Backups

    @Test func backupsAreMadeAtMostOncePerIntervalAndPruned() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store(backupInterval: 3600, maxBackups: 2)
        var document = Self.sample()
        try await store.create(document)
        #expect(fixture.backupNames.isEmpty)

        fixture.clock.advance(by: 60)
        document.spaces.append(SpaceID())
        try await store.save(document)
        #expect(fixture.backupNames == ["library-20261110-143100.json"])

        // Within the hour: no second backup.
        fixture.clock.advance(by: 600)
        document.spaces.append(SpaceID())
        try await store.save(document)
        #expect(fixture.backupNames == ["library-20261110-143100.json"])

        // Two more hours apart: the oldest goes.
        for _ in 0..<2 {
            fixture.clock.advance(by: 3700)
            document.spaces.append(SpaceID())
            try await store.save(document)
        }
        #expect(fixture.backupNames.count == 2)
        #expect(!fixture.backupNames.contains("library-20261110-143100.json"))
    }

    @Test func otherFilesInTheBackupsFolderAreLeftAlone() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store(backupInterval: 0, maxBackups: 1)
        var document = Self.sample()
        try await store.create(document)
        try FileManager.default.createDirectory(at: fixture.backups, withIntermediateDirectories: true)
        let stray = fixture.backups.appending(component: "notes.txt", directoryHint: .notDirectory)
        try Data("mine".utf8).write(to: stray)
        for _ in 0..<3 {
            fixture.clock.advance(by: 5)
            document.spaces.append(SpaceID())
            try await store.save(document)
        }
        #expect(TestFiles.exists(stray))
        #expect(fixture.backupNames.filter { $0.hasPrefix("library-") }.count == 1)
    }

    // MARK: - Recovery

    @Test func aDamagedFileIsRecoveredFromTheNewestBackupAndSetAside() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store(backupInterval: 0)
        var document = Self.sample(spaces: 1)
        try await store.create(document)
        fixture.clock.advance(by: 60)
        document.spaces.append(SpaceID())
        let previous = document
        try await store.save(document)  // backs up the one-space version
        fixture.clock.advance(by: 60)
        document.spaces.append(SpaceID())
        try await store.save(document)  // backs up the two-space version
        // Lose the safety copy and damage the file: the newest backup holds the two-space version.
        try FileManager.default.removeItem(at: fixture.safety)
        try Data("{ not json".utf8).write(to: fixture.file)
        fixture.clock.advance(by: 60)

        let loaded = try await fixture.store().load()
        #expect(loaded.document == previous)
        let recovery = try #require(loaded.recovery)
        guard case .backup = recovery.source else {
            Issue.record("expected a backup, got \(recovery.source)")
            return
        }
        let aside = try #require(recovery.damagedFileMovedTo)
        #expect(aside.lastPathComponent == "library.corrupt-20261110-143300.json")
        #expect(try Data(contentsOf: aside) == Data("{ not json".utf8))
        // The recovered document is written back.
        #expect(try await fixture.store().load().recovery == nil)
    }

    @Test func aNewerSafetyCopyWinsOverTheBackups() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store(backupInterval: 0)
        var document = Self.sample(spaces: 1)
        try await store.create(document)
        fixture.clock.advance(by: 60)
        document.spaces.append(SpaceID())
        try await store.save(document)
        try FileManager.default.removeItem(at: fixture.file)

        let loaded = try await fixture.store(knownID: document.documentID).load()
        #expect(loaded.document == document)
        guard case .safetyCopy = try #require(loaded.recovery).source else {
            Issue.record("expected the safety copy")
            return
        }
        #expect(loaded.recovery?.damagedFileMovedTo == nil)
    }

    /// The write that restores a backup can be the last one that works, so what must not come back never reaches the
    /// file.
    @Test func aBackupIsChangedBeforeItIsWritten() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = try await Self.makeDocument(in: fixture)
        try FileManager.default.removeItem(at: fixture.safety)
        try FileManager.default.removeItem(at: fixture.file)
        let files = FaultyFileSystem(failingWritesUnder: fixture.metadata)
        files.allowWrites(1)

        let loaded = try await fixture.store(knownID: document.documentID, fileSystem: files).load { $0.spaces = [] }
        #expect(loaded.document.spaces.isEmpty)
        #expect(loaded.document.settings == document.settings)
        #expect(loaded.recovery?.wasChanged == true)
        #expect(loaded.recovery?.recoveredSavedAt == Self.start)
        let written = try Data(contentsOf: fixture.file)
        let decoded = try DocumentCodec.decode(LibraryDocument.self, from: written)
        #expect(decoded.document == loaded.document)
        #expect(decoded.savedAt == fixture.clock.now)
        #expect(try Data(contentsOf: fixture.safetyCopy(of: document)) == written)
    }

    @Test func onlyWhatComesFromABackupIsChanged() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = try await Self.makeDocument(in: fixture)
        let current = try Data(contentsOf: fixture.file)
        // Neither the file itself nor the safety copy, which is the newest state.
        for isMissing in [false, true] {
            if isMissing { try FileManager.default.removeItem(at: fixture.file) }
            let loaded = try await fixture.store(knownID: document.documentID).load { $0.spaces = [] }
            #expect(loaded.document == document)
            #expect(loaded.recovery?.wasChanged == (isMissing ? false : nil))
            #expect(try Data(contentsOf: fixture.file) == current)
        }

        // A backup that needs no change is restored byte for byte.
        try FileManager.default.removeItem(at: fixture.file)
        try FileManager.default.removeItem(at: fixture.safety)
        let loaded = try await fixture.store().load { $0.spaces = $0.spaces.filter { _ in true } }
        #expect(loaded.recovery?.wasChanged == false)
        let backup = fixture.backups.appending(component: try #require(fixture.backupNames.first))
        #expect(try Data(contentsOf: fixture.file) == Data(contentsOf: backup))
        #expect(!TestFiles.exists(fixture.safety))
    }

    /// A folder copied in Finder has the backups of its original, so an id that only they say can be another document's.
    /// A store that took it for its own before a file has it would restore the original's safety copy as it is.
    @Test func anIDFromABackupIsAGuessUntilTheFileHasIt() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = try await Self.makeDocument(in: fixture)
        try FileManager.default.removeItem(at: fixture.file)
        let disk = FaultyFileSystem(failingWritesUnder: fixture.file)
        let store = fixture.store(fileSystem: disk)
        for allowedWrites in [0, 1] {
            disk.allowWrites(allowedWrites)
            let loaded = try await store.load { $0.spaces = [] }
            #expect(loaded.recovery?.source == .safetyCopy(fixture.safetyCopy(of: document)))
            #expect(loaded.recovery?.hasGuessedID == true)
            #expect(loaded.document.spaces.isEmpty)
            #expect(TestFiles.exists(fixture.file) == (allowedWrites == 1))
        }

        try FileManager.default.removeItem(at: fixture.file)
        disk.allowWrites(1)
        let loaded = try await store.load { $0.spaces = [] }
        #expect(loaded.recovery?.hasGuessedID == false)
        #expect(loaded.document == document)

        // The store knows another id, which was never written.
        try FileManager.default.removeItem(at: fixture.file)
        #expect(try await fixture.store(knownID: UUID()).load().recovery?.hasGuessedID == true)
    }

    @Test func undecodableCopiesAreSkipped() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store(backupInterval: 0)
        var document = Self.sample(spaces: 1)
        let original = document
        try await store.create(document)
        fixture.clock.advance(by: 60)
        document.spaces.append(SpaceID())
        try await store.save(document)
        try Data("garbage".utf8).write(to: fixture.safetyCopy(of: document))
        let broken = fixture.backups.appending(component: "library-20270101-000000.json", directoryHint: .notDirectory)
        try Data("garbage".utf8).write(to: broken)
        try Data("garbage".utf8).write(to: fixture.file)

        let loaded = try await fixture.store().load()
        #expect(loaded.document == original)
        #expect(TestFiles.exists(broken))
    }

    @Test func nothingToLoadIsMissingAndAMissingFolderIsNeverRecreated() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        await #expect(throws: DocumentStoreError.missing) {
            try await fixture.store().load()
        }
        let goneOwner = fixture.folder.child("Gone")
        let gone = DocumentStore<LibraryDocument>(
            owner: goneOwner, metadataFolderName: ".elenath", safetyDirectory: fixture.safety,
            knownDocumentID: nil, fileSystem: LocalFileSystem(), timeSource: fixture.clock, backupInterval: 3600,
            maxBackups: 10)
        await #expect(throws: DocumentStoreError.missing) {
            try await gone.load()
        }
        await #expect(throws: (any Error).self) {
            try await gone.save(Self.sample())
        }
        #expect(!TestFiles.exists(goneOwner))
        #expect(!TestFiles.exists(fixture.safety))
    }

    @Test func aDamagedFileWithNothingToRecoverFromIsLeftInPlace() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        try FileManager.default.createDirectory(at: fixture.metadata, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: fixture.file)
        var caught: (any Error)?
        do {
            _ = try await fixture.store().load()
        } catch {
            caught = error
        }
        #expect(Self.isUnreadable(caught))
        #expect(try Data(contentsOf: fixture.file) == Data("{ not json".utf8))
        #expect(TestFiles.names(in: fixture.metadata) == ["library.json"])
    }

    /// What certainly isn't a settings file.
    enum Impostor: CaseIterable {
        case link, brokenLink, folder, pipe

        func take(_ place: URL, pointingAt target: URL) throws {
            switch self {
            case .link:
                try FileManager.default.createSymbolicLink(at: place, withDestinationURL: target)
            case .brokenLink:
                try FileManager.default.createSymbolicLink(
                    at: place, withDestinationURL: target.deletingLastPathComponent().appending(component: "gone.json"))
            case .folder:
                try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
                try FileManager.default.copyItem(at: target, to: place.appending(component: "keep me"))
            case .pipe:
                try FileSafetyTests.makePipe(at: place)
            }
        }
    }

    /// It is damage and no matter of trying again. A link isn't followed, even to a good library file.
    @Test(arguments: Impostor.allCases)
    func somethingElseInTheFilesPlaceIsSetAside(_ impostor: Impostor) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store(backupInterval: 0)
        var document = Self.sample(spaces: 1)
        let original = document
        try await store.create(document)
        fixture.clock.advance(by: 60)
        document.spaces.append(SpaceID())
        try await store.save(document)  // backs up the one-space version
        try FileManager.default.removeItem(at: fixture.safety)
        let elsewhere = try fixture.folder.makeDirectory("Elsewhere")
        let target = elsewhere.appending(component: "library.json", directoryHint: .notDirectory)
        try DocumentCodec.encode(LibraryDocument(), savedAt: fixture.clock.now).write(to: target)
        let outside = TestFiles.snapshot(of: elsewhere)
        try FileManager.default.removeItem(at: fixture.file)
        try impostor.take(fixture.file, pointingAt: target)

        let loaded = try await fixture.store().load()
        #expect(loaded.document == original)
        let aside = try #require(loaded.recovery?.damagedFileMovedTo)
        #expect(aside.lastPathComponent == "library.corrupt-20261110-143100.json")
        #expect(try await fixture.store().load().recovery == nil)
        #expect(LocalFileSystem().info(at: aside)?.isSymbolicLink == (impostor == .link || impostor == .brokenLink))
        #expect(TestFiles.names(in: aside) == (impostor == .folder ? ["keep me"] : []))

        // The same before the first save of a store that hasn't loaded.
        fixture.clock.advance(by: 60)
        try FileManager.default.removeItem(at: fixture.file)
        try impostor.take(fixture.file, pointingAt: target)
        try await fixture.store().save(document)
        #expect(try await fixture.store().load().document == document)
        #expect(fixture.namesSetAside.count == 2)
        #expect(TestFiles.snapshot(of: elsewhere) == outside)
    }

    // MARK: - Newer schema

    @Test func aNewerSchemaOpensReadOnlyAndIsNeverOverwritten() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        try FileManager.default.createDirectory(at: fixture.metadata, withIntermediateDirectories: true)
        let newer = Data(
            #"{"schemaVersion": 2, "id": "5F0C1B7E-3A0D-4B0E-9C59-0F5B6E1D2A31", "future": true}"#.utf8)
        try newer.write(to: fixture.file)

        let store = fixture.store()
        await #expect(throws: DocumentStoreError.newerSchema(found: 2, supported: 1)) {
            try await store.load()
        }
        await #expect(throws: DocumentStoreError.readOnly) {
            try await store.save(Self.sample())
        }
        // A store that never loaded checks before its first save, too.
        await #expect(throws: DocumentStoreError.readOnly) {
            try await fixture.store().save(Self.sample())
        }
        #expect(try Data(contentsOf: fixture.file) == newer)
        #expect(TestFiles.names(in: fixture.metadata) == ["library.json"])
    }

    @Test func aSaveAfterAFailedLoadSetsTheDamagedFileAside() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        try FileManager.default.createDirectory(at: fixture.metadata, withIntermediateDirectories: true)
        try Data("damaged".utf8).write(to: fixture.file)
        let store = fixture.store()
        _ = try? await store.load()
        let document = Self.sample()
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
        #expect(fixture.namesSetAside.count == 1)
    }

    // MARK: - Failing disks

    @Test func aFailedWriteKeepsThePreviousFile() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = Self.sample()
        try await fixture.store().create(document)
        let before = try Data(contentsOf: fixture.file)

        let failing = fixture.store(fileSystem: FaultyFileSystem(failingWritesUnder: fixture.metadata))
        _ = try await failing.load()
        var changed = document
        changed.spaces.append(SpaceID())
        await #expect(throws: (any Error).self) {
            try await failing.save(changed)
        }
        #expect(try Data(contentsOf: fixture.file) == before)
    }

    @Test func aFailedSafetyCopyDoesNotFailTheSave() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store(fileSystem: FaultyFileSystem(failingWritesUnder: fixture.safety))
        let document = Self.sample()
        try await store.create(document)
        #expect(try await fixture.store().load().document == document)
        #expect(!TestFiles.exists(fixture.safetyCopy(of: document)))
    }

    // MARK: - A file that can't be read just now

    /// A document with an older backup and a safety copy, as after some days of use.
    private static func makeDocument(in fixture: Fixture) async throws -> LibraryDocument {
        let store = fixture.store()
        var document = sample()
        try await store.create(document)
        fixture.clock.advance(by: 7200)
        document.spaces.append(SpaceID())
        try await store.save(document)
        fixture.clock.advance(by: 7200)
        #expect(fixture.backupNames.count == 1)
        return document
    }

    @Test func aFileThatCannotBeReadIsLeftAlone() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = try await Self.makeDocument(in: fixture)
        let before = TestFiles.snapshot(of: fixture.folder.url)
        let files = UnreadableFileSystem(base: LocalFileSystem())
        files.forbid("library.json")

        let store = fixture.store(knownID: document.documentID, fileSystem: files)
        let caught = await #expect(throws: DocumentStoreError.self) { try await store.load() }
        #expect(storeErrorIsUnavailable(caught))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        files.allow("library.json")
        let loaded = try await store.load()
        #expect(loaded.document == document)
        #expect(loaded.recovery == nil)
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
    }

    /// What a store did before its first save.
    enum Beforehand: CaseIterable {
        case nothing, load
        /// A `load()`, and then one that failed.
        case failedLoad
    }

    /// The calendar saves again when the file can be read, and is still the one it knows. A store that never loaded
    /// knows none, so it goes over nothing.
    @Test(arguments: Beforehand.allCases)
    func aSaveOverAFileThatCannotBeReadFailsUntilItCan(beforehand: Beforehand) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var document = try await Self.makeDocument(in: fixture)
        let current = try Data(contentsOf: fixture.file)
        let files = UnreadableFileSystem(base: LocalFileSystem())
        let store = fixture.store(knownID: document.documentID, fileSystem: files)
        if beforehand != .nothing {
            _ = try await store.load()
        }
        let before = TestFiles.snapshot(of: fixture.folder.url)
        files.forbid("library.json")
        if beforehand == .failedLoad {
            _ = try? await store.load()
        }
        document.spaces.append(SpaceID())
        for _ in 0..<2 {
            let caught = await #expect(throws: DocumentStoreError.self) { try await store.save(document) }
            #expect(storeErrorIsUnavailable(caught))
            #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        }

        files.allow("library.json")
        if beforehand == .nothing {
            await #expect(throws: DocumentStoreError.changedOnDisk) { try await store.save(document) }
            #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
            _ = try await store.load()
        }
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
        // The file it replaced was backed up as usual, and nothing was set aside.
        #expect(TestFiles.names(in: fixture.metadata) == ["library.json", "backups"])
        let newest = try #require(fixture.backupNames.last)
        #expect(try Data(contentsOf: fixture.backups.appending(component: newest)) == current)
    }

    /// How a `load()` fails while another version of the file arrives.
    enum FailedLoad: CaseIterable {
        /// The file can't be read for a moment.
        case unreadable
        /// The same, at the first `load()` of the store, which therefore knows no version at all.
        case unreadableAtFirst
        /// The library folder is gone for a moment.
        case folderGone
    }

    @Test(arguments: FailedLoad.allCases)
    func aFileThatChangedUnreadIsNotSavedOver(failure: FailedLoad) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var document = try await Self.makeDocument(in: fixture)
        let files = UnreadableFileSystem(base: LocalFileSystem())
        let store = fixture.store(knownID: document.documentID, fileSystem: files)
        if failure != .unreadableAtFirst {
            _ = try await store.load()
        }
        if failure == .folderGone {
            try await Self.loadWhileTheFolderIsGone(store, in: fixture)
        } else {
            files.forbid("library.json")
            let caught = await #expect(throws: DocumentStoreError.self) { try await store.load() }
            #expect(storeErrorIsUnavailable(caught))
            files.allow("library.json")
        }
        // From a sync, or a copy the user put back.
        var other = document
        other.settings["later"] = .string("from another Mac")
        try DocumentCodec.encode(other, savedAt: fixture.clock.now).write(to: fixture.file)
        let before = TestFiles.snapshot(of: fixture.folder.url)

        document.spaces.append(SpaceID())
        for _ in 0..<2 {
            await #expect(throws: DocumentStoreError.changedOnDisk) { try await store.save(document) }
            #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        }
        #expect(try await store.load().document == other)
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
    }

    private static func loadWhileTheFolderIsGone(
        _ store: DocumentStore<LibraryDocument>, in fixture: Fixture
    ) async throws {
        let away = fixture.folder.child("Away")
        try FileManager.default.moveItem(at: fixture.owner, to: away)
        await #expect(throws: DocumentStoreError.missing) { try await store.load() }
        try FileManager.default.moveItem(at: away, to: fixture.owner)
    }

    /// How a store got to know the version in the file.
    enum Knowing: CaseIterable {
        case loaded, created, saved, restored
    }

    /// Has `store` get to know a new file. Returns the document in it.
    private static func makeKnown(
        _ knowing: Knowing, to store: DocumentStore<LibraryDocument>, in fixture: Fixture
    ) async throws -> LibraryDocument {
        var document = sample()
        try await (knowing == .loaded ? fixture.store() : store).create(document)
        switch knowing {
        case .created:
            break
        case .loaded:
            _ = try await store.load()
        case .saved:
            document.spaces.append(SpaceID())
            try await store.save(document)
        case .restored:
            try Data("damaged".utf8).write(to: fixture.file)
            #expect(try await store.load().recovery != nil)
        }
        return document
    }

    @Test(arguments: Knowing.allCases)
    func aFileTheStoreKnowsIsSavedOverAfterAFailedLoad(knowing: Knowing) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store()
        var document = try await Self.makeKnown(knowing, to: store, in: fixture)
        let aside = fixture.namesSetAside
        try await Self.loadWhileTheFolderIsGone(store, in: fixture)

        document.spaces.append(SpaceID())
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
        // Replaced, not set aside as damaged.
        #expect(fixture.namesSetAside == aside)
    }

    // MARK: - A file that changed, and nobody has said so

    private static let newerFile = #"{"schemaVersion": 2, "id": "5F0C1B7E-3A0D-4B0E-9C59-0F5B6E1D2A31"}"#

    /// No `load()` failed: the watcher tells a moment later than the file changes, and a save can be quicker.
    @Test(arguments: Knowing.allCases)
    func aVersionThatArrivedUnseenIsNotSavedOver(knowing: Knowing) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store()
        var document = try await Self.makeKnown(knowing, to: store, in: fixture)
        // From a sync, or a copy the user put back.
        var other = document
        other.settings["later"] = .string("from another Mac")
        try DocumentCodec.encode(other, savedAt: fixture.clock.now).write(to: fixture.file)
        let before = TestFiles.snapshot(of: fixture.folder.url)

        document.spaces.append(SpaceID())
        for _ in 0..<2 {
            await #expect(throws: DocumentStoreError.changedOnDisk) { try await store.save(document) }
            #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        }
        #expect(try await store.load().document == other)
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
    }

    /// The store knew it once. But it doesn't hold what came after it, and the user can have put it back on purpose.
    @Test(arguments: [Knowing.loaded, .saved])
    func anOlderVersionThatIsBackIsNotSavedOver(knowing: Knowing) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let store = fixture.store()
        var document = Self.sample()
        try await store.create(document)
        let older = try Data(contentsOf: fixture.file)
        document.spaces.append(SpaceID())
        if knowing == .loaded {
            try DocumentCodec.encode(document, savedAt: fixture.clock.now).write(to: fixture.file)
            _ = try await store.load()
        } else {
            try await store.save(document)
        }

        try older.write(to: fixture.file)
        document.spaces.append(SpaceID())
        await #expect(throws: DocumentStoreError.changedOnDisk) { try await store.save(document) }
        #expect(try Data(contentsOf: fixture.file) == older)
        #expect(try await store.load().isNewVersion)
    }

    @Test func aNewerSchemaThatArrivedUnseenIsNeverOverwritten() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var document = try await Self.makeDocument(in: fixture)
        let store = fixture.store()
        _ = try await store.load()
        try Data(Self.newerFile.utf8).write(to: fixture.file)
        let before = TestFiles.snapshot(of: fixture.folder.url)

        document.spaces.append(SpaceID())
        for _ in 0..<2 {
            await #expect(throws: DocumentStoreError.readOnly) { try await store.save(document) }
            #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        }
    }

    /// Also when the older Elenath's file is back meanwhile. That `load()` can fail, because a save looks for itself.
    @Test(arguments: [false, true], [false, true])
    func aStoreThatMetANewerSchemaIsReadOnlyUntilTheNextLoad(inALoad: Bool, nextLoadWorks: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var document = try await Self.makeDocument(in: fixture)
        let files = UnreadableFileSystem(base: LocalFileSystem())
        let store = fixture.store(fileSystem: files)
        _ = try await store.load()
        let current = try Data(contentsOf: fixture.file)
        try Data(Self.newerFile.utf8).write(to: fixture.file)
        document.spaces.append(SpaceID())
        if inALoad {
            await #expect(throws: DocumentStoreError.newerSchema(found: 2, supported: 1)) { try await store.load() }
        } else {
            await #expect(throws: DocumentStoreError.readOnly) { try await store.save(document) }
        }

        try current.write(to: fixture.file)
        await #expect(throws: DocumentStoreError.readOnly) { try await store.save(document) }
        #expect(try Data(contentsOf: fixture.file) == current)

        if !nextLoadWorks {
            files.forbid("library.json")
        }
        _ = try? await store.load()
        files.allow("library.json")
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
    }

    /// Nil: the file is gone, so there is nothing to go over.
    @Test(arguments: [nil, "damaged"])
    func aFileLostOrDamagedUnseenIsSavedAgain(contents: String?) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var document = try await Self.makeDocument(in: fixture)
        let store = fixture.store()
        _ = try await store.load()
        try FileManager.default.removeItem(at: fixture.file)
        if let contents {
            try Data(contents.utf8).write(to: fixture.file)
        }

        document.spaces.append(SpaceID())
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
        let aside = try fixture.namesSetAside.map {
            try String(contentsOf: fixture.metadata.appending(component: $0), encoding: .utf8)
        }
        #expect(aside == [contents].compactMap { $0 })
    }

    /// The user hears why, in the disk's own words.
    @Test func aDamagedFileThatCannotBeMovedIsNotSavedOver() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var document = try await Self.makeDocument(in: fixture)
        let files = HookedFileSystem()
        let store = fixture.store(fileSystem: files)
        _ = try await store.load()
        try Data("damaged".utf8).write(to: fixture.file)
        let before = TestFiles.snapshot(of: fixture.folder.url)
        files.setHook { change, _ in
            if change == .move { throw CocoaError(.fileWriteNoPermission) }
        }

        document.spaces.append(SpaceID())
        let error = await #expect(throws: CocoaError.self) { try await store.save(document) }
        #expect(error?.code == .fileWriteNoPermission)
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        files.setHook(nil)
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
    }

    /// What is there stays in its place until there is something to put there.
    @Test func aDocumentThatCannotBeEncodedChangesNothing() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var document = try await Self.makeDocument(in: fixture)
        let store = fixture.store()
        _ = try await store.load()
        try Data("damaged".utf8).write(to: fixture.file)
        let before = TestFiles.snapshot(of: fixture.folder.url)

        document.settings["not in JSON"] = .number(.nan)
        await #expect(throws: EncodingError.self) { try await store.save(document) }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
    }

    // MARK: - Writes that threw

    /// What a store was writing.
    enum Writing: CaseIterable {
        case created, saved, restored
    }

    /// A write can throw though it got there. The version in the file is Elenath's own then, and nobody's change.
    @Test(arguments: Writing.allCases, [false, true])
    func aWriteThatThrewCanHaveGotThere(writing: Writing, loadsNext: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let disk = FaultyFileSystem(failingWritesUnder: fixture.file)
        disk.failAfterWriting(true)
        let store = fixture.store(fileSystem: disk)
        var document = Self.sample()
        if writing != .created {
            disk.allowWrites(1)
            try await store.create(document)
        }
        switch writing {
        case .created:
            await #expect(throws: CocoaError.self) { try await store.create(document) }
        case .saved:
            document.spaces.append(SpaceID())
            await #expect(throws: CocoaError.self) { try await store.save(document) }
        case .restored:
            try Data("damaged".utf8).write(to: fixture.file)
            #expect(try await store.load().recovery != nil)
        }
        #expect(try await fixture.store().load().document == document)

        if loadsNext {
            #expect(try await !store.load().isNewVersion)
        }
        document.spaces.append(SpaceID())
        disk.allowWrites(1)
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
    }

    /// Any of them can be the one that got there, and not only the last.
    @Test func theFirstOfTwoWritesThatThrewCanHaveGotThere() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let disk = FaultyFileSystem(failingWritesUnder: fixture.file)
        disk.allowWrites(1)
        let store = fixture.store(fileSystem: disk)
        var document = Self.sample()
        try await store.create(document)
        for getsThere in [true, false] {
            disk.failAfterWriting(getsThere)
            document.spaces.append(SpaceID())
            await #expect(throws: CocoaError.self) { try await store.save(document) }
        }
        #expect(try await fixture.store().load().document.spaces.count == document.spaces.count - 1)

        disk.allowWrites(1)
        try await store.save(document)
        #expect(try await fixture.store().load().document == document)
    }

    /// Once the store knows the file again, what it had tried to write is an older version like any other.
    @Test(arguments: [Knowing.loaded, .saved])
    func aWriteThatThrewIsForgottenOnceTheFileIsKnown(knowing: Knowing) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let disk = FaultyFileSystem(failingWritesUnder: fixture.file)
        disk.failAfterWriting(true)
        disk.allowWrites(1)
        let store = fixture.store(fileSystem: disk)
        var document = Self.sample()
        try await store.create(document)
        document.spaces.append(SpaceID())
        await #expect(throws: CocoaError.self) { try await store.save(document) }
        let tried = try Data(contentsOf: fixture.file)

        document.spaces.append(SpaceID())
        disk.allowWrites(.max)
        if knowing == .loaded {
            try DocumentCodec.encode(document, savedAt: fixture.clock.now).write(to: fixture.file)
            #expect(try await store.load().isNewVersion)
        } else {
            try await store.save(document)
        }
        // From a sync, or a copy the user put back.
        try tried.write(to: fixture.file)
        await #expect(throws: DocumentStoreError.changedOnDisk) { try await store.save(document) }
        #expect(try Data(contentsOf: fixture.file) == tried)
        #expect(try await store.load().isNewVersion)
    }

    /// The calendar tells by it whether the file still says what a change that couldn't be saved was made in.
    @Test func aLoadSaysWhetherItReadAnotherVersion() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var document = try await Self.makeDocument(in: fixture)
        let files = UnreadableFileSystem(base: LocalFileSystem())
        let store = fixture.store(fileSystem: files)
        #expect(try await store.load().isNewVersion)
        #expect(try await !store.load().isNewVersion)

        document.spaces.append(SpaceID())
        try await store.save(document)
        #expect(try await !store.load().isNewVersion)

        // From a sync, or a copy the user put back.
        document.settings["later"] = .string("from another Mac")
        try DocumentCodec.encode(document, savedAt: fixture.clock.now).write(to: fixture.file)
        #expect(try await store.load().isNewVersion)

        files.forbid("library.json")
        await #expect(throws: DocumentStoreError.self) { try await store.load() }
        files.allow("library.json")
        #expect(try await !store.load().isNewVersion)

        try Data("damaged".utf8).write(to: fixture.file)
        let restored = try await store.load()
        #expect(restored.recovery != nil)
        #expect(restored.isNewVersion)
        #expect(try await !store.load().isNewVersion)
    }

    /// The safety copy is the newest state. A backup in its place would bring back what was changed since.
    @Test(arguments: [false, true], [false, true])
    func anOlderBackupNeverTakesThePlaceOfASafetyCopy(fileIsMissing: Bool, copyIsSeen: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = try await Self.makeDocument(in: fixture)
        if fileIsMissing {
            try FileManager.default.removeItem(at: fixture.file)
        } else {
            try Data("damaged".utf8).write(to: fixture.file)
        }
        let before = TestFiles.snapshot(of: fixture.folder.url)
        let folders = UnlistableFileSystem(base: LocalFileSystem())
        let files = UnreadableFileSystem(base: folders)
        let copy = fixture.safetyCopy(of: document)
        if copyIsSeen {
            files.forbid(copy.lastPathComponent)
        } else {
            files.hide(copy.lastPathComponent)
            folders.forbid("Safety")
        }

        // With a change to what comes from a backup, which would go to the safety copy too.
        let store = fixture.store(knownID: document.documentID, fileSystem: files)
        let caught = await #expect(throws: DocumentStoreError.self) { try await store.load { $0.settings = [:] } }
        #expect(storeErrorIsUnavailable(caught))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        files.allow(copy.lastPathComponent)
        folders.allow("Safety")
        let loaded = try await store.load { $0.settings = [:] }
        #expect(loaded.document == document)
        #expect(loaded.recovery?.source == .safetyCopy(copy))
    }

    /// A new Mac has no folder of safety copies yet, and what isn't a file holds no settings.
    @Test(arguments: [Impostor?.none, .link, .brokenLink, .folder, .pipe])
    func aBackupComesBackWhereThereIsNoSafetyCopy(impostor: Impostor?) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = try await Self.makeDocument(in: fixture)
        let current = fixture.folder.child("current.json")
        try FileManager.default.moveItem(at: fixture.file, to: current)
        try FileManager.default.removeItem(at: fixture.safety)
        if let impostor {
            try FileManager.default.createDirectory(at: fixture.safety, withIntermediateDirectories: false)
            try impostor.take(fixture.safetyCopy(of: document), pointingAt: current)
        }
        let loaded = try await fixture.store(knownID: document.documentID).load()
        #expect(loaded.document.spaces == Array(document.spaces.dropLast()))
        #expect(loaded.recovery != nil)
    }

    /// What the disk says about a file that is there but can't be looked at.
    enum HalfSeen: CaseIterable {
        /// Its folder is listed with it.
        case listed
        /// Its folder can't be listed.
        case folderNotListed
        /// Neither its folder nor the folder that one is in can be listed.
        case nothingListed

        func hide(_ files: UnreadableFileSystem, _ folders: UnlistableFileSystem) {
            files.hide("library.json")
            if self != .listed { folders.forbid(".elenath") }
            if self == .nothingListed { folders.forbid("Library") }
        }
    }

    @Test(arguments: HalfSeen.allCases)
    func aFileThatMayBeThereIsNeverTakenForMissing(seen: HalfSeen) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = try await Self.makeDocument(in: fixture)
        let before = TestFiles.snapshot(of: fixture.folder.url)
        let folders = UnlistableFileSystem(base: LocalFileSystem())
        let files = UnreadableFileSystem(base: folders)
        seen.hide(files, folders)

        // Not recovered from the safety copy, which the known id finds, and not reported as missing.
        let load = await #expect(throws: DocumentStoreError.self) {
            try await fixture.store(knownID: document.documentID, fileSystem: files).load()
        }
        #expect(storeErrorIsUnavailable(load))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        // Not overwritten, neither by a new document nor by a save.
        await #expect(throws: (any Error).self) {
            try await fixture.store(fileSystem: files).create(LibraryDocument())
        }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        let save = await #expect(throws: DocumentStoreError.self) {
            try await fixture.store(fileSystem: files).save(LibraryDocument())
        }
        #expect(storeErrorIsUnavailable(save))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
    }

    @Test func aNewDocumentIsNotWrittenWhereOneMayBe() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let folders = UnlistableFileSystem(base: LocalFileSystem())
        folders.forbid("Library")
        let store = fixture.store(fileSystem: folders)
        let caught = await #expect(throws: DocumentStoreError.self) { try await store.create(Self.sample()) }
        #expect(storeErrorIsUnavailable(caught))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == ["Library": nil])

        // Listed without it, the file is missing for certain.
        folders.allow("Library")
        try await store.create(Self.sample())
        #expect(try await store.load().document.id == Self.sample().id)
    }

    @Test func aFileMissingForCertainIsRecoveredFromTheSafetyCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let document = try await Self.makeDocument(in: fixture)
        // Its folder can't be listed, because it's gone: the library's listing says so.
        try FileManager.default.removeItem(at: fixture.metadata)
        let loaded = try await fixture.store(knownID: document.documentID).load()
        #expect(loaded.document == document)
        #expect(loaded.recovery != nil)
    }
}

struct DocumentCodecTests {
    @Test func savedAtIsRoundedToWholeSeconds() throws {
        let document = LibraryDocument()
        let data = try DocumentCodec.encode(document, savedAt: Date(timeIntervalSince1970: 1_794_321_000.6))
        let decoded = try DocumentCodec.decode(LibraryDocument.self, from: data)
        #expect(decoded.savedAt == Date(timeIntervalSince1970: 1_794_321_001))
        #expect(decoded.document == document)
        #expect(decoded.schemaVersion == 1)
    }

    @Test func unknownSettingsAreKept() throws {
        let json = #"""
            {"schemaVersion": 1, "id": "5F0C1B7E-3A0D-4B0E-9C59-0F5B6E1D2A31",
             "settings": {"future": {"list": [1, "two", null, false]}}}
            """#
        let decoded = try DocumentCodec.decode(LibraryDocument.self, from: Data(json.utf8))
        let expected: JSONValue = .object(["list": .array([.number(1), .string("two"), .null, .bool(false)])])
        #expect(decoded.document.settings["future"] == expected)
        #expect(decoded.document.spaces.isEmpty)
        let again = try DocumentCodec.decode(
            LibraryDocument.self, from: DocumentCodec.encode(decoded.document, savedAt: Date()))
        #expect(again.document == decoded.document)
    }

    @Test func aSpaceReadsItsSettingsAndFallsBackOnWhatItCannotRead() throws {
        let json = #"""
            {"schemaVersion": 1, "id": "0E6C3E2F-6F0B-4C55-9A1E-1D6A2B7C8D90", "color": "mauve",
             "sealed": true, "keywords": ["Uni", " lecture "]}
            """#
        let space = try DocumentCodec.decode(SpaceDocument.self, from: Data(json.utf8)).document
        #expect(space.sealed)
        #expect(space.color == .fallback)
        #expect(space.symbol == "folder")
        #expect(space.keywords == ["uni", "lecture"])
        #expect(space.description.isEmpty)
    }

    @Test func aSpacesUnknownKeysAreKept() throws {
        let json = #"""
            {"schemaVersion": 1, "savedAt": "2026-11-10T14:30:00Z", "id": "0E6C3E2F-6F0B-4C55-9A1E-1D6A2B7C8D90",
             "color": "clay", "symbol": "graduationcap", "sealed": true, "description": "Courses.",
             "keywords": ["uni"], "mascot": {"name": "owl", "eggs": [1, null, false]}, "shelf": 3}
            """#
        let space = try DocumentCodec.decode(SpaceDocument.self, from: Data(json.utf8)).document
        let savedAt = Date(timeIntervalSince1970: 1_794_321_000)
        let written = try DocumentCodec.encode(space, savedAt: savedAt)
        let before = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        #expect(try JSONDecoder().decode(JSONValue.self, from: written) == before)
        #expect(try DocumentCodec.decode(SpaceDocument.self, from: written).document == space)
    }

    @Test func aSealedValueThatIsNotABooleanMakesTheFileDamaged() {
        // "sealed" must never be guessed: the space then counts as sealed until it is restored or decided.
        let json = #"{"schemaVersion": 1, "id": "0E6C3E2F-6F0B-4C55-9A1E-1D6A2B7C8D90", "sealed": "yes"}"#
        #expect(throws: DocumentStoreError.self) {
            try DocumentCodec.decode(SpaceDocument.self, from: Data(json.utf8))
        }
    }

    @Test func newerAndDamagedFilesAreRefused() {
        let newer = #"{"schemaVersion": 9, "id": "5F0C1B7E-3A0D-4B0E-9C59-0F5B6E1D2A31"}"#
        #expect(throws: DocumentStoreError.newerSchema(found: 9, supported: 1)) {
            try DocumentCodec.decode(LibraryDocument.self, from: Data(newer.utf8))
        }
        for damaged in ["", "[]", "{}", #"{"schemaVersion": "1"}"#, #"{"schemaVersion": 0}"#, #"{"schemaVersion": 1}"#]
        {
            #expect(throws: DocumentStoreError.self) {
                try DocumentCodec.decode(LibraryDocument.self, from: Data(damaged.utf8))
            }
        }
    }

    @Test func migrationsRunInOrderBeforeDecoding() throws {
        let migrator = SchemaMigrator(
            currentVersion: 3,
            steps: [
                1: { object in object["spaces"] = [] },
                2: { object in
                    var settings = object["settings"] as? [String: Any] ?? [:]
                    settings["migrated"] = true
                    object["settings"] = settings
                },
            ])
        let old = #"{"schemaVersion": 1, "id": "5F0C1B7E-3A0D-4B0E-9C59-0F5B6E1D2A31"}"#
        let decoded = try DocumentCodec.decode(LibraryDocument.self, from: Data(old.utf8), migrator: migrator)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.document.settings["migrated"] == .bool(true))
        let missingStep = SchemaMigrator(currentVersion: 3, steps: [1: { _ in }])
        #expect(throws: DocumentStoreError.self) {
            try DocumentCodec.decode(LibraryDocument.self, from: Data(old.utf8), migrator: missingStep)
        }
    }
}
