import ElenathCore
import Foundation
import Testing

struct LibraryCatalogTests {
    private struct Fixture {
        let folder: TempFolder
        let root: URL
        let safety: URL
        let clock = TestClock(Date(timeIntervalSince1970: 1_794_321_000))
        let fileSystem: TrashingFileSystem

        init() throws {
            folder = try TempFolder()
            root = try folder.makeDirectory("Elenath")
            safety = folder.child("Safety")
            fileSystem = TrashingFileSystem(trashIn: folder.url)
        }

        /// A catalog as a fresh launch would make it; over another view of the same files with `fileSystem`, and
        /// on another Mac with `safety`.
        func catalog(
            knownLibraryID: LibraryID? = nil, fileSystem: (any FileSystem)? = nil, safety: URL? = nil
        ) -> LibraryCatalog {
            LibraryCatalog(
                root: root, safetyDirectory: safety ?? self.safety, knownLibraryID: knownLibraryID,
                fileSystem: fileSystem ?? self.fileSystem, timeSource: clock)
        }

        func space(_ name: String) -> URL {
            root.appending(component: name, directoryHint: .isDirectory)
        }

        func spaceFile(_ name: String) -> URL {
            space(name).appending(components: ".space", "space.json", directoryHint: .notDirectory)
        }

        func write(_ text: String, to path: String) throws {
            let url = root.appending(path: path, directoryHint: .notDirectory)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
            try Data(text.utf8).write(to: url)
        }

        /// What the user does in Finder.
        func swapFolders(_ first: String, _ second: String) throws {
            let aside = space("Aside")
            try FileManager.default.moveItem(at: space(first), to: aside)
            try FileManager.default.moveItem(at: space(second), to: space(first))
            try FileManager.default.moveItem(at: aside, to: space(second))
        }
    }

    // MARK: - Creating and opening

    @Test func aNewLibraryHasAnInboxAndNoSpaces() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let created = try await fixture.catalog().create()
        #expect(created.spaces.isEmpty)
        #expect(!created.isReadOnly)
        #expect(TestFiles.names(in: fixture.root) == [".elenath", "Inbox"])

