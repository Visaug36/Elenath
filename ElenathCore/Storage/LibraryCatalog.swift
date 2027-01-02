import Foundation

/// The library as `LibraryCatalog.open()` found it.
public struct LibrarySnapshot: Sendable {
    public var id: LibraryID
    /// The spaces in sidebar order.
    public var spaces: [Space]
    /// library.json was written by a newer Elenath, so nothing in the library is changed.
    public var isReadOnly: Bool
    /// What was restored from a backup or a safety copy while opening. The app tells the user.
    public var recoveries: [RecoveryReport]
    /// Spaces whose space.json could not be read or restored. They count as sealed until the user decides.
    public var sealedByDefault: [SpaceID]
    /// Elenath's calendar settings from library.json (`settings["calendar"]`).
    public var calendarSettings: CalendarSettings
    /// A space made by Elenath 0.1 that is called "Calendar", the name the calendar needs. It stays a space
    /// until the user renames it; the calendar can't open until then.
    public var spaceNamedCalendar: SpaceID?

    public init(
        id: LibraryID, spaces: [Space], isReadOnly: Bool, recoveries: [RecoveryReport], sealedByDefault: [SpaceID],
        calendarSettings: CalendarSettings = CalendarSettings(), spaceNamedCalendar: SpaceID? = nil
    ) {
        self.id = id
        self.spaces = spaces
        self.isReadOnly = isReadOnly
        self.recoveries = recoveries
        self.sealedByDefault = sealedByDefault
        self.calendarSettings = calendarSettings
        self.spaceNamedCalendar = spaceNamedCalendar
    }
}

/// A note in a folder listing.
public struct NoteEntry: Hashable, Sendable {
    public var path: ItemPath
    public var modified: Date?
    public var byteCount: Int64

    public var title: String { path.title }
}

/// A file that isn't a note, in a folder listing.
public struct FileEntry: Hashable, Sendable {
    public var path: ItemPath
    public var modified: Date?
    public var byteCount: Int64

    public var name: String { path.name }
}

/// What is directly inside one folder of a space or of the Inbox, each kind sorted by name.
public struct FolderListing: Hashable, Sendable {
    public var folders: [ItemPath]
    public var notes: [NoteEntry]
    public var files: [FileEntry]
    /// The folder's attachments folder, when it has one: `attachmentFiles(in:of:)` lists what is in it.
    public var attachmentsFolder: ItemPath? = nil
}

public enum LibraryCatalogError: Error, Equatable, Sendable {
    /// The library, or the space, was written by a newer Elenath.
    case readOnly
    /// No space has this id.
    case unknownSpace
    /// Another item in the same folder already has this name (compared as the file system does).
    case nameTaken(String)
    /// The name is one Elenath keeps for itself ("Inbox", "Attachments", a board package).
    case reservedName(String)
    /// The path would lead outside the library, for example through a symbolic link.
    case outsideLibrary
    /// The library must be opened or created first.
    case notOpen
}

