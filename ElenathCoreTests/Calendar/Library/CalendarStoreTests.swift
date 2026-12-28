import ElenathCore
import Foundation
import Testing

/// The calendar inside the library: `Calendar/.ithil/events.json`, with Ithil's backups and Elenath's
/// safety copy and recovery.
struct CalendarStoreTests {
    @Test func theFirstLoadMakesAnEmptyCalendarInTheLibrary() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let load = try await fixture.calendarStore().load()
        #expect(load.isNew)
        #expect(!load.startedOverLostFile)
        #expect(!load.isReadOnly)
        #expect(load.recovery == nil)
        #expect(load.document.events.isEmpty && load.document.subjects.isEmpty)

        let data = try Data(contentsOf: fixture.url("Calendar/.ithil/events.json"))
        #expect(try DocumentCodec.decode(CalendarDocument.self, from: data).document == load.document)
        // The calendar's folder is never a space.
        let snapshot = try await fixture.catalog.open()
        #expect(!snapshot.spaces.contains { $0.name == "Calendar" })
        #expect(snapshot.spaceNamedCalendar == nil)
    }

    @Test func savesAndLoadsWithIthilsBackups() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let store = fixture.calendarStore()
        _ = try await store.load()
        var calendar = CalendarFixtures.sampleCalendar()
        try await store.save(calendar)
        fixture.clock.advance(by: 2 * 60 * 60)
        calendar.events.removeLast()
        try await store.save(calendar)

        let backups = fixture.names(in: "Calendar/.ithil/backups")
        #expect(backups.count == 2)
        #expect(backups.allSatisfy { $0.hasPrefix("events-") && $0.hasSuffix(".json") })
        let again = try await fixture.calendarStore().load()
        #expect(again.document == calendar)
        #expect(!again.isNew)
    }

    @Test func theSafetyCopyLivesBesideTheSpaces() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let libraryID = LibraryID()
        let store = fixture.calendarStore(libraryID: libraryID)
        _ = try await store.load()
        let calendar = CalendarFixtures.sampleCalendar()
        try await store.save(calendar)
        let copy = fixture.safety.appending(path: "\(libraryID.rawValue.uuidString)/\(calendar.id.uuidString).json")
        #expect(FileManager.default.fileExists(atPath: copy.path))
    }

    @Test func aDamagedFileComesBackFromABackupAndIsSetAside() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let store = fixture.calendarStore()
        _ = try await store.load()
        let calendar = CalendarFixtures.sampleCalendar()
        try await store.save(calendar)
        fixture.clock.advance(by: 2 * 60 * 60)
        try await store.save(CalendarDocument(id: calendar.id))  // The current file is backed up first.
        try fixture.write("{ damaged", to: "Calendar/.ithil/events.json")

        // Another library id: no safety copy to find, so the newest backup is used.
        let load = try await fixture.calendarStore(libraryID: LibraryID()).load()
        guard case .backup = load.recovery?.source else {
            Issue.record("Expected a recovery from a backup")
            return
        }
        #expect(load.document == calendar)
        #expect(fixture.names(in: "Calendar/.ithil").contains { $0.hasPrefix("events.corrupt-") })
    }

    @Test func theSafetyCopyBringsBackALostCalendarFolder() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let libraryID = LibraryID()
        let store = fixture.calendarStore(libraryID: libraryID)
        _ = try await store.load()
        let calendar = CalendarFixtures.sampleCalendar()
        try await store.save(calendar)
        try FileManager.default.removeItem(at: fixture.url("Calendar"))

        let load = try await fixture.calendarStore(knownCalendarID: calendar.id, libraryID: libraryID).load()
        guard case .safetyCopy = load.recovery?.source else {
            Issue.record("Expected a recovery from the safety copy")
            return
        }
        #expect(load.document == calendar)
        #expect(fixture.exists("Calendar/.ithil/events.json"))
    }

    /// With nothing to bring events.json back from, an empty calendar starts, the app is told, and the
    /// event folders stay as they are.
    @Test func aLostFileWithNothingToRecoverStartsEmptyAndSaysSo() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        _ = try await fixture.calendarStore().load()
        try fixture.write("Notes for the lab", to: "Calendar/2026-11-16/14.00 Lab/Handout.txt")
        try FileManager.default.removeItem(at: fixture.url("Calendar/.ithil"))

        let load = try await fixture.calendarStore(libraryID: LibraryID()).load()
        #expect(load.isNew)
        #expect(load.startedOverLostFile)
        #expect(try fixture.read("Calendar/2026-11-16/14.00 Lab/Handout.txt") == "Notes for the lab")
    }

    @Test func aCalendarFromANewerVersionIsShownAndNeverWritten() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let calendar = CalendarFixtures.sampleCalendar()
        var object = try #require(
            try JSONSerialization.jsonObject(with: DocumentCodec.encode(calendar, savedAt: CalendarFixtures.start))
                as? [String: Any])
        object["schemaVersion"] = 2
        object["somethingNew"] = ["kept": true]
        let bytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        try FileManager.default.createDirectory(
            at: fixture.url("Calendar/.ithil"), withIntermediateDirectories: true, attributes: nil)
        try bytes.write(to: fixture.url("Calendar/.ithil/events.json"))

        let store = fixture.calendarStore()
        let load = try await store.load()
        #expect(load.isReadOnly)
        #expect(load.document == calendar)
        await #expect(throws: DocumentStoreError.readOnly) {
            try await store.save(CalendarDocument())
        }
        #expect(try Data(contentsOf: fixture.url("Calendar/.ithil/events.json")) == bytes)
    }

    /// The last folder that is there is empty. While it can't be listed there may be a calendar in it, so the calendar
    /// only reads as empty once it can.
    @Test(arguments: ["Elenath", "Elenath/Calendar", "Elenath/Calendar/.ithil"])
    func aReadOnlyLibraryGetsNoCalendar(lastFolder: String) async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let name = try fixture.folder.makeDirectory(lastFolder).lastPathComponent
        let before = TestFiles.snapshot(of: fixture.folder.url)
        let files = UnlistableFileSystem(base: fixture.fileSystem)
        files.forbid(name)
        let store = fixture.calendarStore(fileSystem: files)
        let caught = await #expect(throws: DocumentStoreError.self) { try await store.load(readOnly: true) }
        #expect(storeErrorIsUnavailable(caught))

        files.allow(name)
        let load = try await store.load(readOnly: true)
        #expect(load.isReadOnly)
        #expect(load.document.events.isEmpty)
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
        await #expect(throws: DocumentStoreError.readOnly) {
            try await store.save(CalendarDocument())
        }
    }

    @Test func aReadOnlyLibraryReadsItsCalendarWithoutWriting() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let store = fixture.calendarStore()
        _ = try await store.load()
        let calendar = CalendarFixtures.sampleCalendar()
        try await store.save(calendar)
        let before = fixture.names(in: "Calendar/.ithil")
        let bytes = try Data(contentsOf: fixture.url("Calendar/.ithil/events.json"))

        let load = try await fixture.calendarStore().load(readOnly: true)
        #expect(load.isReadOnly)
        #expect(load.document == calendar)
        #expect(fixture.names(in: "Calendar/.ithil") == before)
        #expect(try Data(contentsOf: fixture.url("Calendar/.ithil/events.json")) == bytes)
    }

    /// Read-only, too, `.ithil` is never read through a link: it would show another folder's calendar.
    @Test func aReadOnlyLibraryNeverReadsThroughALinkedMetadataFolder() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let elsewhere = try fixture.folder.makeDirectory("Elsewhere")
        try DocumentCodec.encode(CalendarFixtures.sampleCalendar(), savedAt: CalendarFixtures.start).write(
            to: elsewhere.appending(component: "events.json"))
        try FileManager.default.createDirectory(
            at: fixture.url("Calendar"), withIntermediateDirectories: true, attributes: nil)
        try FileManager.default.createSymbolicLink(at: fixture.url("Calendar/.ithil"), withDestinationURL: elsewhere)
        await #expect(throws: CalendarStoreError.notAFolder) {
            _ = try await fixture.calendarStore().load(readOnly: true)
        }
    }

    /// Elenath 0.1 let a space be called "Calendar". It stays a space, untouched, until it is renamed.
    @Test func aSpaceCalledCalendarFromAnOlderVersionStaysASpace() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let old = SpaceDocument(sealed: false, description: "My timetable notes")
        try fixture.write(
            String(decoding: try DocumentCodec.encode(old, savedAt: LibraryFixture.start), as: UTF8.self),
            to: "Calendar/.space/space.json")
        try fixture.write("Week 1: Physics\n", to: "Calendar/Timetable.md")

        let snapshot = try await fixture.catalog.open()
        let space = try #require(snapshot.spaces.first { $0.name == "Calendar" })
        #expect(space.id == old.id)
        #expect(snapshot.spaceNamedCalendar == old.id)

        await #expect(throws: CalendarStoreError.nameTakenBySpace) {
            _ = try await fixture.calendarStore().load()
        }
        #expect(!fixture.exists("Calendar/.ithil"))

        // Renamed, the space keeps its notes and the calendar gets its folder.
        let renamed = try await fixture.catalog.renameSpace(old.id, to: "Timetable")
        #expect(renamed.name == "Timetable")
        let load = try await fixture.calendarStore().load()
        #expect(load.isNew)
        #expect(try fixture.read("Timetable/Timetable.md") == "Week 1: Physics\n")
        let reopened = try await fixture.catalog.open()
        #expect(reopened.spaceNamedCalendar == nil)
        #expect(reopened.spaces.map(\.name).sorted() == ["Timetable"])
    }

    @Test func aLinkOrAFileCalledCalendarIsNeverUsed() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let elsewhere = try fixture.folder.makeDirectory("Elsewhere")
        try FileManager.default.createSymbolicLink(at: fixture.url("Calendar"), withDestinationURL: elsewhere)
        await #expect(throws: CalendarStoreError.notAFolder) {
            _ = try await fixture.calendarStore().load()
        }
        #expect(TestFiles.names(in: elsewhere).isEmpty)

        try FileManager.default.removeItem(at: fixture.url("Calendar"))
        try fixture.write("not a folder", to: "Calendar")
        await #expect(throws: CalendarStoreError.notAFolder) {
            _ = try await fixture.calendarStore().load()
        }
        #expect(try fixture.read("Calendar") == "not a folder")
    }

    // MARK: - An events.json that can't be read just now

    /// What the disk says about an events.json that is there.
    enum Sight: CaseIterable {
        /// It can be seen but not read.
        case unreadable
        /// It can't be looked at, and its folder can't be listed.
        case unseen
    }

    @Test(arguments: Sight.allCases, [false, true])
    func aCalendarThatCannotBeReadIsLeftAlone(sight: Sight, readOnly: Bool) async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let libraryID = LibraryID()
        let calendar = CalendarFixtures.sampleCalendar()
        let first = fixture.calendarStore(libraryID: libraryID)
        _ = try await first.load()
        try await first.save(calendar)
        let folders = UnlistableFileSystem(base: fixture.fileSystem)
        let files = UnreadableFileSystem(base: folders)
        switch sight {
        case .unreadable:
            files.forbid("events.json")
        case .unseen:
            files.hide("events.json")
            folders.forbid(".ithil")
        }
        let before = TestFiles.snapshot(of: fixture.folder.url)

        let store = fixture.calendarStore(knownCalendarID: calendar.id, libraryID: libraryID, fileSystem: files)
        let caught = await #expect(throws: DocumentStoreError.self) { try await store.load(readOnly: readOnly) }
        #expect(storeErrorIsUnavailable(caught))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        files.allow("events.json")
        folders.allow(".ithil")
        let load = try await store.load(readOnly: readOnly)
        #expect(load.document == calendar)
        #expect(load.recovery == nil)
        #expect(!load.isNew && load.isReadOnly == readOnly)
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
    }

    /// A link or a folder in its place certainly isn't the calendar's file, so trying again can't help. In a
    /// read-only library it is left where it is.
    @Test(arguments: [false, true])
    func somethingElseInPlaceOfAReadOnlyCalendarIsDamage(isFolder: Bool) async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let elsewhere = fixture.folder.child("events.json")
        let calendar = CalendarFixtures.sampleCalendar()
        try DocumentCodec.encode(calendar, savedAt: CalendarFixtures.start).write(to: elsewhere)
        try FileManager.default.createDirectory(
            at: fixture.url("Calendar/.ithil"), withIntermediateDirectories: true, attributes: nil)
        let place = fixture.url("Calendar/.ithil/events.json")
        if isFolder {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
        } else {
            try FileManager.default.createSymbolicLink(at: place, withDestinationURL: elsewhere)
        }
        let before = TestFiles.snapshot(of: fixture.folder.url)
        let caught = await #expect(throws: DocumentStoreError.self) {
            try await fixture.calendarStore().load(readOnly: true)
        }
        #expect(calendarErrorIsUnreadable(caught))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)
    }

    /// The app reads events.json again when it changes on disk. When that fails, the calendar stays open and its
    /// next changes are saved as soon as the file can be read.
    @Test func aSaveAfterAFailedReloadWorksOnceTheFileCanBeRead() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let files = UnreadableFileSystem(base: fixture.fileSystem)
        let store = fixture.calendarStore(fileSystem: files)
        _ = try await store.load()
        var calendar = CalendarFixtures.sampleCalendar()
        try await store.save(calendar)
        files.forbid("events.json")
        let before = TestFiles.snapshot(of: fixture.folder.url)
        _ = try? await store.load()

        calendar.events.removeLast()
        let caught = await #expect(throws: DocumentStoreError.self) { try await store.save(calendar) }
        #expect(storeErrorIsUnavailable(caught))
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        files.allow("events.json")
        try await store.save(calendar)
        #expect(try await fixture.calendarStore().load().document == calendar)
        #expect(fixture.names(in: "Calendar/.ithil") == ["backups", "events.json"])
    }

    /// A reload can fail before it gets to events.json, and another version can have come by the time the calendar
    /// is saved.
    @Test func aCalendarThatChangedWhileTheLibraryWasGoneIsNotSavedOver() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let store = fixture.calendarStore()
        _ = try await store.load()
        var calendar = CalendarFixtures.sampleCalendar()
        try await store.save(calendar)

        let away = fixture.folder.child("Away")
        try FileManager.default.moveItem(at: fixture.root, to: away)
        await #expect(throws: DocumentStoreError.missing) { try await store.load() }
        try FileManager.default.moveItem(at: away, to: fixture.root)
        var other = calendar
        other.events.removeLast()
        try DocumentCodec.encode(other, savedAt: fixture.clock.now).write(
            to: fixture.url("Calendar/.ithil/events.json"))
        let before = TestFiles.snapshot(of: fixture.folder.url)

        calendar.events.removeFirst()
        await #expect(throws: DocumentStoreError.changedOnDisk) { try await store.save(calendar) }
        #expect(TestFiles.snapshot(of: fixture.folder.url) == before)

        #expect(try await store.load().document == other)
        try await store.save(calendar)
        #expect(try await fixture.calendarStore().load().document == calendar)
    }

    /// A calendar that was made just now, or that is only shown, counts as another version.
    @Test func aLoadSaysWhetherItReadAnotherVersion() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let store = fixture.calendarStore()
        let made = try await store.load()
        #expect(made.isNew && made.isNewVersion)
        #expect(try await !store.load().isNewVersion)

        var calendar = CalendarFixtures.sampleCalendar()
        try await store.save(calendar)
        #expect(try await !store.load().isNewVersion)
        calendar.events.removeLast()
        try DocumentCodec.encode(calendar, savedAt: fixture.clock.now).write(
            to: fixture.url("Calendar/.ithil/events.json"))
        #expect(try await store.load().isNewVersion)
        #expect(try await !store.load().isNewVersion)
        #expect(try await store.load(readOnly: true).isNewVersion)
    }

    @Test func aMissingLibraryIsNeverRecreated() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        try FileManager.default.removeItem(at: fixture.root)
        await #expect(throws: DocumentStoreError.missing) {
            _ = try await fixture.calendarStore().load()
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.root.path))
    }
}