        let opened = try await fixture.catalog().open()
        #expect(opened.id == created.id)
        #expect(opened.spaces.isEmpty)
        #expect(opened.recoveries.isEmpty)
        await #expect(throws: (any Error).self) {
            try await fixture.catalog().create()
        }
    }

    @Test func aFolderWithoutALibraryIsMissing() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        await #expect(throws: DocumentStoreError.missing) {
            try await fixture.catalog().open()
        }
        #expect(TestFiles.names(in: fixture.root).isEmpty)
    }

    @Test func spacesAreCreatedAsFoldersAndKeepTheirOrderAndSettings() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let uni = try await catalog.createSpace(
            named: "Uni", color: .palette(.teal), symbol: "graduationcap", description: "Courses.",
            keywords: ["Uni", "exam"])
        let redCross = try await catalog.createSpace(named: "Red Cross", color: .palette(.rose), sealed: true)
        let ideas = try await catalog.createSpace(named: "Ideas")
        #expect(TestFiles.exists(fixture.spaceFile("Uni")))
        #expect(uni.keywords == ["uni", "exam"])

        let opened = try await fixture.catalog().open()
        #expect(opened.spaces.map(\.name) == ["Uni", "Red Cross", "Ideas"])
        #expect(opened.spaces.map(\.id) == [uni.id, redCross.id, ideas.id])
        #expect(opened.spaces.map(\.isSealed) == [false, true, false])
        #expect(opened.spaces[0].symbol == "graduationcap")
        #expect(opened.spaces[0].description == "Courses.")
        #expect(opened.sealedByDefault.isEmpty)
    }

    @Test func namesAreMadeSafeAndClashesAndReservedNamesAreRefused() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let space = try await catalog.createSpace(named: " Uni: year 2/3 ")
        #expect(space.name == "Uni- year 2-3")
        await #expect(throws: LibraryCatalogError.nameTaken("uni- year 2-3")) {
            try await catalog.createSpace(named: "uni: year 2/3")
        }
        await #expect(throws: LibraryCatalogError.reservedName("Inbox")) {
            try await catalog.createSpace(named: "Inbox")
        }
        await #expect(throws: LibraryCatalogError.reservedName("Calendar")) {
            try await catalog.createSpace(named: "Calendar")
        }
        await #expect(throws: LibraryCatalogError.reservedName("Sketches.board")) {
            try await catalog.createSpace(named: "Sketches.board")
        }
        #expect(try await catalog.createSpace(named: ".hidden").name == "hidden")
    }

    @Test func aFolderMadeInFinderBecomesASpaceThatMixes() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        _ = try await fixture.catalog().create()
        try fixture.write("# Hello", to: "Travel/Packing list.md")
        try fixture.write("not a space", to: "loose file.md")
        try fixture.write("x", to: ".hidden/secret.md")
        try fixture.write("{}", to: "Sketches.board/board.json")

        let opened = try await fixture.catalog().open()
        #expect(opened.spaces.map(\.name) == ["Travel"])
        #expect(opened.spaces[0].isSealed == false)
        #expect(opened.sealedByDefault.isEmpty)
        #expect(TestFiles.exists(fixture.spaceFile("Travel")))
        // The same space, with the same id, the next time.
        let again = try await fixture.catalog().open()
        #expect(again.spaces.map(\.id) == opened.spaces.map(\.id))
    }

    @Test func spacesNotInTheSavedOrderComeLastByName() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        _ = try await catalog.createSpace(named: "Uni")
        try fixture.write("x", to: "zebra/a.md")
        try fixture.write("x", to: "Apple 10/a.md")
        try fixture.write("x", to: "apple 9/a.md")
        let opened = try await fixture.catalog().open()
        #expect(opened.spaces.map(\.name) == ["Uni", "apple 9", "Apple 10", "zebra"])
    }

    // MARK: - Sealing fails closed

    @Test func aLostSpaceFileIsRestoredFromTheSafetyCopyAndStaysSealed() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let redCross = try await catalog.createSpace(named: "Red Cross", color: .palette(.rose), sealed: true)
        try FileManager.default.removeItem(at: fixture.space("Red Cross").appending(component: ".space"))

        let opened = try await fixture.catalog().open()
        let space = try #require(opened.spaces.first)
        #expect(space.id == redCross.id)
        #expect(space.isSealed)
        #expect(space.color == .palette(.rose))
        #expect(opened.recoveries.count == 1)
        #expect(opened.sealedByDefault.isEmpty)
        #expect(TestFiles.exists(fixture.spaceFile("Red Cross")))
    }

    @Test func aKnownSpaceThatCannotBeRestoredIsSealedUntilDecided() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        // It was never sealed, but once its settings are gone Elenath can't know that.
        let uni = try await catalog.createSpace(named: "Uni")
        try FileManager.default.removeItem(at: fixture.space("Uni").appending(component: ".space"))
        let library = try #require(TestFiles.names(in: fixture.safety).first { !$0.hasSuffix(".json") })
        let safetyCopy = fixture.safety.appending(components: library, "\(uni.id.rawValue.uuidString).json")
        try FileManager.default.removeItem(at: safetyCopy)

        let reopened = fixture.catalog()
        let opened = try await reopened.open()
        let space = try #require(opened.spaces.first)
        #expect(space.id == uni.id)
        #expect(space.isSealed)
        #expect(opened.sealedByDefault == [uni.id])
        #expect(!TestFiles.exists(fixture.spaceFile("Uni")))

        // The user decides: it mixes again, and that is written down.
        var decided = space
        decided.isSealed = false
        try await reopened.update(decided)
        let after = try await fixture.catalog().open()
        #expect(after.spaces.first?.isSealed == false)
        #expect(after.sealedByDefault.isEmpty)
    }

    @Test func aDamagedSpaceFileWithNothingToRestoreFromIsSealedAndLeftInPlace() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        _ = try await fixture.catalog().create()
        try fixture.write("{ damaged", to: "Notes/.space/space.json")
        let opened = try await fixture.catalog().open()
        #expect(opened.spaces.map(\.name) == ["Notes"])
        #expect(opened.spaces[0].isSealed)
        #expect(opened.sealedByDefault.count == 1)
        #expect(try Data(contentsOf: fixture.spaceFile("Notes")) == Data("{ damaged".utf8))
    }

    @Test func aSealedValueThatIsNotABooleanSealsTheSpace() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        _ = try await fixture.catalog().create()
        try fixture.write(
            #"{"schemaVersion": 1, "id": "0E6C3E2F-6F0B-4C55-9A1E-1D6A2B7C8D90", "sealed": "no"}"#,
            to: "Notes/.space/space.json")
        let opened = try await fixture.catalog().open()
        #expect(opened.spaces[0].isSealed)
        #expect(opened.sealedByDefault.count == 1)
    }

    // MARK: - Changing spaces

    @Test func updatingASpaceSavesItsSettings() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        var space = try await catalog.createSpace(named: "Ideas")
        space.isSealed = true
        space.color = .custom(red: 1, green: 2, blue: 3)
        space.keywords = ["idea"]
        try await catalog.update(space)
        #expect(await catalog.spaces() == [space])
        #expect(try await fixture.catalog().open().spaces == [space])
        await #expect(throws: LibraryCatalogError.unknownSpace) {
            try await catalog.update(Space(name: "Nowhere"))
        }
    }

    @Test func renamingASpaceRenamesItsFolderAndKeepsItsIdentity() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let uni = try await catalog.createSpace(named: "Uni", sealed: true)
        _ = try await catalog.createSpace(named: "Ideas")
        try fixture.write("# Notes", to: "Uni/Physics/Lecture 7 notes.md")

        let renamed = try await catalog.renameSpace(uni.id, to: "University")
        #expect(renamed.id == uni.id)
        #expect(renamed.name == "University")
        #expect(!TestFiles.exists(fixture.space("Uni")))
        #expect(TestFiles.exists(fixture.space("University").appending(path: "Physics/Lecture 7 notes.md")))
        await #expect(throws: LibraryCatalogError.nameTaken("ideas")) {
            try await catalog.renameSpace(uni.id, to: "ideas")
        }
        await #expect(throws: LibraryCatalogError.reservedName("Inbox")) {
            try await catalog.renameSpace(uni.id, to: "Inbox")
        }
        await #expect(throws: LibraryCatalogError.reservedName("calendar")) {
            try await catalog.renameSpace(uni.id, to: "calendar")
        }
        // Only the letter case changes: the same folder, not a clash.
        #expect(try await catalog.renameSpace(uni.id, to: "UNIVERSITY").name == "UNIVERSITY")

        let opened = try await fixture.catalog().open()
        #expect(opened.spaces.map(\.name) == ["UNIVERSITY", "Ideas"])
        #expect(opened.spaces[0].id == uni.id)
        #expect(opened.spaces[0].isSealed)
    }

    @Test func reorderingIsRemembered() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let first = try await catalog.createSpace(named: "First")
        let second = try await catalog.createSpace(named: "Second")
        let third = try await catalog.createSpace(named: "Third")
        try await catalog.reorderSpaces([third.id, first.id])
        #expect(await catalog.spaces().map(\.id) == [third.id, first.id, second.id])
        #expect(try await fixture.catalog().open().spaces.map(\.name) == ["Third", "First", "Second"])
    }

    @Test func trashingASpaceMovesItsWholeFolderToTheTrash() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let space = try await catalog.createSpace(named: "Old")
        try fixture.write("keep me", to: "Old/note.md")
        let trashed = try #require(try await catalog.trashSpace(space.id))
        #expect(!TestFiles.exists(fixture.space("Old")))
        #expect(try Data(contentsOf: trashed.appending(component: "note.md")) == Data("keep me".utf8))
        #expect(await catalog.spaces().isEmpty)
        #expect(try await fixture.catalog().open().spaces.isEmpty)
    }

    // MARK: - Folders

    @Test func aListingShowsFoldersNotesAndFilesButNotElenathsOwn() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let uni = try await catalog.createSpace(named: "Uni")
        try fixture.write("a", to: "Uni/Reading list.md")
        try fixture.write("b", to: "Uni/notes 10.markdown")
        try fixture.write("c", to: "Uni/notes 9.md")
        try fixture.write("pdf", to: "Uni/Syllabus.pdf")
        try fixture.write("x", to: "Uni/.DS_Store")
        try fixture.write("x", to: "Uni/Physics/Lecture 7 notes.md")
        try fixture.write("x", to: "Uni/Attachments/photo.png")
        try fixture.write("{}", to: "Uni/Diagrams.board/board.json")

        let listing = try await catalog.listing(of: .root, in: .space(uni.id))
        #expect(listing.folders.map(\.description) == ["Physics"])
        #expect(listing.notes.map(\.title) == ["notes 9", "notes 10", "Reading list"])
        #expect(listing.notes.first?.byteCount == 1)
        #expect(listing.files.map(\.name) == ["Syllabus.pdf"])

        let physics = try #require(ItemPath("Physics"))
        #expect(
            try await catalog.listing(of: physics, in: .space(uni.id)).notes.map(\.path.description)
                == ["Physics/Lecture 7 notes.md"])
        let nowhere = try #require(ItemPath("Nowhere"))
        #expect(try await catalog.listing(of: nowhere, in: .space(uni.id)).notes.isEmpty)
        #expect(try await catalog.listing(of: .root, in: .inbox).notes.isEmpty)
    }

    @Test func nothingIsReachedThroughALinkThatLeavesTheLibrary() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let uni = try await catalog.createSpace(named: "Uni")
        let outside = try fixture.folder.makeDirectory("Outside")
        try Data("private".utf8).write(to: outside.appending(component: "secret.md"))
        try FileManager.default.createSymbolicLink(
            at: fixture.space("Uni").appending(component: "Way out"), withDestinationURL: outside)

        // The link isn't listed as a folder, and a path through it is refused.
        #expect(try await catalog.listing(of: .root, in: .space(uni.id)).folders.isEmpty)
        let through = try #require(ItemPath("Way out/secret.md"))
        let wayOut = try #require(ItemPath("Way out"))
        await #expect(throws: LibraryCatalogError.outsideLibrary) {
            try await catalog.url(for: through, in: .space(uni.id), isDirectory: false)
        }
        await #expect(throws: LibraryCatalogError.outsideLibrary) {
            try await catalog.listing(of: wayOut, in: .space(uni.id))
        }
        #expect(catalog.contains(fixture.space("Uni")))
        #expect(!catalog.contains(outside))
    }

    // MARK: - Newer versions

    @Test func aLibraryFromANewerElenathOpensReadOnly() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        _ = try await catalog.createSpace(named: "Uni")
        let file = fixture.root.appending(components: ".elenath", "library.json", directoryHint: .notDirectory)
        let text = try String(contentsOf: file, encoding: .utf8)
            .replacingOccurrences(of: "\"schemaVersion\" : 1", with: "\"schemaVersion\" : 7")
            .replacingOccurrences(of: "\"schemaVersion\": 1", with: "\"schemaVersion\": 7")
        try Data(text.utf8).write(to: file)
        try fixture.write("x", to: "New folder/a.md")

        let reopened = fixture.catalog()
        let opened = try await reopened.open()
        #expect(opened.isReadOnly)
        #expect(opened.spaces.map(\.name) == ["Uni", "New folder"])
        #expect(opened.spaces.filter { !$0.isReadOnly }.isEmpty)
        // Nothing is written: not library.json, not a space.json for the new folder.
        #expect(try String(contentsOf: file, encoding: .utf8) == text)
        #expect(!TestFiles.exists(fixture.spaceFile("New folder")))
        await #expect(throws: LibraryCatalogError.readOnly) {
            try await reopened.createSpace(named: "More")
        }
    }

    // MARK: - From the review

    @Test func aCopiedSpaceFolderBecomesASpaceOfItsOwn() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let uni = try await fixture.space("Uni", sealed: true)
        try fixture.write("x\n", to: "Uni/Lecture.md")
        try FileManager.default.copyItem(at: fixture.url("Uni"), to: fixture.url("Uni copy"))
        let catalog = LibraryCatalog(
            root: fixture.root, safetyDirectory: fixture.safety, fileSystem: fixture.fileSystem,
            timeSource: fixture.clock)
        let snapshot = try await catalog.open()
        #expect(snapshot.spaces.map(\.name).sorted() == ["Uni", "Uni copy"])
        #expect(snapshot.spaces.first { $0.name == "Uni" }?.id == uni.id)
        let copy = try #require(snapshot.spaces.first { $0.name == "Uni copy" })
        #expect(copy.id != uni.id)
        #expect(copy.isSealed)
        // The copy keeps its new identity the next time.
        let again = LibraryCatalog(
            root: fixture.root, safetyDirectory: fixture.safety, fileSystem: fixture.fileSystem,
            timeSource: fixture.clock)
        #expect(try await again.open().spaces.first { $0.name == "Uni copy" }?.id == copy.id)
    }

    @Test func aSpaceRestoredFromAnOldBackupStaysSealed() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        var redCross = try await fixture.space("Red Cross")
        fixture.clock.advance(by: 3600)
        redCross.isSealed = true
        try await fixture.catalog.update(redCross)
        // The library is copied to another Mac, where there are no safety copies, and space.json is damaged.
        try Data("{ damaged".utf8).write(to: fixture.url("Red Cross/.space/space.json"))
        let otherMac = fixture.folder.child("OtherMacSafety")
        let catalog = LibraryCatalog(
            root: fixture.root, safetyDirectory: otherMac, fileSystem: fixture.fileSystem, timeSource: fixture.clock)
        let snapshot = try await catalog.open()
        #expect(snapshot.spaces.first?.isSealed == true)
    }

    @Test func aSpaceRestoredFromAnOldUnsealedBackupIsSealedUntilDecided() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let ideas = try await fixture.space("Ideas")
        fixture.clock.advance(by: 3600)
        var changed = ideas
        changed.description = "Changed later"
        try await fixture.catalog.update(changed)
        try Data("{ damaged".utf8).write(to: fixture.url("Ideas/.space/space.json"))
        let catalog = LibraryCatalog(
            root: fixture.root, safetyDirectory: fixture.folder.child("Elsewhere"), fileSystem: fixture.fileSystem,
            timeSource: fixture.clock)
        let snapshot = try await catalog.open()
        #expect(snapshot.spaces.first?.isSealed == true)
        #expect(snapshot.sealedByDefault == [ideas.id])
        #expect(snapshot.recoveries.count == 1)
    }

    /// "Uni" as an old backup has it, open. Its settings are damaged since, and another Mac has no safety copy of them.
    private static func makeDamagedUni(in fixture: Fixture) async throws -> Space {
        let uni = try await makeUni(in: fixture)
        fixture.clock.advance(by: 3600)
        let catalog = fixture.catalog()
        _ = try await catalog.open()
        var changed = uni
        changed.description = "Changed later."
        try await catalog.update(changed)
        try fixture.write("{ damaged", to: uniSettings)
        return uni
    }

    /// The write that restores the settings is the only one that is sure to happen, so it has to seal the space.
    @Test func aRestoredSpaceStaysSealedWhenNothingMoreCanBeWritten() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeDamagedUni(in: fixture)
        uni.isSealed = true
        let otherMac = fixture.folder.child("OtherMac")
        let files = FaultyFileSystem(failingWritesUnder: fixture.root)
        files.allowWrites(1)

        let opened = try await fixture.catalog(fileSystem: files, safety: otherMac).open()
        #expect(opened.spaces == [uni])
        #expect(opened.sealedByDefault == [uni.id])
        #expect(opened.recoveries.count == 1)
        #expect(try await fixture.catalog(safety: otherMac).open().spaces == [uni])
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
    }

    /// On a Mac whose own safety copy is as old as the backup, and as open. When the folder is on record there, the
    /// library takes no writes as the space is restored, so only the safety copy can keep the seal.
    @Test(arguments: [false, true])
    func aRestoredSpaceStaysSealedWhenItsSettingsAreLostLater(isOnRecord: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeDamagedUni(in: fixture)
        uni.isSealed = true
        let otherMac = fixture.folder.child("OtherMac")
        let library = try #require(TestFiles.names(in: fixture.safety).first { !$0.hasSuffix(".json") })
        let safetyCopies = otherMac.appending(component: library, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: safetyCopies, withIntermediateDirectories: true)
        let backups = fixture.space("Uni").appending(path: ".space/backups")
        try FileManager.default.copyItem(
            at: backups.appending(component: try #require(TestFiles.names(in: backups).first)),
            to: safetyCopies.appending(component: "\(uni.id.rawValue.uuidString).json"))
        let files = FaultyFileSystem(failingWritesUnder: fixture.root)
        if isOnRecord {
            try FileManager.default.copyItem(
                at: fixture.safety.appending(components: library, "folders.json"),
                to: safetyCopies.appending(component: "folders.json"))
        } else {
            files.allowWrites(.max)
        }

        #expect(try await fixture.catalog(fileSystem: files, safety: otherMac).open().spaces == [uni])
        try FileManager.default.removeItem(at: fixture.space("Uni").appending(path: ".space"))
        #expect(try await fixture.catalog(safety: otherMac).open().spaces == [uni])
    }

    @Test func aSpaceRestoredInAReadOnlyLibraryStaysSealed() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeDamagedUni(in: fixture)
        uni.isSealed = true
        uni.isReadOnly = true
        let library = fixture.root.appending(path: ".elenath/library.json", directoryHint: .notDirectory)
        var object = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: library)) as? [String: Any])
        object["schemaVersion"] = 7
        try JSONSerialization.data(withJSONObject: object).write(to: library)
        let backups = fixture.space("Uni").appending(path: ".space/backups")
        let backupNames = TestFiles.names(in: backups)

        let otherMac = fixture.folder.child("OtherMac")
        let opened = try await fixture.catalog(safety: otherMac).open()
        #expect(opened.isReadOnly)
        #expect(opened.spaces == [uni])
        #expect(opened.sealedByDefault == [uni.id])
        #expect(try await fixture.catalog(safety: otherMac).open().spaces == [uni])
        // A newer Elenath decides about its backups.
        #expect(TestFiles.names(in: backups) == backupNames)
    }

    @Test func settingsRestoredLateStaySealedWhenTheChangeCannotBeWritten() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeDamagedUni(in: fixture)
        uni.isSealed = true
        let otherMac = fixture.folder.child("OtherMac")
        let disk = FaultyFileSystem(failingWritesUnder: fixture.root)
        let files = UnreadableFileSystem(base: disk)
        files.forbid(Self.uniSettings)
        let catalog = fixture.catalog(fileSystem: files, safety: otherMac)
        var shown = try #require(try await catalog.open().spaces.first)
        files.allow(Self.uniSettings)
        disk.allowWrites(1)

        shown.color = .palette(.iris)
        await #expect(throws: CocoaError.self) { try await catalog.update(shown) }
        #expect(try await fixture.catalog(safety: otherMac).open().spaces == [uni])
    }

    // MARK: - Keys Elenath doesn't know

    @Test func everyChangeKeepsTheKeysElenathDoesNotKnow() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture)
        try FileManager.default.copyItem(at: fixture.space("Uni"), to: fixture.space("Uni copy"))
        let catalog = fixture.catalog()
        // The copy made in Finder has a new id written into its settings.
        let copy = try #require(try await catalog.open().spaces.first { $0.name == "Uni copy" })
        #expect(copy.id != uni.id)
        try Self.expectSettings(of: copy, at: fixture.spaceFile("Uni copy"))

        uni.color = .palette(.iris)
        #expect(try await catalog.update(uni) == uni)
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
        // Settings that came back from a backup seal the space, and still have them.
        try Data("{".utf8).write(to: fixture.spaceFile("Uni"))
        uni = try #require(try await catalog.open().spaces.first { $0.id == uni.id })
        #expect(uni.isSealed)
        uni.isSealed = false
        #expect(try await catalog.update(uni) == uni)
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
        uni.name = "University"
        #expect(try await catalog.renameSpace(uni.id, to: uni.name) == uni)
        uni.isSealed = true
        #expect(try await catalog.update(uni) == uni)
        try Self.expectSettings(of: uni, at: fixture.spaceFile("University"))
        #expect(await catalog.spaces().first == uni)
    }

    /// The app renames the folder first and then saves the settings, with the name as it was typed.
    @Test func savingSettingsAfterARenameKeepsTheFoldersName() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let uni = try await catalog.createSpace(named: "Uni")
        var edited = uni
        edited.name = " Uni/2026 "
        edited.color = .palette(.iris)
        let folderName = try await catalog.renameSpace(uni.id, to: edited.name).name
        #expect(folderName != edited.name)
        #expect(LocalFileSystem().isDirectory(at: fixture.space(folderName)))
        let saved = try await catalog.update(edited, changedFrom: uni)
        #expect(saved.name == folderName)
        #expect(saved.color == edited.color)
        #expect(await catalog.spaces() == [saved])
    }

    // MARK: - Settings that can't be read just now

    private static let uniSettings = "Uni/.space/space.json"

    /// A library with "Uni", which has a value for every setting and a key this version of Elenath doesn't know.
    private static func makeUni(
        in fixture: Fixture, sealed: Bool = false, isPlain: Bool = false
    ) async throws -> Space {
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let uni =
            isPlain
            ? try await catalog.createSpace(named: "Uni", sealed: sealed)
            : try await catalog.createSpace(
                named: "Uni", color: .palette(.clay), symbol: "graduationcap", sealed: sealed, description: "Courses.",
                keywords: ["uni", "exam"])
        var object = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: fixture.spaceFile("Uni"))) as? [String: Any])
        object["mascot"] = ["name": "owl", "eggs": 3]
        try JSONSerialization.data(withJSONObject: object).write(to: fixture.spaceFile("Uni"))
        return uni
    }

    /// Checks that a space.json holds exactly `space`'s settings and the unknown key `makeUni` wrote.
    private static func expectSettings(
        of space: Space, at file: URL, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let data = try Data(contentsOf: file)
        let written = try DocumentCodec.decode(SpaceDocument.self, from: data).document
        #expect(written.id == space.id, sourceLocation: sourceLocation)
        #expect(written.color == space.color, sourceLocation: sourceLocation)
        #expect(written.symbol == space.symbol, sourceLocation: sourceLocation)
        #expect(written.sealed == space.isSealed, sourceLocation: sourceLocation)
        #expect(written.description == space.description, sourceLocation: sourceLocation)
        #expect(written.keywords == space.keywords, sourceLocation: sourceLocation)
        let object = try JSONDecoder().decode([String: JSONValue].self, from: data)
        let mascot: JSONValue = .object(["name": .string("owl"), "eggs": .number(3)])
        #expect(object["mascot"] == mascot, sourceLocation: sourceLocation)
    }

    @Test func aSpaceWhoseSettingsCannotBeReadIsSealedAndKeepsThemWhenDecided() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let before = TestFiles.snapshot(of: fixture.folder.url)

        let catalog = fixture.catalog(fileSystem: files)
        let opened = try await catalog.open()
        #expect(opened.spaces.map(\.id) == [uni.id])
        #expect(opened.spaces.first?.isSealed == true)
        #expect(opened.sealedByDefault == [uni.id])
        #expect(opened.recoveries.isEmpty)
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        // The user decides that it mixes. That can't be written down while the settings can't be read.
        var decided = try #require(opened.spaces.first)
        decided.isSealed = false
        let caught = await #expect(throws: DocumentStoreError.self) { try await catalog.update(decided) }
        #expect(storeErrorIsUnavailable(caught))
        #expect(await catalog.spaces() == opened.spaces)
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        files.allow(Self.uniSettings)
        try await catalog.update(decided)
        #expect(await catalog.spaces() == [uni])
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
        #expect(TestFiles.names(in: fixture.space("Uni").appending(path: ".space")) == ["space.json", "backups"])

        // From here on it is a space like any other.
        var changed = uni
        changed.description = ""
        changed.isSealed = true
        try await catalog.update(changed)
        let again = try await fixture.catalog().open()
        #expect(again.spaces == [changed])
        #expect(again.sealedByDefault.isEmpty)
        #expect(again.recoveries.isEmpty)
    }

    /// The stand-in for a space whose settings can't be read is sealed. That isn't the user's choice, so another
    /// change leaves the sealing as the file has it.
    @Test(arguments: [false, true])
    func aChangeToASpaceThatWasNotReadChangesNothingElse(sealed: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture, sealed: sealed)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let catalog = fixture.catalog(fileSystem: files)
        var shown = try #require(try await catalog.open().spaces.first)
        files.allow(Self.uniSettings)

        shown.color = .palette(.iris)
        shown.keywords = ["Lecture", "lecture "]
        try await catalog.update(shown)
        uni.color = .palette(.iris)
        uni.keywords = ["lecture"]
        #expect(await catalog.spaces() == [uni])
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
    }

    @Test func renamingASpaceThatWasNotReadKeepsItsSettings() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture)
        let bytes = try Data(contentsOf: fixture.spaceFile("Uni"))
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()

        var renamed = try await catalog.renameSpace(uni.id, to: "University")
        // The app saves the settings after every rename. None changed, so that needs no file and writes none.
        files.forbid("University/.space/space.json")
        try await catalog.update(renamed)
        #expect(await catalog.spaces() == [renamed])
        #expect(try Data(contentsOf: fixture.spaceFile("University")) == bytes)

        files.allow("University/.space/space.json")
        renamed.isSealed = false
        try await catalog.update(renamed)
        uni.name = "University"
        #expect(await catalog.spaces() == [uni])
        try Self.expectSettings(of: uni, at: fixture.spaceFile("University"))
    }

    /// On a Mac that has never opened the library, the stand-in can't know the space's id.
    @Test func aSpaceThatWasNotReadTakesTheIDInItsFile() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        _ = try await fixture.catalog().open()
        try fixture.write("x", to: "Ideas/a.md")
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let otherMac = fixture.folder.child("OtherMac")
        let catalog = fixture.catalog(fileSystem: files, safety: otherMac)
        var shown = try #require(try await catalog.open().spaces.first { $0.name == "Uni" })
        #expect(shown.isSealed)
        files.allow(Self.uniSettings)

        shown.isSealed = false
        try await catalog.update(shown)
        // In its place in the sidebar again, once.
        let spaces = await catalog.spaces()
        #expect(spaces.map(\.name) == ["Uni", "Ideas"])
        #expect(spaces.first == uni)
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
        // The id is remembered for the folder, so the space is recognized without its settings.
        files.forbid(Self.uniSettings)
        let again = try await fixture.catalog(fileSystem: files, safety: otherMac).open()
        #expect(again.spaces.first?.id == uni.id)
    }

    @Test func aCopyThatWasNotReadGetsAnIDOfItsOwn() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture, sealed: true)
        try FileManager.default.copyItem(at: fixture.space("Uni"), to: fixture.space("Uni copy"))
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid("Uni copy/.space/space.json")
        let catalog = fixture.catalog(fileSystem: files)
        var copy = try #require(try await catalog.open().spaces.first { $0.name == "Uni copy" })
        #expect(copy.id != uni.id)
        files.allow("Uni copy/.space/space.json")

        copy.description = "Last year's."
        try await catalog.update(copy)
        var expected = uni
        expected.id = copy.id
        expected.name = "Uni copy"
        expected.description = "Last year's."
        #expect(await catalog.spaces() == [uni, expected])
        try Self.expectSettings(of: expected, at: fixture.spaceFile("Uni copy"))
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
        #expect(try await fixture.catalog().open().spaces == [uni, expected])
    }

    /// Two folders known as one space, as after a change to Elenath's record of them: the one that can't be read
    /// gets a new id, in memory only, even when its file can be read again a moment later.
    @Test(arguments: [false, true])
    func aNewIDIsNeverWrittenOverSettingsThatWereNotRead(readableAMomentLater: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture)
        let library = try #require(TestFiles.names(in: fixture.safety).first { !$0.hasSuffix(".json") })
        try FileManager.default.copyItem(at: fixture.space("Uni"), to: fixture.space("Archive"))
        try JSONEncoder().encode(["archive": uni.id, "uni": uni.id])
            .write(to: fixture.safety.appending(components: library, "folders.json"))
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        if readableAMomentLater {
            files.forbidOnce(Self.uniSettings)
        } else {
            files.forbid(Self.uniSettings)
        }
        let before = TestFiles.snapshot(of: fixture.root)

        let catalog = fixture.catalog(fileSystem: files)
        let opened = try await catalog.open()
        #expect(TestFiles.snapshot(of: fixture.root) == before)
        var shown = try #require(opened.spaces.first { $0.name == "Uni" })
        #expect(shown.isSealed && shown.id != uni.id)
        #expect(opened.sealedByDefault == [shown.id])

        files.allow(Self.uniSettings)
        shown.isSealed = false
        try await catalog.update(shown)
        uni.id = shown.id
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
    }

    /// Two spaces that swapped names in Finder while Elenath was closed, so its record of them is the wrong way round.
    /// The sealed one, now in "Physics", comes first.
    private static func makeSwappedSpaces(in fixture: Fixture) async throws -> [Space] {
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        var sealed = try await catalog.createSpace(named: "Chem", color: .palette(.fern), sealed: true)
        var open = try await catalog.createSpace(named: "Physics", color: .palette(.iris))
        try fixture.swapFolders("Chem", "Physics")
        sealed.name = "Physics"
        open.name = "Chem"
        return [sealed, open]
    }

    /// The other one's id is all that Elenath knows about the name of the folder it can't read.
    @Test(arguments: ["Chem", "Physics"])
    func aSpaceThatWasNotReadTakesNoIDFromOneThatWas(unread: String) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let spaces = try await Self.makeSwappedSpaces(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid("\(unread)/.space/space.json")
        let before = TestFiles.snapshot(of: fixture.root)

        let opened = try await fixture.catalog(fileSystem: files).open()
        #expect(TestFiles.snapshot(of: fixture.root) == before)
        #expect(opened.spaces.filter { $0.name != unread } == spaces.filter { $0.name != unread })
        let standIn = try #require(opened.spaces.first { $0.name == unread })
        #expect(standIn.isSealed)
        #expect(opened.sealedByDefault == [standIn.id])
        // The folder is known by the new id, and not taken for a new one, which would be open.
        #expect(try await fixture.catalog(fileSystem: files).open().spaces == opened.spaces)

        files.allow("\(unread)/.space/space.json")
        let read = try await fixture.catalog(fileSystem: files).open()
        #expect(read.spaces == spaces)
        #expect(read.sealedByDefault.isEmpty)
        #expect(TestFiles.snapshot(of: fixture.root) == before)
    }

    /// The same when there is nothing left to read: no settings in the folder, and no copy of them on this Mac.
    @Test(arguments: ["Chem", "Physics"])
    func aSpaceThatLostItsSettingsTakesNoIDFromOneThatWasRead(lost: String) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let spaces = try await Self.makeSwappedSpaces(in: fixture)
        try FileManager.default.removeItem(at: fixture.space(lost).appending(path: ".space"))
        let library = try #require(TestFiles.names(in: fixture.safety).first { !$0.hasSuffix(".json") })
        for space in spaces {
            try FileManager.default.removeItem(
                at: fixture.safety.appending(components: library, "\(space.id.rawValue.uuidString).json"))
        }
        let before = TestFiles.snapshot(of: fixture.root)

        let opened = try await fixture.catalog().open()
        #expect(TestFiles.snapshot(of: fixture.root) == before)
        #expect(opened.spaces.filter { $0.name != lost } == spaces.filter { $0.name != lost })
        #expect(opened.spaces.first { $0.name == lost }?.isSealed == true)
        #expect(try await fixture.catalog().open().spaces == opened.spaces)
    }

    /// The one that can't be read had the id of the other, which mixes, by its folder's name. The other's safety copy
    /// isn't its own.
    @Test func aStandInThatGaveWayIsNotRestoredFromTheOthersSafetyCopy() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let spaces = try await Self.makeSwappedSpaces(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbidOnce("Physics/.space/space.json")
        let catalog = fixture.catalog(fileSystem: files)
        let standIn = try #require(try await catalog.open().spaces.first { $0.name == "Physics" })
        try Data("{".utf8).write(to: fixture.spaceFile("Physics"))

        var edited = standIn
        edited.color = .palette(.rose)
        #expect(try await catalog.update(edited, changedFrom: standIn) == edited)
        #expect(edited.isSealed)
        #expect(try await fixture.catalog().open().spaces == [spaces[1], edited])
    }

    /// Neither could be read, so each stands in under the other's id. The settings read for a change are found to have
    /// the id the other stands in under.
    @Test func aChangeGivesNoSpaceAnotherIDBecauseOfAStandIn() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var spaces = try await Self.makeSwappedSpaces(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid("Chem/.space/space.json")
        files.forbid("Physics/.space/space.json")
        let before = TestFiles.snapshot(of: fixture.root)
        let catalog = fixture.catalog(fileSystem: files)
        var shown = try #require(try await catalog.open().spaces.first { $0.name == "Chem" })
        #expect(shown.id == spaces[0].id)
        files.allow("Chem/.space/space.json")

        shown.description = "Motion."
        var caught: (any Error)?
        do { try await catalog.update(shown) } catch { caught = error }
        #expect(storeErrorIsUnavailable(caught))
        #expect(TestFiles.snapshot(of: fixture.root) == before)
        #expect(await catalog.spaces().allSatisfy(\.isSealed))

        // Opened again, the space that was read has its own id, and can be changed.
        var read = try #require(try await catalog.open().spaces.first { $0.name == "Chem" })
        #expect(read == spaces[1])
        read.description = "Motion."
        spaces[1].description = "Motion."
        #expect(try await catalog.update(read) == spaces[1])
        files.allow("Physics/.space/space.json")
        #expect(try await catalog.open().spaces == spaces)
    }

    /// The file turns out to be damaged, and only an old backup is left. It may be older than the last sealing,
    /// so the space mixes only if the user has just said so.
    @Test(arguments: [false, true])
    func settingsRestoredByAChangeStaySealedUnlessDecided(decides: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture)
        fixture.clock.advance(by: 3600)
        let first = fixture.catalog()
        _ = try await first.open()
        uni.isSealed = true
        // Sealing backs up the settings of before and of after; the one of after is lost.
        try await first.update(uni)
        let backups = fixture.space("Uni").appending(path: ".space/backups")
        #expect(TestFiles.names(in: backups) == ["space-20261110-153000.json", "space-20261110-153000-2.json"])
        try FileManager.default.removeItem(at: backups.appending(component: "space-20261110-153000-2.json"))

        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let catalog = fixture.catalog(fileSystem: files, safety: fixture.folder.child("OtherMac"))
        var shown = try #require(try await catalog.open().spaces.first)
        files.allow(Self.uniSettings)
        try fixture.write("{ damaged", to: Self.uniSettings)

        shown.description = "Restored."
        if decides { shown.isSealed = false }
        try await catalog.update(shown)
        uni.description = "Restored."
        uni.isSealed = !decides
        #expect(await catalog.spaces() == [uni])
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
        // The user hears of it: the app opens the library again after every change to a space.
        let opened = try await catalog.open()
        #expect(opened.recoveries.count == 1)
        #expect(opened.recoveries.first?.damagedFileMovedTo != nil)
        #expect(try await catalog.open().recoveries.isEmpty)
    }

    /// Gone for good while it couldn't be read: the user's choice is written, as for any space without settings.
    @Test func decidingOnSettingsThatAreLostWritesThem() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let catalog = fixture.catalog(fileSystem: files)
        var shown = try #require(try await catalog.open().spaces.first)
        try FileManager.default.removeItem(at: fixture.space("Uni").appending(path: ".space"))
        try FileManager.default.removeItem(at: fixture.safety)

        shown.isSealed = false
        shown.symbol = "books.vertical"
        try await catalog.update(shown)
        let opened = try await fixture.catalog().open()
        #expect(opened.spaces == [shown])
        #expect(opened.spaces.first?.id == uni.id)
    }

    /// Undo puts back what the user changed, the seal. What else the stand-in showed was never the space's.
    @Test(arguments: [false, true])
    func undoingADecisionSealsTheSpaceAgainAndKeepsItsSettings(onAnotherMac: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let catalog = fixture.catalog(
            fileSystem: files, safety: onAnotherMac ? fixture.folder.child("OtherMac") : nil)
        let shown = try #require(try await catalog.open().spaces.first)
        // Only the Mac that has opened the library before knows the space's id without its settings.
        #expect((shown.id == uni.id) == !onAnotherMac)
        files.allow(Self.uniSettings)

        var decided = shown
        decided.isSealed = false
        let saved = try await catalog.update(decided)
        #expect(saved == uni)
        let undone = saved.applying(changesFrom: decided, to: shown)
        uni.isSealed = true
        #expect(try await catalog.update(undone) == uni)
        #expect(await catalog.spaces() == [uni])
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
    }

    /// A rename needs no settings, so they can still be unread after it, and read by the time it is undone.
    @Test func undoingARenameKeepsTheSettingsReadSince() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        // Whatever the space is called.
        let settings = ".space/space.json"
        files.forbid(settings)
        let catalog = fixture.catalog(fileSystem: files)
        let shown = try #require(try await catalog.open().spaces.first)

        var edited = shown
        edited.name = "University"
        #expect(try await catalog.renameSpace(shown.id, to: "University") == edited)
        let saved = try await catalog.update(edited, changedFrom: shown)
        #expect(saved == edited)
        #expect(try await catalog.open().spaces == [saved])
        // The app opens the library again after every change, and when something changes on disk.
        files.allow(settings)
        #expect(try await catalog.open().spaces.first?.color == uni.color)

        let undone = saved.applying(changesFrom: edited, to: shown)
        #expect(undone.name == "Uni")
        _ = try await catalog.renameSpace(undone.id, to: undone.name)
        #expect(try await catalog.update(undone, changedFrom: saved) == uni)
        #expect(await catalog.spaces() == [uni])
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
    }

    /// The library opens again by itself while the sheet is open that showed the stand-in. On a Mac that hasn't opened
    /// the library before, the stand-in had an id of its own.
    @Test(arguments: [false, true])
    func aChangeMadeToAStandInChangesNothingElseOnceTheSettingsAreRead(onAnotherMac: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let catalog = fixture.catalog(
            fileSystem: files, safety: onAnotherMac ? fixture.folder.child("OtherMac") : nil)
        var shown = try #require(try await catalog.open().spaces.first)
        #expect((shown.id == uni.id) == !onAnotherMac)
        files.allow(Self.uniSettings)
        let read = try await catalog.open().spaces
        #expect(read == [uni])

        // As the app does before it saves.
        shown.id = try #require(read.current(of: shown)).id
        var edited = shown
        edited.color = .palette(.iris)
        uni.color = .palette(.iris)
        #expect(try await catalog.update(edited, changedFrom: shown) == uni)
        #expect(await catalog.spaces() == [uni])
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
    }

    /// The stand-in is sealed already, and a plain space looks just like it. That must not hide that undoing an
    /// unsealing has to seal the space itself.
    @Test(arguments: [false, true])
    func undoingAnUnsealingSealsASpaceThatIsUnreadByThen(isPlain: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture, sealed: true, isPlain: isPlain)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        var unsealed = uni
        unsealed.isSealed = false
        let saved = try await catalog.update(unsealed, changedFrom: uni)
        #expect(saved == unsealed)
        files.forbid(Self.uniSettings)
        #expect(try await catalog.open().spaces.first?.isSealed == true)

        let undone = saved.applying(changesFrom: unsealed, to: uni)
        #expect(undone == uni)
        let before = TestFiles.snapshot(of: fixture.folder.url)
        let caught = await #expect(throws: DocumentStoreError.self) {
            try await catalog.update(undone, changedFrom: saved)
        }
        #expect(storeErrorIsUnavailable(caught))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        files.allow(Self.uniSettings)
        #expect(try await catalog.update(undone, changedFrom: saved) == uni)
        try Self.expectSettings(of: uni, at: fixture.spaceFile("Uni"))
        // Backed up at once, so that the newest backup isn't an open one.
        let folder = fixture.space("Uni").appending(path: ".space/backups")
        let backups = try TestFiles.names(in: folder).map { try Data(contentsOf: folder.appending(component: $0)) }
        #expect(backups.contains(try Data(contentsOf: fixture.spaceFile("Uni"))))
    }

    @Test func settingsFromANewerElenathAreNotChangedOnceTheyCanBeRead() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        _ = try await Self.makeUni(in: fixture)
        var object = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: fixture.spaceFile("Uni"))) as? [String: Any])
        object["schemaVersion"] = 9
        try JSONSerialization.data(withJSONObject: object).write(to: fixture.spaceFile("Uni"))
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.uniSettings)
        let catalog = fixture.catalog(fileSystem: files)
        var shown = try #require(try await catalog.open().spaces.first)
        files.allow(Self.uniSettings)
        let before = TestFiles.snapshot(of: fixture.folder.url)

        shown.isSealed = false
        await #expect(throws: LibraryCatalogError.readOnly) { try await catalog.update(shown) }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        #expect(await catalog.spaces().first?.isSealed == true)
    }

    /// A folder from another Mac: that its settings can't be seen doesn't make it a new folder, which would mix.
    @Test func aFolderWhoseSettingsCannotBeSeenIsSealedAndNotTakenForANewOne() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture, sealed: true)
        let folders = UnlistableFileSystem(base: fixture.fileSystem)
        folders.forbid(".space")
        let files = UnreadableFileSystem(base: folders)
        files.hide(Self.uniSettings)
        let before = TestFiles.snapshot(of: fixture.root)

        let catalog = fixture.catalog(fileSystem: files, safety: fixture.folder.child("OtherMac"))
        let opened = try await catalog.open()
        #expect(opened.spaces.first?.isSealed == true)
        #expect(opened.sealedByDefault == opened.spaces.map(\.id))
        #expect(TestFiles.snapshot(of: fixture.root) == before)

        files.allow(Self.uniSettings)
        folders.allow(".space")
        #expect(try await catalog.open().spaces == [uni])
    }

    @Test func aLibraryFileThatCannotBeReadIsLeftAlone() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        files.forbid(".elenath/library.json")
        let before = TestFiles.snapshot(of: fixture.folder.url)

        // The library as it was stays open, and nothing is saved over the file.
        for attempt in [catalog, fixture.catalog(fileSystem: files)] {
            let caught = await #expect(throws: DocumentStoreError.self) { try await attempt.open() }
            #expect(storeErrorIsUnavailable(caught))
        }
        #expect(await catalog.spaces() == [uni])
        await #expect(throws: DocumentStoreError.self) { try await catalog.reorderSpaces([uni.id]) }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        files.allow(".elenath/library.json")
        try await catalog.reorderSpaces([uni.id])
        let opened = try await catalog.open()
        #expect(opened.spaces == [uni])
        #expect(opened.recoveries.isEmpty)
    }

    // MARK: - After library.json couldn't be read

    /// The seal goes into the space's own file, so it is saved all the same. The app shows what the catalog holds then.
    @Test func everySavedChangeIsHeldWhileTheLibraryFileCannotBeRead() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        let ideas = try await catalog.createSpace(named: "Ideas")
        try await catalog.reorderSpaces([ideas.id, uni.id])
        var settings = CalendarSettings()
        settings.setHome(SubjectHome(space: uni.id), forSubject: UUID())
        try await catalog.saveCalendarSettings(settings, changedFrom: CalendarSettings())

        files.forbid(".elenath/library.json")
        var sealed = uni
        sealed.isSealed = true
        try await catalog.update(sealed, changedFrom: uni)
        await #expect(throws: DocumentStoreError.self) { try await catalog.open() }
        let held = await catalog.heldSnapshot()
        #expect(held.spaces == [ideas, sealed])
        #expect(held.calendarSettings == settings)
        #expect(!held.isReadOnly)

        // It is what is in the files.
        files.allow(".elenath/library.json")
        let read = try await catalog.open()
        #expect(read.spaces == held.spaces)
        #expect(read.calendarSettings == held.calendarSettings)
        #expect(read.id == held.id)
    }

    /// The user hears of a space that is sealed by default when the library opens, and not again for what is held.
    @Test func whatIsHeldTellsOfNothingThatWasRestored() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let damaged = try await Self.makeDamagedUni(in: fixture)
        let catalog = fixture.catalog(safety: fixture.folder.child("OtherMac"))
        let opened = try await catalog.open()
        #expect(opened.recoveries.count == 1)
        #expect(opened.sealedByDefault == [damaged.id])
        let held = await catalog.heldSnapshot()
        #expect(held.recoveries.isEmpty)
        #expect(held.sealedByDefault.isEmpty)
        #expect(held.spaces == opened.spaces)
    }

    /// `open()` fails on library.json, before it gets to the spaces.
    private static func failToOpen(
        _ catalog: LibraryCatalog, _ files: UnreadableFileSystem, sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        files.forbidOnce(".elenath/library.json")
        await #expect(throws: DocumentStoreError.self, sourceLocation: sourceLocation) { try await catalog.open() }
    }

    /// What another Mac does, and nobody here has read yet. Returns the bytes of the space.json.
    private static func sealElsewhere(_ folderName: String, in fixture: Fixture) throws -> Data {
        let file = fixture.spaceFile(folderName)
        var document = try DocumentCodec.decode(SpaceDocument.self, from: Data(contentsOf: file)).document
        document.sealed = true
        let data = try DocumentCodec.encode(document, savedAt: fixture.clock.now)
        try data.write(to: file)
        return data
    }

    /// `open()` can fail on library.json before it gets to the spaces, whose settings can have changed just the same.
    @Test func aSpaceSealedElsewhereIsNotUnsealedAfterTheLibraryFileCouldNotBeRead() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        await Self.failToOpen(catalog, files)
        // The space's file is still the one the catalog knows.
        var edited = uni
        edited.symbol = "star"
        #expect(try await catalog.update(edited, changedFrom: uni) == edited)

        _ = try Self.sealElsewhere("Uni", in: fixture)
        await Self.failToOpen(catalog, files)
        let before = TestFiles.snapshot(of: fixture.folder.url)
        await #expect(throws: DocumentStoreError.changedOnDisk) {
            try await catalog.update(uni, changedFrom: edited)
        }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        #expect(try await catalog.open().spaces.first?.isSealed == true)
    }

    /// Nothing failed, and nobody has said that the file changed: the watcher tells a moment later than another Mac's
    /// change arrives, and the user can be quicker.
    @Test func aSpaceSealedElsewhereIsNotUnsealedBeforeAnybodySaysSo() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let catalog = fixture.catalog()
        _ = try await catalog.open()
        _ = try Self.sealElsewhere("Uni", in: fixture)
        let before = TestFiles.snapshot(of: fixture.folder.url)
        var edited = uni
        edited.symbol = "star"
        await #expect(throws: DocumentStoreError.changedOnDisk) {
            try await catalog.update(edited, changedFrom: uni)
        }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        // Once it was read, the same change goes on top of the seal.
        #expect(try await catalog.open().spaces.first?.isSealed == true)
        let saved = try await catalog.update(edited, changedFrom: uni)
        #expect(saved.isSealed && saved.symbol == edited.symbol)
        #expect(try await fixture.catalog().open().spaces == [saved])
    }

    /// The app saves the settings after every rename. Under its new name the file is still one that nobody has read.
    @Test(arguments: [false, true])
    func aSpaceSealedElsewhereIsNotUnsealedAfterItsRename(libraryFails: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        let sealed = try Self.sealElsewhere("Uni", in: fixture)
        if libraryFails {
            await Self.failToOpen(catalog, files)
        }

        var edited = uni
        edited.name = "University"
        edited.symbol = "star"
        #expect(try await catalog.renameSpace(uni.id, to: edited.name).name == edited.name)
        await #expect(throws: DocumentStoreError.changedOnDisk) {
            try await catalog.update(edited, changedFrom: uni)
        }
        #expect(try Data(contentsOf: fixture.spaceFile("University")) == sealed)
        uni.name = "University"
        uni.isSealed = true
        #expect(try await catalog.open().spaces == [uni])
    }

    /// With nothing but the name changed there is nothing to save, so nobody is told to make a change again.
    @Test func aRenameIsNotRefusedForSettingsThatNobodyHasRead() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var uni = try await Self.makeUni(in: fixture)
        let catalog = fixture.catalog()
        _ = try await catalog.open()
        let sealed = try Self.sealElsewhere("Uni", in: fixture)

        var edited = uni
        edited.name = "University"
        #expect(try await catalog.renameSpace(uni.id, to: edited.name) == edited)
        #expect(try await catalog.update(edited, changedFrom: uni) == edited)
        #expect(try Data(contentsOf: fixture.spaceFile("University")) == sealed)
        uni.name = "University"
        uni.isSealed = true
        #expect(try await catalog.open().spaces == [uni])
    }

    /// Two spaces swapped names in Finder, so the folder renamed here is the other one's.
    @Test(arguments: [false, true])
    func aRenamedSpaceIsNotSavedOverTheOneInItsFolder(libraryFails: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.create()
        var chem = try await catalog.createSpace(named: "Chem", color: .palette(.fern))
        var physics = try await catalog.createSpace(named: "Physics", color: .palette(.iris), sealed: true)
        try fixture.swapFolders("Chem", "Physics")
        if libraryFails {
            await Self.failToOpen(catalog, files)
        }

        var edited = chem
        edited.name = "Chemistry"
        edited.color = .palette(.rose)
        #expect(try await catalog.renameSpace(chem.id, to: edited.name).name == edited.name)
        let before = TestFiles.snapshot(of: fixture.folder.url)
        await #expect(throws: DocumentStoreError.changedOnDisk) {
            try await catalog.update(edited, changedFrom: chem)
        }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        chem.name = "Physics"
        physics.name = "Chemistry"
        #expect(try await catalog.open().spaces == [chem, physics])
    }

    /// Elenath wrote the adopted folder's settings itself, so it knows them.
    @Test func aFolderJustAdoptedCanBeChanged() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        _ = try await fixture.catalog().create()
        try fixture.write("# Hello", to: "Travel/Packing list.md")
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        var travel = try #require(try await catalog.open().spaces.first)
        await Self.failToOpen(catalog, files)

        travel.isSealed = true
        #expect(try await catalog.update(travel) == travel)
        #expect(try await fixture.catalog().open().spaces == [travel])
    }

    /// The folder got its new name and the disk was full for the settings: the next change saves them.
    @Test(arguments: [false, true])
    func settingsThatCouldNotBeSavedAfterARenameAreSavedLater(libraryFails: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let fullDisk = FaultyFileSystem(failingWritesUnder: fixture.space("University"))
        let files = UnreadableFileSystem(base: fullDisk)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        var edited = uni
        edited.name = "University"
        edited.color = .palette(.iris)
        #expect(try await catalog.renameSpace(uni.id, to: edited.name).name == edited.name)
        await #expect(throws: CocoaError.self) { try await catalog.update(edited, changedFrom: uni) }
        if libraryFails {
            await Self.failToOpen(catalog, files)
        }

        fullDisk.allowWrites(.max)
        #expect(try await catalog.update(edited, changedFrom: uni) == edited)
        try Self.expectSettings(of: edited, at: fixture.spaceFile("University"))
    }

    /// The disk was full for the id of its own that a folder copied in Finder gets: the next change writes it.
    @Test func anIDThatCouldNotBeWrittenIsWrittenLater() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        try FileManager.default.copyItem(at: fixture.space("Uni"), to: fixture.space("Uni copy"))
        let fullDisk = FaultyFileSystem(failingWritesUnder: fixture.space("Uni copy"))
        let files = UnreadableFileSystem(base: fullDisk)
        let catalog = fixture.catalog(fileSystem: files)
        var copy = try #require(try await catalog.open().spaces.first { $0.name == "Uni copy" })
        #expect(copy.id != uni.id)
        var unwritten = copy
        unwritten.id = uni.id
        try Self.expectSettings(of: unwritten, at: fixture.spaceFile("Uni copy"))
        await Self.failToOpen(catalog, files)

        fullDisk.allowWrites(.max)
        copy.color = .palette(.iris)
        #expect(try await catalog.update(copy) == copy)
        try Self.expectSettings(of: copy, at: fixture.spaceFile("Uni copy"))
        #expect(try await fixture.catalog().open().spaces == [uni, copy])
    }

    /// Another Mac changed library.json. The new space isn't half made, so it can be made once that was read.
    @Test(arguments: [false, true])
    func aSpaceThatIsRefusedLeavesNothingBehind(libraryFails: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        let otherMac = fixture.catalog(safety: fixture.folder.child("OtherMac"))
        _ = try await otherMac.open()
        let ideas = try await otherMac.createSpace(named: "Ideas")
        if libraryFails {
            await Self.failToOpen(catalog, files)
        }

        let before = TestFiles.snapshot(of: fixture.folder.url)
        await #expect(throws: DocumentStoreError.changedOnDisk) {
            try await catalog.createSpace(named: "Personal", sealed: true)
        }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        #expect(await catalog.spaces() == [uni])

        #expect(try await catalog.open().spaces == [uni, ideas])
        let personal = try await catalog.createSpace(named: "Personal", sealed: true)
        #expect(await catalog.spaces() == [uni, ideas, personal])
        #expect(try await fixture.catalog().open().spaces == [uni, ideas, personal])
    }

    /// The same when library.json can't be written: the space can be made again at once.
    @Test func aSpaceCanBeMadeOnceTheLibraryFileCanBeWritten() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        _ = try await fixture.catalog().create()
        let fullDisk = FaultyFileSystem(failingWritesUnder: fixture.space(".elenath"))
        let catalog = fixture.catalog(fileSystem: fullDisk)
        _ = try await catalog.open()
        await #expect(throws: CocoaError.self) { try await catalog.createSpace(named: "Uni") }
        #expect(TestFiles.names(in: fixture.root) == [".elenath", "Inbox"])
        #expect(await catalog.spaces().isEmpty)

        fullDisk.allowWrites(.max)
        let uni = try await catalog.createSpace(named: "Uni")
        #expect(await catalog.spaces() == [uni])
        #expect(try await fixture.catalog().open().spaces == [uni])
        let library = try Data(contentsOf: fixture.space(".elenath").appending(component: "library.json"))
        #expect(try DocumentCodec.decode(LibraryDocument.self, from: library).document.spaces == [uni.id])
    }

    /// The one that comes second waits its turn, and finds the name taken.
    @Test func twoSpacesMadeAtOnceDoNotGetTheSameFolder() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        _ = try await catalog.create()
        let refusals = await withTaskGroup(of: LibraryCatalogError?.self) { group in
            for _ in 0..<2 {
                group.addTask {
                    do {
                        _ = try await catalog.createSpace(named: "Uni")
                        return nil
                    } catch {
                        return error as? LibraryCatalogError
                    }
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
        #expect(refusals.compactMap { $0 } == [.nameTaken("Uni")])
        let spaces = await catalog.spaces()
        #expect(spaces.map(\.name) == ["Uni"])
        #expect(try await fixture.catalog().open().spaces == spaces)
    }

    // MARK: - A new space shows up only when it is complete

    /// A folder without its settings is taken for one made in Finder, which mixes. So none stands in the library when
    /// the settings can't be written or the folder can't be moved to its place, nor when Elenath is cut off right then
    /// and tidies nothing up.
    @Test(arguments: [HookedFileSystem.Change.write, .move], [false, true])
    func aSpaceThatCannotBeFinishedNeverShowsUp(failing: HookedFileSystem.Change, isCutOff: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = HookedFileSystem()
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        let before = TestFiles.snapshot(of: fixture.root)
        files.setHook { change, url in
            guard change == failing || (isCutOff && change == .removal) else { return }
            if url.lastPathComponent != "library.json" {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        let lost = SpaceID()
        await #expect(throws: CocoaError.self) {
            try await catalog.createSpace(named: "Personal", sealed: true, id: lost)
        }

        // Nothing is new but the order. What a crash leaves is out of sight.
        let unfinished = ".elenath/new-space-\(lost.rawValue.uuidString)"
        let after = TestFiles.snapshot(of: fixture.root).filter { !isCutOff || !$0.key.hasPrefix(unfinished) }
        #expect(after.filter { before[$0.key] != $0.value }.map(\.key) == [".elenath/library.json"])
        #expect(after.count == before.count)
        let library = try Data(contentsOf: fixture.space(".elenath").appending(component: "library.json"))
        #expect(try DocumentCodec.decode(LibraryDocument.self, from: library).document.spaces == [uni.id, lost])
        #expect(await catalog.spaces() == [uni])
        #expect(try await catalog.open().spaces == [uni])
        #expect(try await fixture.catalog().open().spaces == [uni])

        files.setHook(nil)
        let personal = try await catalog.createSpace(named: "Personal", sealed: true)
        #expect(personal.isSealed)
        #expect(await catalog.spaces() == [uni, personal])
        #expect(try await fixture.catalog().open().spaces == [uni, personal])
    }

    /// The user makes a folder in Finder while the new space gets its settings. It stays theirs.
    @Test func aNameTakenWhileASpaceIsMadeIsNotUsed() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeUni(in: fixture)
        let files = HookedFileSystem()
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.open()
        let travel = fixture.space("travel")
        files.setHook { _, url in
            if url.lastPathComponent == "space.json" {
                try FileManager.default.createDirectory(at: travel, withIntermediateDirectories: false, attributes: nil)
            }
        }
        await #expect(throws: LibraryCatalogError.nameTaken("Travel")) {
            try await catalog.createSpace(named: "Travel", sealed: true)
        }
        #expect(TestFiles.names(in: fixture.root) == [".elenath", "Inbox", "Uni", "travel"])
        #expect(TestFiles.names(in: travel).isEmpty)
        #expect(TestFiles.names(in: fixture.space(".elenath")) == ["backups", "library.json"])
        #expect(await catalog.spaces() == [uni])
    }

    /// The library is moved away in Finder at that moment. A folder with an `.elenath` is a library, so its old place
    /// must not get one again.
    @Test func noSpaceIsMadeWhereTheLibraryWas() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let files = HookedFileSystem()
        let catalog = fixture.catalog(fileSystem: files)
        let libraryID = try await catalog.create().id
        let root = fixture.root
        let newPlace = fixture.folder.child("Moved")
        files.setHook { _, url in
            // The safety copy is written right after library.json, before the space gets a folder.
            if url.lastPathComponent == "\(libraryID.rawValue.uuidString).json" {
                try FileManager.default.moveItem(at: root, to: newPlace)
            }
        }
        await #expect(throws: CocoaError.self) { try await catalog.createSpace(named: "Uni") }
        #expect(!TestFiles.exists(root))
        #expect(TestFiles.names(in: newPlace) == [".elenath", "Inbox"])
        #expect(await catalog.spaces().isEmpty)
    }

    /// The store that wrote the new space's settings knows the file at its place, so it can save there even after an
    /// `open()` that failed.
    @Test func aNewSpaceCanBeChangedAndRenamedRightAway() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let catalog = fixture.catalog(fileSystem: files)
        _ = try await catalog.create()
        var uni = try await catalog.createSpace(named: "Uni", sealed: true)
        await Self.failToOpen(catalog, files)
        uni.color = .palette(.iris)
        #expect(try await catalog.update(uni) == uni)
        uni = try await catalog.renameSpace(uni.id, to: "University")
        uni.symbol = "star"
        #expect(try await catalog.update(uni) == uni)
        #expect(TestFiles.names(in: fixture.root) == [".elenath", "Inbox", "University"])
        #expect(try await fixture.catalog().open().spaces == [uni])
    }

    // MARK: - Copies with the backups of their original

    private static let copySettings = "Uni copy/.space/space.json"

    /// "Uni", which was sealed for a while, and its copy, made in Finder during that while or after it. The copy took
    /// Uni's backups along, so once its space.json is lost, the only id to be found in it is Uni's.
    private static func makeCopiedUni(
        in fixture: Fixture, whileSealed: Bool, copyName: String = "Uni copy"
    ) async throws -> Space {
        var uni = try await makeUni(in: fixture)
        let catalog = fixture.catalog()
        _ = try await catalog.open()
        for isSealed in [true, false] {
            fixture.clock.advance(by: 3600)
            uni.isSealed = isSealed
            try await catalog.update(uni)
            if isSealed == whileSealed {
                try FileManager.default.copyItem(at: fixture.space("Uni"), to: fixture.space(copyName))
            }
        }
        return uni
    }

    /// The bytes of a space's safety copy.
    private static func safetyCopy(of space: Space, in fixture: Fixture) throws -> Data {
        let library = try #require(TestFiles.names(in: fixture.safety).first { !$0.hasSuffix(".json") })
        return try Data(
            contentsOf: fixture.safety.appending(components: library, "\(space.id.rawValue.uuidString).json"))
    }

    /// Uni as it is shown while its settings can't be read.
    private static func standIn(for uni: Space) -> Space {
        Space(id: uni.id, name: uni.name, isSealed: true)
    }

    /// Checks that the copy comes back sealed with an id of its own, also after it lost its settings once more, and
    /// that Uni keeps what it has, its safety copy byte for byte. With `isUniRead` false, Uni's settings can't be read at
    /// first, and then they can.
    private static func expectSealedCopy(
        _ copyName: String = "Uni copy", of uni: Space, in fixture: Fixture, isUniRead: Bool = true,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let before = try safetyCopy(of: uni, in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        if !isUniRead { files.forbid(uniSettings) }
        let shownUni = isUniRead ? uni : standIn(for: uni)
        let opened = try await fixture.catalog(fileSystem: files).open()
        var copy = uni
        copy.id = try #require(opened.spaces.last, sourceLocation: sourceLocation).id
        copy.name = copyName
        copy.isSealed = true
        #expect(copy.id != uni.id, sourceLocation: sourceLocation)
        #expect(opened.spaces == [shownUni, copy], sourceLocation: sourceLocation)
        #expect(
            Set(opened.sealedByDefault) == (isUniRead ? [copy.id] : [uni.id, copy.id]), sourceLocation: sourceLocation)
        #expect(try safetyCopy(of: uni, in: fixture) == before, sourceLocation: sourceLocation)
        #expect(
            try await fixture.catalog(fileSystem: files).open().spaces == [shownUni, copy],
            sourceLocation: sourceLocation)
        #expect(try await fixture.catalog().open().spaces == [uni, copy], sourceLocation: sourceLocation)
        try FileManager.default.removeItem(at: fixture.space(copyName).appending(path: ".space"))
        #expect(try await fixture.catalog().open().spaces == [uni, copy], sourceLocation: sourceLocation)
        #expect(try safetyCopy(of: uni, in: fixture) == before, sourceLocation: sourceLocation)
    }

    /// Its settings come from Uni's safety copy, which is open and newer than the copy's backups, or from a backup that
    /// is as new.
    @Test(arguments: [false, true], [false, true])
    func aCopyThatLostItsSettingsIsSealedAndUniKeepsItsSafetyCopy(whileSealed: Bool, isMissing: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeCopiedUni(in: fixture, whileSealed: whileSealed)
        if isMissing {
            try FileManager.default.removeItem(at: fixture.spaceFile("Uni copy"))
        } else {
            try fixture.write("{ damaged", to: Self.copySettings)
        }
        try await Self.expectSealedCopy(of: uni, in: fixture)
    }

    /// What keeps Elenath from seeing at once that the id is Uni's.
    enum Obstacle: CaseIterable {
        /// Uni's settings can't be read just now. Its folder is on record.
        case uniIsUnread
        /// No folder is on record.
        case nothingIsRecorded
    }

    /// The copy has Uni's id by a guess, so it gives way, whichever of the two comes first.
    @Test(arguments: Obstacle.allCases, ["Archive", "Uni copy"])
    func aCopyThatLostItsSettingsNeverTakesUnisPlace(obstacle: Obstacle, copyName: String) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeCopiedUni(in: fixture, whileSealed: true, copyName: copyName)
        try FileManager.default.removeItem(at: fixture.spaceFile(copyName))
        if obstacle == .nothingIsRecorded {
            let library = try #require(TestFiles.names(in: fixture.safety).first { !$0.hasSuffix(".json") })
            try FileManager.default.removeItem(at: fixture.safety.appending(components: library, "folders.json"))
        }
        try await Self.expectSealedCopy(copyName, of: uni, in: fixture, isUniRead: obstacle != .uniIsUnread)
    }

    /// Nobody else has the id, so the folder is the space itself, renamed in Finder, or all that is left of it. Uni's
    /// safety copy, which is open, isn't the copy's, also when that had an id of its own that was never written.
    @Test(arguments: [false, true])
    func aCopyWhoseOriginalIsGoneKeepsTheID(hadAnotherOnRecord: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        var copy = try await Self.makeCopiedUni(in: fixture, whileSealed: true)
        copy.name = "Uni copy"
        copy.isSealed = true
        if hadAnotherOnRecord {
            let fullDisk = FaultyFileSystem(failingWritesUnder: fixture.space("Uni copy"))
            #expect(try await fixture.catalog(fileSystem: fullDisk).open().spaces.count == 2)
        }
        try FileManager.default.removeItem(at: fixture.space("Uni"))
        for _ in 1...2 {
            try FileManager.default.removeItem(at: fixture.spaceFile("Uni copy"))
            #expect(try await fixture.catalog().open().spaces == [copy])
            try Self.expectSettings(of: copy, at: fixture.spaceFile("Uni copy"))
            #expect(try await fixture.catalog().open().spaces == [copy])
        }
    }

    /// The disk was full for the id of its own that the copy got. Elenath has it on record, the copy's backups have
    /// Uni's.
    @Test(arguments: [false, true])
    func aCopyWhoseIDWasNeverWrittenLeavesUniItsSafetyCopy(isUniRead: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeCopiedUni(in: fixture, whileSealed: false)
        let fullDisk = FaultyFileSystem(failingWritesUnder: fixture.space("Uni copy"))
        #expect(try await fixture.catalog(fileSystem: fullDisk).open().spaces.count == 2)
        try fixture.write("{ damaged", to: Self.copySettings)
        try await Self.expectSealedCopy(of: uni, in: fixture, isUniRead: isUniRead)
    }

    /// The copy's settings couldn't be read at first, and are damaged by the time they are read for a change. Uni's
    /// can be read, or they still can't.
    @Test(arguments: [false, true], [false, true])
    func aCopyReadLateIsSealedAndUniKeepsItsSafetyCopy(isRenamed: Bool, isUniRead: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeCopiedUni(in: fixture, whileSealed: true)
        let before = try Self.safetyCopy(of: uni, in: fixture)
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        files.forbid(Self.copySettings)
        if !isUniRead { files.forbid(Self.uniSettings) }
        let catalog = fixture.catalog(fileSystem: files)
        var shown = try #require(try await catalog.open().spaces.last)
        if isRenamed {
            shown = try await catalog.renameSpace(shown.id, to: "Archive")
        }
        files.allow(Self.copySettings)
        try fixture.write("{ damaged", to: "\(shown.name)/.space/space.json")

        var edited = shown
        edited.color = .palette(.rose)
        var copy = uni
        copy.id = shown.id
        copy.name = shown.name
        copy.color = edited.color
        copy.isSealed = true
        #expect(try await catalog.update(edited, changedFrom: shown) == copy)
        #expect(await catalog.spaces() == [isUniRead ? uni : Self.standIn(for: uni), copy])
        #expect(try Self.safetyCopy(of: uni, in: fixture) == before)
        #expect(try await fixture.catalog().open().spaces == [uni, copy])
    }

    /// The disk is full when the copy's settings are read for a change. The next try finds them damaged, with Uni's id
    /// known from the first one: from Uni's safety copy, or from the copy's own file, which was good then.
    @Test(arguments: [false, true])
    func aCopyReadLateStaysSealedWhenTheDiskWasFull(isDamagedAtFirst: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeCopiedUni(in: fixture, whileSealed: true)
        let before = try Self.safetyCopy(of: uni, in: fixture)
        let fullDisk = FaultyFileSystem(failingWritesUnder: fixture.space("Uni copy"))
        let files = UnreadableFileSystem(base: fullDisk)
        files.forbid(Self.copySettings)
        let catalog = fixture.catalog(fileSystem: files)
        let shown = try #require(try await catalog.open().spaces.last)
        files.allow(Self.copySettings)
        if isDamagedAtFirst { try fixture.write("{ damaged", to: Self.copySettings) }

        var edited = shown
        edited.color = .palette(.rose)
        await #expect(throws: CocoaError.self) { try await catalog.update(edited, changedFrom: shown) }
        try fixture.write("{ damaged", to: Self.copySettings)
        fullDisk.allowWrites(.max)
        var copy = uni
        copy.id = shown.id
        copy.name = shown.name
        copy.color = edited.color
        copy.isSealed = true
        #expect(try await catalog.update(edited, changedFrom: shown) == copy)
        #expect(try Self.safetyCopy(of: uni, in: fixture) == before)
        #expect(try await fixture.catalog().open().spaces == [uni, copy])
    }

    /// A change fails right after the copy's file was read, which says Uni's id: Uni's own settings can't be read either, or
    /// Uni is gone and the disk is full. The next try finds the file damaged. Uni's safety copy, which is open, isn't the
    /// copy's.
    @Test(arguments: [false, true])
    func aCopyStaysSealedWhenItsChangeFailedAfterItWasRead(isUniThere: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let uni = try await Self.makeCopiedUni(in: fixture, whileSealed: true)
        let before = try Self.safetyCopy(of: uni, in: fixture)
        if !isUniThere { try FileManager.default.removeItem(at: fixture.space("Uni")) }
        let fullDisk = FaultyFileSystem(failingWritesUnder: fixture.space("Uni copy"))
        let files = UnreadableFileSystem(base: fullDisk)
        files.forbid(Self.uniSettings)
        files.forbid(Self.copySettings)
        let catalog = fixture.catalog(fileSystem: files)
        let shown = try #require(try await catalog.open().spaces.last)
        files.allow(Self.copySettings)

        var edited = shown
        edited.color = .palette(.rose)
        await #expect(throws: (any Error).self) { try await catalog.update(edited, changedFrom: shown) }
        try fixture.write("{ damaged", to: Self.copySettings)
        fullDisk.allowWrites(.max)
        var copy = uni
        copy.id = isUniThere ? shown.id : uni.id
        copy.name = shown.name
        copy.color = edited.color
        copy.isSealed = true
        #expect(try await catalog.update(edited, changedFrom: shown) == copy)
        #expect(try await fixture.catalog().open().spaces == (isUniThere ? [uni, copy] : [copy]))
        if isUniThere { #expect(try Self.safetyCopy(of: uni, in: fixture) == before) }
    }

    // MARK: - Homes of the calendar's subjects

    private static let physics = UUID(uuidString: "8E2F0000-0000-4000-8000-000000000001")!
    private static let shifts = UUID(uuidString: "8E2F0000-0000-4000-8000-000000000002")!
    private static let inUni = SubjectHome(space: SpaceID())
    private static let inRedCross = SubjectHome(space: SpaceID())

    /// The home was chosen when the app hadn't been shown yet what `open()` read.
    @Test func aHomeKeepsTheOneThatAnotherMacChose() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        let shown = try await catalog.create().calendarSettings
        let there = fixture.catalog(safety: fixture.folder.child("Other safety"))
        _ = try await there.open()
        let sealed = CalendarSettings(homes: [Self.shifts: Self.inRedCross])
        #expect(try await there.saveCalendarSettings(sealed, changedFrom: shown) == sealed)
        #expect(try await catalog.open().calendarSettings == sealed)

        let edited = CalendarSettings(homes: [Self.physics: Self.inUni])
        let saved = try await catalog.saveCalendarSettings(edited, changedFrom: shown)
        #expect(saved.homes == [Self.physics: Self.inUni, Self.shifts: Self.inRedCross])
        #expect(await catalog.calendarSettings() == saved)
        #expect(try await there.open().calendarSettings == saved)
    }

    /// The same before the watcher has said that library.json changed.
    @Test func aHomeIsNotSavedOverALibraryFileThatNobodyHasRead() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        let shown = try await catalog.create().calendarSettings
        let there = fixture.catalog(safety: fixture.folder.child("Other safety"))
        _ = try await there.open()
        let sealed = CalendarSettings(homes: [Self.shifts: Self.inRedCross])
        #expect(try await there.saveCalendarSettings(sealed, changedFrom: shown) == sealed)

        let before = TestFiles.snapshot(of: fixture.folder.url)
        let edited = CalendarSettings(homes: [Self.physics: Self.inUni])
        await #expect(throws: DocumentStoreError.changedOnDisk) {
            try await catalog.saveCalendarSettings(edited, changedFrom: shown)
        }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        #expect(await catalog.calendarSettings() == shown)

        _ = try await catalog.open()
        let saved = try await catalog.saveCalendarSettings(edited, changedFrom: shown)
        #expect(saved.homes == [Self.physics: Self.inUni, Self.shifts: Self.inRedCross])
        #expect(try await there.open().calendarSettings == saved)
    }

    @Test func theSameHomeTwiceIsWrittenOnce() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        let shown = try await catalog.create().calendarSettings
        let edited = CalendarSettings(homes: [Self.physics: Self.inUni])
        #expect(try await catalog.saveCalendarSettings(edited, changedFrom: shown) == edited)

        let before = TestFiles.snapshot(of: fixture.folder.url)
        fixture.clock.advance(by: 60 * 60)
        #expect(try await catalog.saveCalendarSettings(edited, changedFrom: shown) == edited)
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
    }

    /// What the catalog has is what library.json says, so the home is still a change the next time.
    @Test func aHomeThatCouldNotBeSavedIsSavedTheNextTime() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let files = HookedFileSystem()
        let catalog = fixture.catalog(fileSystem: files)
        let shown = try await catalog.create().calendarSettings
        let edited = CalendarSettings(homes: [Self.physics: Self.inUni])
        files.setHook { change, url in
            if change == .write, url.lastPathComponent == "library.json" {
                throw CocoaError(.fileWriteOutOfSpace)
            }
        }
        await #expect(throws: CocoaError.self) {
            try await catalog.saveCalendarSettings(edited, changedFrom: shown)
        }
        #expect(await catalog.calendarSettings() == shown)

        files.setHook(nil)
        #expect(try await catalog.saveCalendarSettings(edited, changedFrom: shown) == edited)
        #expect(try await fixture.catalog().open().calendarSettings == edited)
    }

    /// Damage is written back as it was found, so the home would be lost.
    @Test func aHomeOnTopOfDamageThatNobodySettledIsRefused() async throws {
        let fixture = try Fixture()
        defer { fixture.folder.remove() }
        let catalog = fixture.catalog()
        let created = try await catalog.create()
        let damaged = LibraryDocument(id: created.id, settings: ["calendar": .object(["homes": .array([])])])
        let data = try DocumentCodec.encode(damaged, savedAt: fixture.clock.now)
        try fixture.write(String(decoding: data, as: UTF8.self), to: ".elenath/library.json")
        let read = try await catalog.open().calendarSettings
        #expect(read.isDamaged)

        let shown = created.calendarSettings
        let edited = CalendarSettings(homes: [Self.physics: Self.inUni])
        let before = TestFiles.snapshot(of: fixture.folder.url)
        fixture.clock.advance(by: 60 * 60)
        await #expect(throws: DocumentStoreError.changedOnDisk) {
            try await catalog.saveCalendarSettings(edited, changedFrom: shown)
        }
        // A home that is taken away leaves the damage as it is, but it is a change too.
        await #expect(throws: DocumentStoreError.changedOnDisk) {
            try await catalog.saveCalendarSettings(shown, changedFrom: edited)
        }
        #expect(try await catalog.saveCalendarSettings(edited, changedFrom: edited) == read)
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        #expect(await catalog.calendarSettings() == read)

        // The app settles it for the calendar's subjects, with the home on top, and saves once more.
        var settled = read.applying(changesFrom: shown, to: edited)
        _ = settled.settleDamage(subjects: [Self.physics, Self.shifts])
        #expect(try await catalog.saveCalendarSettings(settled, changedFrom: read) == settled)
        let opened = try await fixture.catalog().open().calendarSettings
        #expect(opened == settled)
        #expect(opened.entry(forSubject: Self.physics) == .home(Self.inUni))
        #expect(opened.entry(forSubject: Self.shifts) == .unreadable)
    }
}
