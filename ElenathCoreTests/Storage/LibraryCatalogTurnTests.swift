import Foundation
import Testing

@testable import ElenathCore

/// `create`, `open` and every change of the library wait for the disk in the middle, and still run one after another.
///
/// `FileSystem` is synchronous, so a change to the disk that is held blocks a thread of Swift's pool, which has as few of
/// them as the machine has cores. That is why these tests run one at a time, and each holds one change.
@Suite(.serialized, .timeLimit(.minutes(2)))
struct LibraryCatalogTurnTests {
    /// Counts what happens, for whoever looks from another task.
    private final class Tally: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        var count: Int { lock.withLock { value } }

        /// Returns the count with this one.
        @discardableResult
        func add() -> Int {
            lock.withLock {
                value += 1
                return value
            }
        }
    }

    /// A change to the disk that waits, as on a slow disk, until the test lets it go.
    private final class HeldChange: @unchecked Sendable {
        private let arrivals = Tally()
        private let goneOnAlone = Tally()
        private let goOn = DispatchSemaphore(value: 0)

        /// Called where a change is about to be made. The first one waits, and gets true. After a minute it goes on by
        /// itself, so that a test fails instead of hanging.
        @discardableResult
        func hold() -> Bool {
            guard arrivals.add() == 1 else { return false }
            if goOn.wait(timeout: .now() + 60) == .timedOut {
                goneOnAlone.add()
            }
            return true
        }

        /// Returns once the change waits.
        func waitUntilHeld() async throws {
            while arrivals.count == 0 {
                try await Task.sleep(for: .milliseconds(5))
            }
        }

        /// Lets the change go on. False if it already has.
        func letGo() -> Bool {
            goOn.signal()
            return goneOnAlone.count == 0
        }
    }

    /// The library of `fixture` with a space "Uni", opened over a disk whose changes a test can hold. `fixture.catalog`
    /// is another Mac, or a look at what is on the disk.
    private static func openUni(
        in fixture: LibraryFixture
    ) async throws -> (catalog: LibraryCatalog, files: HookedFileSystem, uni: Space) {
        let uni = try await fixture.catalog.createSpace(named: "Uni")
        let files = HookedFileSystem()
        let catalog = LibraryCatalog(
            root: fixture.root, safetyDirectory: fixture.safety, fileSystem: files, timeSource: fixture.clock)
        #expect(try await catalog.open().spaces == [uni])
        return (catalog, files, uni)
    }

    /// Holds the first write of a file, named by the end of its path.
    private static func holdWrite(of path: String, in files: HookedFileSystem) -> HeldChange {
        let held = HeldChange()
        files.setHook { change, url in
            if change == .write, url.path.hasSuffix("/" + path) {
                held.hold()
            }
        }
        return held
    }

    /// Starts `calls` behind the one whose change is held, and returns once all of them wait for their turn. It would be
    /// the bug if one got to its end instead, at once or when the held change has gone on by itself.
    private static func startBehind<Success: Sendable>(
        _ catalog: LibraryCatalog, _ calls: [@Sendable () async throws -> Success],
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> [Task<Success, any Error>] {
        let ended = Tally()
        let tasks = calls.map { call in
            Task {
                defer { ended.add() }
                return try await call()
            }
        }
        while await catalog.waitingTurnCount + ended.count < calls.count {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await catalog.waitingTurnCount == calls.count, sourceLocation: sourceLocation)
        return tasks
    }

    private static func startBehind<Success: Sendable>(
        _ catalog: LibraryCatalog, sourceLocation: SourceLocation = #_sourceLocation,
        _ call: @escaping @Sendable () async throws -> Success
    ) async throws -> Task<Success, any Error> {
        try await startBehind(catalog, [call], sourceLocation: sourceLocation)[0]
    }

    private static func savedOrder(in fixture: LibraryFixture) throws -> [SpaceID] {
        let file = fixture.root.appending(components: ".elenath", "library.json", directoryHint: .notDirectory)
        return try DocumentCodec.decode(LibraryDocument.self, from: Data(contentsOf: file)).document.spaces
    }

    /// A subject's home, which decides whether its events are sealed.
    private static func home(in space: Space) -> CalendarSettings {
        var settings = CalendarSettings(calendarID: UUID())
        settings.setHome(SubjectHome(space: space.id), forSubject: UUID())
        return settings
    }

    /// The calendar saves its settings while onboarding makes the first spaces. Both change library.json.
    @Test(arguments: [false, true])
    func twoChangesOfTheLibraryFileAtOnceAreBothKept(settingsFirst: Bool) async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let (catalog, files, uni) = try await Self.openUni(in: fixture)
        let personal = SpaceID()
        let settings = Self.home(in: uni)
        let makeSpace: @Sendable () async throws -> Void = {
            _ = try await catalog.createSpace(named: "Personal", id: personal)
        }
        let saveSettings: @Sendable () async throws -> Void = {
            try await catalog.saveCalendarSettings(settings, changedFrom: CalendarSettings())
        }

        let held = Self.holdWrite(of: ".elenath/library.json", in: files)
        let first = Task { try await (settingsFirst ? saveSettings : makeSpace)() }
        try await held.waitUntilHeld()
        let second = try await Self.startBehind(catalog, settingsFirst ? makeSpace : saveSettings)
        #expect(held.letGo())
        try await first.value
        try await second.value

        #expect(try Self.savedOrder(in: fixture) == [uni.id, personal])
        #expect(try await fixture.catalog.open().calendarSettings == settings)
        // The next change starts from what is in memory.
        #expect(await catalog.calendarSettings() == settings)
        try await catalog.reorderSpaces([])
        #expect(try Self.savedOrder(in: fixture) == [uni.id, personal])
    }

    /// The user thinks better of it at once.
    @Test func aHomeTakenAwayWhileItIsSavedIsGone() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let (catalog, files, uni) = try await Self.openUni(in: fixture)
        let settings = Self.home(in: uni)
        let held = Self.holdWrite(of: ".elenath/library.json", in: files)
        let choosing = Task { try await catalog.saveCalendarSettings(settings, changedFrom: CalendarSettings()) }
        try await held.waitUntilHeld()
        let takingAway = try await Self.startBehind(catalog) {
            try await catalog.saveCalendarSettings(CalendarSettings(), changedFrom: settings)
        }
        #expect(held.letGo())
        #expect(try await choosing.value == settings)
        #expect(try await takingAway.value == CalendarSettings())

        #expect(await catalog.calendarSettings() == CalendarSettings())
        #expect(try await fixture.catalog.open().calendarSettings == CalendarSettings())
    }

    /// `open()` has read "Uni" already, and is giving a folder made in Finder its settings.
    @Test func aSpaceRenamedWhileTheLibraryOpensKeepsItsNewName() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let (catalog, files, uni) = try await Self.openUni(in: fixture)
        try FileManager.default.createDirectory(
            at: fixture.root.appending(component: "Work"), withIntermediateDirectories: false, attributes: nil)

        let held = Self.holdWrite(of: "Work/.space/space.json", in: files)
        let opening = Task { try await catalog.open() }
        try await held.waitUntilHeld()
        let renaming = try await Self.startBehind(catalog) { try await catalog.renameSpace(uni.id, to: "University") }
        #expect(held.letGo())
        _ = try await opening.value
        var university = try await renaming.value

        #expect(await catalog.spaces().map(\.name) == ["University", "Work"])
        university.symbol = "star"
        #expect(try await catalog.update(university) == university)
        #expect(try await fixture.catalog.open().spaces.first == university)
    }

    /// `open()` has listed the spaces' folders already.
    @Test func aSpaceMadeWhileTheLibraryOpensIsStillThereAfterwards() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let (catalog, files, uni) = try await Self.openUni(in: fixture)
        try FileManager.default.createDirectory(
            at: fixture.root.appending(component: "Work"), withIntermediateDirectories: false, attributes: nil)

        let held = Self.holdWrite(of: "Work/.space/space.json", in: files)
        let opening = Task { try await catalog.open() }
        try await held.waitUntilHeld()
        let making = try await Self.startBehind(catalog) {
            try await catalog.createSpace(named: "Personal", sealed: true)
        }
        #expect(held.letGo())
        let work = try #require(try await opening.value.spaces.last)
        let personal = try await making.value

        #expect(work.name == "Work")
        #expect(await catalog.spaces() == [uni, personal, work])
        #expect(try await fixture.catalog.open().spaces == [uni, personal, work])
    }

    /// Another Mac seals "Uni" while `open()` fails and a change waits behind it. Nobody here has read that.
    @Test func whatChangesOutsideWhileTheLibraryFailsToOpenIsNotWrittenOver() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let (catalog, files, uni) = try await Self.openUni(in: fixture)
        // library.json is damaged, and can't be set aside just then.
        try Data("{".utf8).write(to: fixture.root.appending(components: ".elenath", "library.json"))
        let held = HeldChange()
        files.setHook { change, url in
            if change == .move, url.lastPathComponent == "library.json" {
                held.hold()
                throw CocoaError(.fileWriteUnknown)
            }
        }
        let opening = Task { try await catalog.open() }
        try await held.waitUntilHeld()
        var starred = uni
        starred.symbol = "star"
        let changing = try await Self.startBehind(catalog) { [starred] in
            try await catalog.update(starred, changedFrom: uni)
        }
        var sealed = uni
        sealed.isSealed = true
        try await fixture.catalog.update(sealed, changedFrom: uni)
        #expect(held.letGo())
        await #expect(throws: DocumentStoreError.self) { try await opening.value }

        await #expect(throws: DocumentStoreError.changedOnDisk) { try await changing.value }
        await #expect(throws: DocumentStoreError.changedOnDisk) { try await catalog.update(starred, changedFrom: uni) }
        files.setHook(nil)
        #expect(try await catalog.open().spaces == [sealed])
    }

    /// The disk is full for the first change only.
    @Test func aChangeThatThrowsDoesNotStopTheOneBehindIt() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let (catalog, files, uni) = try await Self.openUni(in: fixture)
        let settings = Self.home(in: uni)
        let held = HeldChange()
        files.setHook { change, url in
            if change == .write, url.lastPathComponent == "library.json", held.hold() {
                throw CocoaError(.fileWriteOutOfSpace)
            }
        }
        let making = Task { try await catalog.createSpace(named: "Personal") }
        try await held.waitUntilHeld()
        let saving = try await Self.startBehind(catalog) {
            try await catalog.saveCalendarSettings(settings, changedFrom: CalendarSettings())
        }
        #expect(held.letGo())
        await #expect(throws: CocoaError.self) { try await making.value }
        #expect(try await saving.value == settings)

        #expect(await catalog.spaces() == [uni])
        #expect(await catalog.calendarSettings() == settings)
        let opened = try await fixture.catalog.open()
        #expect(opened.spaces == [uni])
        #expect(opened.calendarSettings == settings)
    }

    /// Everything that takes a turn. Some of them throw here, once it is theirs.
    private enum Call: CaseIterable {
        case create, open, saveCalendarSettings, createSpace, update
        case renameSpace, reorderSpaces, trashSpace, restoreSpace

        func make(_ catalog: LibraryCatalog, uni: Space, settings: CalendarSettings) async throws {
            switch self {
            case .create: _ = try await catalog.create()
            case .open: _ = try await catalog.open()
            case .saveCalendarSettings:
                try await catalog.saveCalendarSettings(settings, changedFrom: CalendarSettings())
            case .createSpace: _ = try await catalog.createSpace(named: "Personal")
            case .update: try await catalog.update(uni)
            case .renameSpace: _ = try await catalog.renameSpace(uni.id, to: "University")
            case .reorderSpaces: try await catalog.reorderSpaces([uni.id])
            case .trashSpace: _ = try await catalog.trashSpace(SpaceID())
            case .restoreSpace:
                try await catalog.restoreSpace(from: catalog.root.appending(component: "Gone"), named: "Gone")
            }
        }
    }

    @Test func everyChangeWaitsItsTurnAndHandsItOn() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let (catalog, files, uni) = try await Self.openUni(in: fixture)
        let settings = Self.home(in: uni)
        let held = Self.holdWrite(of: ".elenath/library.json", in: files)
        let first = Task { try await catalog.reorderSpaces([]) }
        try await held.waitUntilHeld()
        let others = try await Self.startBehind(
            catalog, Call.allCases.map { call in { try await call.make(catalog, uni: uni, settings: settings) } })

        // What only reads doesn't wait.
        #expect(await catalog.spaces() == [uni])
        #expect(await catalog.calendarSettings() == CalendarSettings())
        #expect(try await catalog.listing(of: .root, in: .space(uni.id)).notes.isEmpty)
        try await catalog.ensureInbox()

        #expect(held.letGo())
        try await first.value
        for other in others {
            _ = await other.result
        }
        #expect(await catalog.waitingTurnCount == 0)
        let spaces = await catalog.spaces()
        #expect(spaces.map(\.name) == ["University", "Personal"])
        let opened = try await fixture.catalog.open()
        #expect(opened.spaces == spaces)
        #expect(opened.calendarSettings == settings)
    }
}