/// The library folder: its library.json, its spaces and what is in their folders.
///
/// The folder is the truth (docs/FORMAT.md). Every visible folder directly inside the library, except
/// `Inbox` and `Calendar`, is a space. A folder without `.space` gets a space.json the first time the
/// library is opened. (A space called "Calendar" made by Elenath 0.1 stays a space until it is renamed.)
///
/// **Sealing fails closed.** A space.json that is missing or damaged is restored from its backups or its
/// safety copy. When that isn't possible for a space Elenath has seen before, or the file is there but
/// can't be read, the space counts as sealed until the user decides, so its content is never shown
/// elsewhere by mistake. A file that merely can't be read just now is left alone, and read before the user's
/// decision is written (`update(_:changedFrom:)`).
///
/// **One change at a time.** `create`, `open` and every function that changes something wait for the disk in the
/// middle, so they take turns, in the order they were called: each works with what the one before it left. None of them
/// calls another one, which would wait forever. Functions that only read, and `ensureInbox()`, don't wait for a turn.
///
/// All disk work happens on the actor. Nothing is created, written, moved or trashed outside `root`,
/// except the safety copies in `safetyDirectory`.
public actor LibraryCatalog {
    /// The library folder chosen by the user.
    public nonisolated let root: URL

    private let safetyDirectory: URL
    private let fileSystem: any FileSystem
    private let timeSource: any TimeSource
    private let backupInterval: TimeInterval
    private let maxBackups: Int
    private let log = CoreLog(category: "LibraryCatalog")

    private let libraryStore: DocumentStore<LibraryDocument>
    private var library: LibraryDocument?
    private var isReadOnly = false
    private var entries: [SpaceID: Entry] = [:]
    /// What `update(_:changedFrom:)` restored, for the next `open()` to report.
    private var unreportedRecoveries: [RecoveryReport] = []
    /// `create`, `open` or one change at a time.
    private let turns = TurnQueue()

    /// How many calls are waiting for their turn now; for the tests.
    var waitingTurnCount: Int { turns.waitingCount }

    private struct Entry {
        var space: Space
        /// What else its space.json holds, to be written back with every change.
        var unknownKeys: [String: JSONValue] = [:]
        /// Kept when the space is renamed or gets another id, because it knows which version of the file was read or
        /// written last.
        let store: DocumentStore<SpaceDocument>
        /// Its space.json couldn't be read, or there was none to read, so `space` is a sealed stand-in and not what the
        /// file says. Its id is the one last recorded for its folder's name, or a new one. Nothing is written from it
        /// before its settings have been looked for again (`update(_:changedFrom:)`).
        var hasUnreadSettings = false
        /// Only a backup says its id (`RecoveryReport.hasGuessedID`), which is then the id of the space it was copied from
        /// in Finder, if there is one: `open()` gives this one another id when a second folder has it.
        var hasGuessedID = false

        /// What to write into its space.json.
        var document: SpaceDocument {
            var document = LibraryCatalog.document(of: space)
            document.unknownKeys = unknownKeys
            return document
        }
    }

    /// - Parameters:
    ///   - root: The library folder (the one containing `.elenath`).
    ///   - safetyDirectory: Where safety copies live, e.g. Application Support/Elenath/SafetyCopies.
    ///   - knownLibraryID: The id of the library last opened from this folder, to find its safety copy.
    public init(
        root: URL,
        safetyDirectory: URL,
        knownLibraryID: LibraryID? = nil,
        fileSystem: any FileSystem,
        timeSource: any TimeSource,
        backupInterval: TimeInterval = 15 * 60,
        maxBackups: Int = 50
    ) {
        self.root = root
        self.safetyDirectory = safetyDirectory
        self.fileSystem = fileSystem
        self.timeSource = timeSource
        self.backupInterval = backupInterval
        self.maxBackups = maxBackups
        libraryStore = DocumentStore(
            owner: root, metadataFolderName: LibraryLayout.metadataFolderName, safetyDirectory: safetyDirectory,
            knownDocumentID: knownLibraryID?.rawValue, fileSystem: fileSystem, timeSource: timeSource,
            backupInterval: backupInterval, maxBackups: maxBackups)
    }

    // MARK: - Opening

    /// Writes a brand-new library into an empty folder: library.json and the Inbox. Refuses (throws) when
    /// the folder already holds a library, or when that can't be told just now
    /// (`DocumentStoreError.unavailable`).
    public func create(id: LibraryID = LibraryID()) async throws -> LibrarySnapshot {
        await turns.begin()
        defer { turns.end() }
        let document = LibraryDocument(id: id)
        try await libraryStore.create(document)
        library = document
        isReadOnly = false
        entries = [:]
        try fileSystem.createDirectory(at: LibraryLayout.inboxFolder(in: root))
        return snapshot(recoveries: [], sealedByDefault: [])
    }

    /// Loads library.json and finds the spaces.
    ///
    /// Throws `DocumentStoreError.missing` when there is no library here (or the folder is gone),
    /// `.unreadable` when library.json is damaged beyond recovery, and `.unavailable` when it can't be read
    /// just now: nothing was changed, and trying again can work. A library.json from a newer Elenath opens
    /// read-only.
    public func open() async throws -> LibrarySnapshot {
        await turns.begin()
        defer { turns.end() }
        var recoveries: [RecoveryReport] = []
        do {
            let load = try await libraryStore.load()
            library = load.document
            isReadOnly = false
            if let recovery = load.recovery {
                recoveries.append(recovery)
            }
        } catch DocumentStoreError.newerSchema {
            // Shown as far as this version understands it, and never written.
            let file = LibraryLayout.metadataFolder(in: root).appending(
                component: LibraryLayout.libraryFileName, directoryHint: .notDirectory)
            guard let data = try? fileSystem.readData(at: file), DocumentCodec.isSafeToParse(data),
                let document = try? JSONDecoder().decode(LibraryDocument.self, from: data)
            else {
                throw DocumentStoreError.unreadable("library.json is from a newer Elenath and can't be shown")
            }
            library = document
            isReadOnly = true
        }
        guard let library else { throw LibraryCatalogError.notOpen }

        let known = readKnownFolders(of: library.id)
        var found: [SpaceID: Entry] = [:]
        var sealedByDefault: [SpaceID] = []
        for name in spaceFolderNames() {
            let knownID = known[NameSanitizer.key(name)]
            var result = await loadSpace(folderName: name, knownID: knownID, libraryID: library.id)
            let id = result.entry.space.id
            if let other = found[id] {
                // Two folders with one space.json: a folder copied in Finder. The one Elenath knew keeps
                // the id, the other becomes a space of its own, sealed if the original was.
                var otherGivesWay = knownID == id && known[NameSanitizer.key(other.space.name)] != id
                if other.hasUnreadSettings != result.entry.hasUnreadSettings {
                    // Only one was read. The other has the id by its folder's name, and folders can have been
                    // renamed in Finder: the id stays with the space.json that says it.
                    otherGivesWay = other.hasUnreadSettings
                }
                if other.hasGuessedID != result.entry.hasGuessedID {
                    // Only one has it by a backup, and a folder copied in Finder has the backups of its original. That
                    // one is the original also when its settings can't be read.
                    otherGivesWay = other.hasGuessedID
                }
                if otherGivesWay {
                    found[id] = nil
                    let moved = await giveNewIdentity(to: other)
                    found[moved.space.id] = moved
                    sealedByDefault = sealedByDefault.map { $0 == id ? moved.space.id : $0 }
                } else {
                    result.entry = await giveNewIdentity(to: result.entry)
                }
            }
            found[result.entry.space.id] = result.entry
            if let recovery = result.recovery {
                recoveries.append(recovery)
            }
            if result.sealedByDefault {
                sealedByDefault.append(result.entry.space.id)
            }
        }
        // Who has which id is settled now, so every restored space gets its safety copy: the one there can be as old as
        // the backup the space came from, and open. With a guessed id it can also be a space's that is gone, and newer
        // than the backup. Only then is its folder recorded under the id.
        for (id, entry) in found where !entry.hasUnreadSettings {
            if entry.hasGuessedID || sealedByDefault.contains(id) {
                await entry.store.writeSafetyCopy(of: entry.document)
            }
        }
        entries = found
        writeKnownFolders(of: library.id)
        recoveries.append(contentsOf: unreportedRecoveries)
        unreportedRecoveries = []
        return snapshot(recoveries: recoveries, sealedByDefault: sealedByDefault)
    }

    /// The spaces as last opened or changed, in sidebar order.
    public func spaces() -> [Space] {
        orderedSpaces()
    }

    /// The library as last opened, with every change saved since. It is what there is to show when `open()` throws: a
    /// space's settings are in a file of their own, so a change to them is saved also while library.json can't be read.
    /// Reads nothing. What was restored or sealed by default, only `open()` tells.
    public func heldSnapshot() -> LibrarySnapshot {
        snapshot(recoveries: [], sealedByDefault: [])
    }

    // MARK: - Calendar settings

    /// Elenath's calendar settings, from library.json.
    public func calendarSettings() -> CalendarSettings {
        CalendarSettings(from: library?.settings ?? [:])
    }

    /// Changes Elenath's calendar settings in library.json, keeping its other settings. Only what differs between
    /// `shown`, the settings as the user saw them, and `edited` is changed
    /// (`CalendarSettings.applying(changesFrom:to:)`): another Mac can have written other homes meanwhile. Returns the
    /// settings as library.json has them then. When nothing changes, nothing is written, and they are those it had when
    /// it was last read or written.
    ///
    /// A change is backed up at once, as a space's seal is: a subject's home decides what is sealed, and a library
    /// recovered from a backup must not have forgotten it.
    ///
    /// Damaged settings that nobody has settled (`CalendarSettings.isDamaged`) can't take a change, because they are
    /// written back as they were found. Then this throws `DocumentStoreError.changedOnDisk` and writes nothing.
    /// Settling takes the calendar's subjects, which only the app knows: it opens the library again, settles the
    /// damage and saves once more.
    @discardableResult
    public func saveCalendarSettings(
        _ edited: CalendarSettings, changedFrom shown: CalendarSettings
    ) async throws -> CalendarSettings {
        await turns.begin()
        defer { turns.end() }
        var library = try editableLibrary()
        let settings = CalendarSettings(from: library.settings)
        let changed = settings.applying(changesFrom: shown, to: edited)
        guard !changed.isDamaged || edited == shown else {
            log.notice("The calendar's settings are damaged and nobody has settled them; not changing them")
            throw DocumentStoreError.changedOnDisk
        }
        guard changed != settings else { return settings }
        changed.written(into: &library.settings)
        try await libraryStore.save(library, backingUpNewVersion: true)
        self.library = library
        return calendarSettings()
    }

    // MARK: - Spaces

    /// Makes a new space: its folder, with a space.json. The name is made safe first. The folder shows up only when it
    /// is complete, so when this throws, no space was made.
    public func createSpace(
        named name: String,
        color: SpaceColor = .fallback,
        symbol: String = Space.fallbackSymbol,
        sealed: Bool = false,
        description: String = "",
        keywords: [String] = [],
        id: SpaceID = SpaceID()
    ) async throws -> Space {
        await turns.begin()
        defer { turns.end() }
        var library = try editableLibrary()
        let folderName = try freeSpaceName(name)
        let folder = root.appending(component: folderName, directoryHint: .isDirectory)
        guard PathContainment.isStrictlyInside(folder, folder: root) else { throw LibraryCatalogError.outsideLibrary }
        let document = SpaceDocument(
            id: id, color: color, symbol: symbol, sealed: sealed, description: description, keywords: keywords)
        // The order is saved first, because that can be refused. An id without a folder does no harm there.
        library.spaces.append(document.id)
        try await save(library)
        // The library can have gone meanwhile. Its `.elenath` is never made here: a folder that has one is a library.
        guard fileSystem.info(at: LibraryLayout.metadataFolder(in: root))?.isDirectory == true else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSURLErrorKey: root])
        }
        // `open()` takes a folder without settings for one made in Finder, which mixes. So this one gets its settings
        // out of sight, and then its place in one step.
        let unfinished = LibraryLayout.unfinishedSpaceFolder(for: document.id, in: root)
        try fileSystem.createDirectory(at: unfinished)
        let store = makeSpaceStore(folder: unfinished, knownID: document.id, libraryID: library.id)
        do {
            try await store.create(document)
            await store.goOn(in: folder)
            // The name can have been taken in Finder meanwhile.
            try checkSpaceNameIsFree(folderName)
            try fileSystem.moveItem(at: unfinished, to: folder)
        } catch {
            // It holds nothing but that space.json. One that stays, as after a crash, does no harm: nothing reads it.
            try? fileSystem.removeItem(at: unfinished)
            throw error
        }
        let space = Self.space(named: folderName, from: document, isReadOnly: false)
        entries[space.id] = Entry(space: space, store: store)
        writeKnownFolders(of: library.id)
        return space
    }

    /// Changes a space's settings: color, symbol, sealed, description and keywords. Its name is changed
    /// with `renameSpace`. Sealing or unsealing takes effect at once: `Reach` reads it at every query.
    ///
    /// Only what differs between `shown`, the space as the user saw it (nil: as it is), and `edited` is changed.
    /// Returns the space as saved.
    ///
    /// When the space's settings couldn't be read as the library opened, they are read first, and the change is
    /// made to them and not to the stand-in shown for them. While they still can't be read, this throws
    /// `DocumentStoreError.unavailable` and writes nothing. It does the same when they have the id of another
    /// stand-in, which opening the library again settles, unless only a backup says that id. Afterwards the space has
    /// the id in its file, or keeps its own when another space has that one.
    ///
    /// Settings that aren't the version the catalog last read or wrote are never written over: this throws
    /// `DocumentStoreError.changedOnDisk` until `open()` has read them. With nothing changed, as after a rename, they are
    /// neither read nor written.
    @discardableResult
    public func update(_ edited: Space, changedFrom shown: Space? = nil) async throws -> Space {
        await turns.begin()
        defer { turns.end() }
        let library = try editableLibrary()
        guard var entry = entries[edited.id] else { throw LibraryCatalogError.unknownSpace }
        guard !entry.space.isReadOnly else { throw LibraryCatalogError.readOnly }
        let shown = shown ?? entry.space
        // What was shown tells whether there is a change. A stand-in can't: it is sealed whatever its file says.
        guard Self.document(of: edited) != Self.document(of: shown) else { return entry.space }
        do {
            try await save(&entry, changedFrom: shown, to: edited)
        } catch {
            // The space keeps the id it has. Its settings may have been read for this, and say the id of the space it was
            // copied from. If the store went on with that one, the next try could bring back that space's safety copy.
            await entry.store.goOn(as: edited.id.rawValue)
            throw error
        }
        entries[edited.id] = nil
        entries[entry.space.id] = entry
        if entry.space.id != edited.id {
            writeKnownFolders(of: library.id)
        }
        return entry.space
    }

    /// Saves a space with what differs between `shown` and `edited`, after reading its settings if they weren't read when
    /// the library opened.
    private func save(_ entry: inout Entry, changedFrom shown: Space, to edited: Space) async throws {
        var onDisk = entry.document
        if entry.hasUnreadSettings {
            if let load = try await readSettings(of: entry) {
                onDisk = load.document
                try await take(load, into: &entry)
            }
            entry.hasUnreadSettings = false
        }
        let name = entry.space.name
        entry.space = entry.space.applying(changesFrom: shown, to: edited)
        let document = entry.document
        // A change of sealing is backed up at once, so a backup never holds an older seal than the space.
        try await entry.store.save(
            document, backingUpNewVersion: document.sealed != onDisk.sealed || document.id != onDisk.id)
        entry.space = Self.space(named: name, from: document, isReadOnly: false)
    }

    /// Renames a space's folder. The name is made safe first; a name already taken is refused. Links that
    /// name the space are the caller's to rewrite, in the same undo step.
    public func renameSpace(_ id: SpaceID, to name: String) async throws -> Space {
        await turns.begin()
        defer { turns.end() }
        let library = try editableLibrary()
        guard var entry = entries[id] else { throw LibraryCatalogError.unknownSpace }
        guard !entry.space.isReadOnly else { throw LibraryCatalogError.readOnly }
        let newName = NameSanitizer.sanitizedTitle(name)
        if newName == entry.space.name {
            return entry.space
        }
        // Changing only the letter case of a name is a rename of the same folder, not a clash.
        if NameSanitizer.key(newName) != NameSanitizer.key(entry.space.name) {
            try checkSpaceNameIsFree(newName)
        } else if NameSanitizer.isReservedAtLibraryRoot(newName) {
            throw LibraryCatalogError.reservedName(newName)
        }
        let oldFolder = root.appending(component: entry.space.name, directoryHint: .isDirectory)
        let newFolder = root.appending(component: newName, directoryHint: .isDirectory)
        guard PathContainment.isStrictlyInside(oldFolder, folder: root),
            PathContainment.isStrictlyInside(newFolder, folder: root)
        else { throw LibraryCatalogError.outsideLibrary }
        try fileSystem.moveItem(at: oldFolder, to: newFolder)
        entry.space.name = newName
        entries[id] = entry
        writeKnownFolders(of: library.id)
        // Last, because what only reads doesn't wait for this call, and has to find the folder under its new name.
        await entry.store.goOn(in: newFolder)
        return entry.space
    }

    /// Sets the order of the spaces in the sidebar. Spaces left out keep their place after the ones named.
    public func reorderSpaces(_ order: [SpaceID]) async throws {
        await turns.begin()
        defer { turns.end() }
        var library = try editableLibrary()
        var seen = Set<SpaceID>()
        var result: [SpaceID] = []
        for id in order + library.spaces where seen.insert(id).inserted {
            result.append(id)
        }
        library.spaces = result
        try await save(library)
    }

    /// Moves a space's whole folder to the Trash and returns where it went, when the file system says.
    /// Its place in the sidebar order is kept, so putting the folder back restores it where it was.
    public func trashSpace(_ id: SpaceID) async throws -> URL? {
        await turns.begin()
        defer { turns.end() }
        _ = try editableLibrary()
        guard let entry = entries[id] else { throw LibraryCatalogError.unknownSpace }
        let folder = root.appending(component: entry.space.name, directoryHint: .isDirectory)
        guard PathContainment.isStrictlyInside(folder, folder: root) else { throw LibraryCatalogError.outsideLibrary }
        let trashed = try fileSystem.trashItemReturningURL(at: folder)
        entries[id] = nil
        return trashed
    }

    /// Puts a space's folder back from the Trash: the undo of `trashSpace`. If its name is taken by now
    /// it gets a number. Open the library again afterwards to see it.
    public func restoreSpace(from trashed: URL, named name: String) async throws {
        await turns.begin()
        defer { turns.end() }
        _ = try editableLibrary()
        guard fileSystem.isDirectory(at: trashed) else { throw NoteStoreError.cannotPutBack(name) }
        let taken = Set(
            ((try? fileSystem.contentsOfDirectory(at: root)) ?? []).map { NameSanitizer.key($0.lastPathComponent) })
        // A space from Elenath 0.1 called "Calendar" comes back as "Calendar 2": the name is the calendar's now.
        let folderName = UniqueName.available(name) {
            taken.contains(NameSanitizer.key($0)) || NameSanitizer.isReservedAtLibraryRoot($0)
        }
        let folder = root.appending(component: folderName, directoryHint: .isDirectory)
        guard PathContainment.isStrictlyInside(folder, folder: root) else { throw LibraryCatalogError.outsideLibrary }
        try fileSystem.moveItem(at: trashed, to: folder)
    }

    // MARK: - Folders

    /// Whether nothing may be changed in a container: the library, or the space, was written by a newer
    /// Elenath. A space that doesn't exist is read-only too.
    public func isReadOnly(_ container: Container) -> Bool {
        if isReadOnly || library == nil {
            return true
        }
        switch container {
        case .inbox:
            return false
        case .space(let id):
            return entries[id]?.space.isReadOnly ?? true
        }
    }

    /// The folder of a space or of the Inbox.
    public func folderURL(of container: Container) throws -> URL {
        switch container {
        case .inbox:
            return LibraryLayout.inboxFolder(in: root)
        case .space(let id):
            guard let entry = entries[id] else { throw LibraryCatalogError.unknownSpace }
            return root.appending(component: entry.space.name, directoryHint: .isDirectory)
        }
    }

    /// The URL of an item in a container, checked to be inside the library with symbolic links resolved.
    public func url(for path: ItemPath, in container: Container, isDirectory: Bool) throws -> URL {
        let url = path.url(under: try folderURL(of: container), isDirectory: isDirectory)
        guard PathContainment.contains(url, in: root) else { throw LibraryCatalogError.outsideLibrary }
        return url
    }

    /// Creates the Inbox folder when it isn't there yet.
    public func ensureInbox() throws {
        _ = try editableLibrary()
        try fileSystem.createDirectory(at: LibraryLayout.inboxFolder(in: root))
    }

    /// What is directly inside `folder`: its subfolders, its notes and its other files. Hidden items,
    /// Elenath's own folders, attachments folders, board packages and symbolic links are left out. A
    /// folder that doesn't exist lists as empty.
    public func listing(of folder: ItemPath, in container: Container) throws -> FolderListing {
        let url = try url(for: folder, in: container, isDirectory: true)
        var listing = FolderListing(folders: [], notes: [], files: [])
        guard fileSystem.isDirectory(at: url) else { return listing }
        for item in try fileSystem.contentsOfDirectory(at: url) {
            let name = item.lastPathComponent
            guard !name.hasPrefix("."), let path = folder.appending(name), let info = fileSystem.info(at: item),
                !info.isSymbolicLink, !info.isSpecial
            else { continue }
            if info.isDirectory, !info.isPackage || NameSanitizer.isReservedInSpace(name) {
                if !NameSanitizer.isReservedInSpace(name) {
                    listing.folders.append(path)
                } else if NameSanitizer.key(name) == NameSanitizer.key(NameSanitizer.attachmentsFolderName) {
                    listing.attachmentsFolder = path
                }
            } else if !info.isDirectory, ItemPath.isNoteFileName(name) {
                listing.notes.append(NoteEntry(path: path, modified: info.modified, byteCount: info.byteCount))
            } else {
                listing.files.append(FileEntry(path: path, modified: info.modified, byteCount: info.byteCount))
            }
        }
        listing.folders.sort { Self.comesBefore($0.name, $1.name) }
        listing.notes.sort { Self.comesBefore($0.path.name, $1.path.name) }
        listing.files.sort { Self.comesBefore($0.path.name, $1.path.name) }
        return listing
    }

    /// Every file inside an attachments folder, in its subfolders too: they are files, never notes. A document
    /// package (a Keynote file, an RTFD) is one file. Hidden items, links, named pipes and devices are left out,
    /// and so is anything past `limit` files or 16 folders deep. A subfolder that can't be listed is skipped.
    public func attachmentFiles(
        in folder: ItemPath, of container: Container, limit: Int = 10_000
    ) throws
        -> [FileEntry]
    {
        var files: [FileEntry] = []
        var pending: [(path: ItemPath, depth: Int)] = [(folder, 0)]
        while let (current, depth) = pending.popLast(), files.count < limit {
            let url = try url(for: current, in: container, isDirectory: true)
            guard let info = fileSystem.info(at: url), info.isDirectory, !info.isSymbolicLink else { continue }
            let items: [URL]
            do {
                items = try fileSystem.contentsOfDirectory(at: url)
            } catch  where depth > 0 {
                continue
            }
            for item in items {
                let name = item.lastPathComponent
                guard !name.hasPrefix("."), name != "Icon\r", let path = current.appending(name),
                    let info = fileSystem.info(at: item), !info.isSymbolicLink, !info.isSpecial
                else { continue }
                if info.isDirectory, !info.isPackage {
                    if depth < 16 {
                        pending.append((path, depth + 1))
                    }
                } else if files.count < limit {
                    files.append(FileEntry(path: path, modified: info.modified, byteCount: info.byteCount))
                }
            }
        }
        return files.sorted { Self.comesBefore($0.path.description, $1.path.description) }
    }

    /// Whether `url` is the library folder or inside it, with symbolic links resolved.
    public nonisolated func contains(_ url: URL) -> Bool {
        PathContainment.contains(url, in: root)
    }

    // MARK: - Private

    private func editableLibrary() throws -> LibraryDocument {
        guard let library else { throw LibraryCatalogError.notOpen }
        guard !isReadOnly else { throw LibraryCatalogError.readOnly }
        return library
    }

    private func save(_ document: LibraryDocument) async throws {
        try await libraryStore.save(document)
        library = document
    }

    private func snapshot(recoveries: [RecoveryReport], sealedByDefault: [SpaceID]) -> LibrarySnapshot {
        let calendarKey = NameSanitizer.key(NameSanitizer.calendarFolderName)
        return LibrarySnapshot(
            id: library?.id ?? LibraryID(), spaces: orderedSpaces(), isReadOnly: isReadOnly, recoveries: recoveries,
            sealedByDefault: sealedByDefault, calendarSettings: calendarSettings(),
            spaceNamedCalendar: entries.values.first { NameSanitizer.key($0.space.name) == calendarKey }?.space.id)
    }

    /// The spaces listed in library.json first, in that order, then the rest by name.
    private func orderedSpaces() -> [Space] {
        var remaining = entries
        var result: [Space] = []
        for id in library?.spaces ?? [] {
            if let entry = remaining.removeValue(forKey: id) {
                result.append(entry.space)
            }
        }
        result.append(contentsOf: remaining.values.map(\.space).sorted { Self.comesBefore($0.name, $1.name) })
        return result
    }

    /// The names of the visible folders directly inside the library that are spaces, by name.
    private func spaceFolderNames() -> [String] {
        let contents = (try? fileSystem.contentsOfDirectory(at: root)) ?? []
        var names: [String] = []
        for item in contents {
            let name = item.lastPathComponent
            guard !NameSanitizer.isReservedAtLibraryRoot(name) || isSpaceNamedCalendar(item),
                !NameSanitizer.isReservedInSpace(name),
                let info = fileSystem.info(at: item), info.isDirectory, !info.isSymbolicLink
            else { continue }
            names.append(name)
        }
        return names.sorted(by: Self.comesBefore)
    }

    /// Whether `folder` is a space made by Elenath 0.1 under the name the calendar needs now: called
    /// "Calendar", with a `.space` folder and no `.ithil`. It stays a space so nothing in it disappears
    /// from the sidebar; the app asks the user to rename it.
    private func isSpaceNamedCalendar(_ folder: URL) -> Bool {
        NameSanitizer.key(folder.lastPathComponent) == NameSanitizer.key(NameSanitizer.calendarFolderName)
            && fileSystem.info(at: LibraryLayout.spaceMetadataFolder(in: folder)) != nil
            && fileSystem.info(
                at: folder.appending(component: LibraryLayout.calendarMetadataFolderName, directoryHint: .isDirectory))
                == nil
    }

    private struct LoadedSpace {
        var entry: Entry
        var recovery: RecoveryReport?
        var sealedByDefault: Bool
    }

    private func loadSpace(folderName: String, knownID: SpaceID?, libraryID: LibraryID) async -> LoadedSpace {
        let folder = root.appending(component: folderName, directoryHint: .isDirectory)
        let store = makeSpaceStore(folder: folder, knownID: knownID, libraryID: libraryID)
        do {
            let load = try await loadSettings(from: store)
            let space = Self.space(named: folderName, from: load.document, isReadOnly: isReadOnly)
            return LoadedSpace(
                entry: Entry(
                    space: space, unknownKeys: load.document.unknownKeys, store: store,
                    hasGuessedID: load.recovery?.hasGuessedID ?? false),
                recovery: load.recovery, sealedByDefault: load.recovery?.wasChanged ?? false)
        } catch DocumentStoreError.missing where knownID == nil {
            // A folder Elenath has never seen: it becomes a space that mixes, like any new space.
            let document = SpaceDocument()
            if !isReadOnly {
                do {
                    try await store.create(document)
                } catch {
                    log.error("Could not write a new space.json", private: String(describing: error))
                }
            }
            let space = Self.space(named: folderName, from: document, isReadOnly: isReadOnly)
            return LoadedSpace(entry: Entry(space: space, store: store), recovery: nil, sealedByDefault: false)
        } catch DocumentStoreError.newerSchema {
            // Shown as far as this version understands it. If even that fails, it stays sealed.
            let file = LibraryLayout.spaceMetadataFolder(in: folder).appending(
                component: LibraryLayout.spaceFileName, directoryHint: .notDirectory)
            if let data = try? fileSystem.readData(at: file), DocumentCodec.isSafeToParse(data),
                let document = try? JSONDecoder().decode(SpaceDocument.self, from: data)
            {
                let space = Self.space(named: folderName, from: document, isReadOnly: true)
                return LoadedSpace(entry: Entry(space: space, store: store), recovery: nil, sealedByDefault: false)
            }
            return sealedSpace(folderName: folderName, id: knownID, store: store, isReadOnly: true)
        } catch DocumentStoreError.unavailable(let detail) {
            return unreadSpace(folderName: folderName, id: knownID, store: store, detail: detail)
        } catch {
            // Missing for a space Elenath knows, or damaged with nothing to restore from.
            log.error("A space.json could not be read or restored", private: String(describing: error))
            return sealedSpace(folderName: folderName, id: knownID, store: store, isReadOnly: isReadOnly)
        }
    }

    /// A space's settings as its file has them. A backup can be older than the last change of sealing, so a space
    /// restored from one is sealed, on the disk too, until the user decides. Its safety copy is the newest state, but
    /// when the folder isn't on record that copy can be another space's, and seals the space as well.
    private func loadSettings(from store: DocumentStore<SpaceDocument>) async throws -> DocumentLoad<SpaceDocument> {
        try await store.load(restoring: { $0.sealed = true })
    }

    /// The settings of a space whose space.json couldn't be read when the library opened. Nil when there are none
    /// to keep: they are gone, or damaged with nothing to restore. Throws while they still can't be read.
    private func readSettings(of entry: Entry) async throws -> DocumentLoad<SpaceDocument>? {
        do {
            let load = try await loadSettings(from: entry.store)
            if let recovery = load.recovery {
                unreportedRecoveries.append(recovery)
            }
            return load
        } catch DocumentStoreError.missing, DocumentStoreError.unreadable {
            return nil
        } catch DocumentStoreError.newerSchema {
            throw LibraryCatalogError.readOnly
        }
    }

    /// Puts the settings read late in the stand-in's place. Throws `unavailable` when their id is that of another
    /// stand-in, which has it by its folder's name only: `open()` settles which folder an id belongs to. A guessed id
    /// (`RecoveryReport.hasGuessedID`) is the other one's without that.
    private func take(_ load: DocumentLoad<SpaceDocument>, into entry: inout Entry) async throws {
        var space = Self.space(named: entry.space.name, from: load.document, isReadOnly: false)
        if let other = entries[space.id], other.space.name != space.name {
            guard !other.hasUnreadSettings || load.recovery?.hasGuessedID == true else {
                throw DocumentStoreError.unavailable("another space that wasn't read stands in under its id")
            }
            // Another folder with the same id is the space this one was copied from in Finder. The safety copy under
            // that id is the other's too, so the store must not know this one by it.
            space.id = entry.space.id
            await entry.store.goOn(as: space.id.rawValue)
        }
        entry.space = space
        entry.unknownKeys = load.document.unknownKeys
    }

    /// A space whose id is another's: a new id, the same settings, written to its space.json unless the library is
    /// read-only or the space is a stand-in for settings that weren't read.
    private func giveNewIdentity(to entry: Entry) async -> Entry {
        var copy = entry
        copy.space.id = SpaceID()
        copy.hasGuessedID = false
        await copy.store.goOn(as: copy.space.id.rawValue)
        if !isReadOnly, !copy.space.isReadOnly, !copy.hasUnreadSettings {
            do {
                try await copy.store.save(copy.document, backingUpNewVersion: true)
            } catch {
                log.error("Could not give a copied space its own id", private: String(describing: error))
            }
        }
        return copy
    }

    /// A sealed stand-in for a space whose settings weren't read.
    private func sealedSpace(
        folderName: String, id: SpaceID?, store: DocumentStore<SpaceDocument>, isReadOnly: Bool
    ) -> LoadedSpace {
        let space = Space(id: id ?? SpaceID(), name: folderName, isSealed: true, isReadOnly: isReadOnly)
        return LoadedSpace(
            entry: Entry(space: space, store: store, hasUnreadSettings: true), recovery: nil, sealedByDefault: true)
    }

    /// A sealed stand-in for a space whose space.json can't be read just now. The file is left alone.
    private func unreadSpace(
        folderName: String, id: SpaceID?, store: DocumentStore<SpaceDocument>, detail: String
    ) -> LoadedSpace {
        log.error("A space.json can't be read just now", private: detail)
        return sealedSpace(folderName: folderName, id: id, store: store, isReadOnly: isReadOnly)
    }

    private func makeSpaceStore(folder: URL, knownID: SpaceID?, libraryID: LibraryID) -> DocumentStore<SpaceDocument> {
        DocumentStore(
            owner: folder, metadataFolderName: LibraryLayout.spaceMetadataFolderName,
            safetyDirectory: spaceSafetyDirectory(of: libraryID), knownDocumentID: knownID?.rawValue,
            fileSystem: fileSystem, timeSource: timeSource, backupInterval: backupInterval, maxBackups: maxBackups)
    }

    private static func space(named name: String, from document: SpaceDocument, isReadOnly: Bool) -> Space {
        Space(
            id: document.id, name: name, color: document.color, symbol: document.symbol, isSealed: document.sealed,
            description: document.description, keywords: document.keywords, isReadOnly: isReadOnly)
    }

    /// The space's settings as a space.json holds them.
    private static func document(of space: Space) -> SpaceDocument {
        SpaceDocument(
            id: space.id, color: space.color, symbol: space.symbol, sealed: space.isSealed,
            description: space.description, keywords: space.keywords)
    }

    /// `name` made safe, or an error when it is reserved or taken.
    private func freeSpaceName(_ name: String) throws -> String {
        let folderName = NameSanitizer.sanitizedTitle(name)
        try checkSpaceNameIsFree(folderName)
        return folderName
    }

    private func checkSpaceNameIsFree(_ name: String) throws {
        if NameSanitizer.isReservedAtLibraryRoot(name) || NameSanitizer.isReservedInSpace(name) {
            throw LibraryCatalogError.reservedName(name)
        }
        let key = NameSanitizer.key(name)
        let existing = (try? fileSystem.contentsOfDirectory(at: root)) ?? []
        if existing.contains(where: { NameSanitizer.key($0.lastPathComponent) == key }) {
            throw LibraryCatalogError.nameTaken(name)
        }
    }

    /// Names in the order the sidebar shows them: without regard to case, numbers by value.
    private static func comesBefore(_ first: String, _ second: String) -> Bool {
        let result = first.compare(second, options: [.caseInsensitive, .numeric, .diacriticInsensitive])
        if result != .orderedSame {
            return result == .orderedAscending
        }
        return first < second
    }

    // MARK: - Which folder was which space

    /// Safety copies of this library's space.json files, and the record of which folder is which space.
    private func spaceSafetyDirectory(of libraryID: LibraryID) -> URL {
        LibraryLayout.safetyDirectory(of: libraryID, in: safetyDirectory)
    }

    private func knownFoldersFile(of libraryID: LibraryID) -> URL {
        spaceSafetyDirectory(of: libraryID).appending(component: "folders.json", directoryHint: .notDirectory)
    }

    /// Which space each folder name was the last time the library was open here, by name key. With it, a
    /// space whose `.space` folder vanished is recognized instead of being taken for a new folder.
    private func readKnownFolders(of libraryID: LibraryID) -> [String: SpaceID] {
        guard let data = try? fileSystem.readData(at: knownFoldersFile(of: libraryID)),
            DocumentCodec.isSafeToParse(data),
            let stored = try? JSONDecoder().decode([String: SpaceID].self, from: data)
        else { return [:] }
        return stored
    }

    private func writeKnownFolders(of libraryID: LibraryID) {
        var folders: [String: SpaceID] = [:]
        for entry in entries.values {
            folders[NameSanitizer.key(entry.space.name)] = entry.space.id
        }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(folders)
            try fileSystem.createDirectory(at: spaceSafetyDirectory(of: libraryID))
            try fileSystem.writeAtomically(data, to: knownFoldersFile(of: libraryID))
        } catch {
            log.error("Could not record the spaces' folders", private: String(describing: error))
        }
    }
}
