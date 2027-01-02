import Foundation

/// Why a document couldn't be loaded or saved.
public enum DocumentStoreError: Error, Equatable, Sendable {
    /// Nothing to load and nothing to recover from (or the folder it belongs to is missing).
    case missing
    /// The file was written by a newer Elenath. It is opened read-only and never overwritten.
    case newerSchema(found: Int, supported: Int)
    /// The file is damaged and no backup or safety copy could be loaded. The text is a technical
    /// detail for logs, not for display.
    case unreadable(String)
    /// The file is there, or may be, and couldn't be read just now: a disk error, no permission, a file iCloud
    /// can't deliver. What it holds isn't known, so nothing was recovered, set aside or written, and trying
    /// again can work. The same for the safety copy that would replace a missing or damaged file. The text is a
    /// technical detail for logs, not for display.
    case unavailable(String)
    /// `save(_:)`: the file isn't the version the store last read or wrote, so nobody has read what saving would
    /// replace. Nothing was written. A `load()` that works brings the file's version.
    /// `LibraryCatalog.saveCalendarSettings(_:changedFrom:)` also throws it for damage that nobody has settled.
    case changedOnDisk
    /// `save(_:)`: the file is from a newer Elenath. Nothing was written.
    case readOnly
}

/// How a damaged or missing file was recovered, so the app can tell the user.
public struct RecoveryReport: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        /// A file in `.elenath/backups/`.
        case backup(URL)
        /// The safety copy in Application Support.
        case safetyCopy(URL)

        public var url: URL {
            switch self {
            case .backup(let url), .safetyCopy(let url): return url
            }
        }
    }

    public var source: Source
    /// When the recovered copy was saved, if it says.
    public var recoveredSavedAt: Date?
    /// Where the damaged file was set aside; nil when it was missing.
    public var damagedFileMovedTo: URL?
    /// Whether the document isn't the copy as it was: `DocumentStore.load(restoring:)` changed it.
    public var wasChanged: Bool
    /// Whether the document's id isn't the one the store knew, so that only a backup says it. A folder copied in Finder
    /// has the backups of its original, so the id can be another document's.
    public var hasGuessedID: Bool

    public init(
        source: Source, recoveredSavedAt: Date?, damagedFileMovedTo: URL?, wasChanged: Bool = false,
        hasGuessedID: Bool = false
    ) {
        self.source = source
        self.recoveredSavedAt = recoveredSavedAt
        self.damagedFileMovedTo = damagedFileMovedTo
        self.wasChanged = wasChanged
        self.hasGuessedID = hasGuessedID
    }
}

/// The result of `DocumentStore.load(restoring:)`.
public struct DocumentLoad<Document: VersionedDocument>: Hashable, Sendable {
    public var document: Document
    /// Set when the file was missing or damaged and the document came from a backup or safety copy.
    public var recovery: RecoveryReport?
    /// Whether the file held another version than the one the store last read or wrote. Also true when the store knew
    /// none, and for a document that was restored.
    public var isNewVersion: Bool

    public init(document: Document, recovery: RecoveryReport?, isNewVersion: Bool) {
        self.document = document
        self.recovery = recovery
        self.isNewVersion = isNewVersion
    }
}

/// Loads and saves one of Elenath's JSON documents (library.json or space.json), with rolling backups, a
/// safety copy outside the folder and recovery from either.
///
/// ```
/// <owner>/<metadata folder>/library.json
/// <owner>/<metadata folder>/backups/library-yyyyMMdd-HHmmss.json   (UTC; "-2", "-3"… within one second)
/// <owner>/<metadata folder>/library.corrupt-yyyyMMdd-HHmmss.json   (a damaged file, set aside, never deleted)
/// <safetyDirectory>/<document id>.json
/// ```
///
/// All disk work happens on the actor, never on the caller's thread. Call `load()` or `create(_:)`
/// before `save(_:)`. Nothing is written outside `owner` except the safety copy, and nothing is written at
/// all if `owner` is missing (a moved folder or an unplugged drive).
///
/// The file can become another one at any time (a sync, another app, a restored copy), and nobody may have said so yet.
/// So the store knows which version of it it last read or wrote, and a save looks at the file first, always: it only
/// takes the place of that version. A store that has read and written nothing goes over nothing.
///
/// Damage is bytes that were read and don't decode, or something else in the file's place: a link, a folder, a
/// pipe. A file is only missing when its folder was listed without it. When the disk can't say what is there,
/// everything throws `unavailable` and changes nothing.
public actor DocumentStore<Document: VersionedDocument> {
    /// The folder the document belongs to: the library folder, or a space's folder.
    public private(set) var owner: URL

    private let metadataFolderName: String
    private let safetyDirectory: URL
    private var knownDocumentID: UUID?
    private let fileSystem: any FileSystem
    private let timeSource: any TimeSource
    private let backupInterval: TimeInterval
    private let maxBackups: Int

    private let log = CoreLog(category: "DocumentStore")

    private var metadataFolder: URL {
        owner.appending(component: metadataFolderName, directoryHint: .isDirectory)
    }
    private var file: URL {
        metadataFolder.appending(component: Document.fileName, directoryHint: .notDirectory)
    }
    private var backupsFolder: URL {
        metadataFolder.appending(component: LibraryLayout.backupsFolderName, directoryHint: .isDirectory)
    }

    /// Set when the file was written by a newer Elenath, until the next `load()`.
    private var isReadOnly = false
    /// The version of the file that the store knows: the hash of the bytes it last read or wrote there. Nil until then.
    private var knownVersion: UInt64?
    /// What the store has tried to write there since. A write that threw can have got there all the same, and then the
    /// file is no one else's version.
    private var attemptedVersions: Set<UInt64> = []
    /// The log says once that the file can't be read, however often someone tries, until the store knows the file again.
    private var hasLoggedUnavailable = false
    /// The schema of the file last loaded; an older one forces a backup before the first save rewrites it.
    private var loadedSchemaVersion = Document.currentSchemaVersion

    /// - Parameters:
    ///   - owner: The folder the document belongs to. It must exist; it is never created.
    ///   - metadataFolderName: The hidden folder inside `owner` that holds the file and its backups.
    ///   - safetyDirectory: Where safety copies live, e.g. Application Support/Elenath/SafetyCopies.
    ///   - knownDocumentID: The ID of the document last opened from this folder, used to find its safety
    ///     copy when the file is damaged. nil uses the ID found in the newest backup.
    ///   - backupInterval: The minimum time between backups.
    ///   - maxBackups: How many backups to keep; 0 turns backups off.
    public init(
        owner: URL,
        metadataFolderName: String,
        safetyDirectory: URL,
        knownDocumentID: UUID?,
        fileSystem: any FileSystem,
        timeSource: any TimeSource,
        backupInterval: TimeInterval,
        maxBackups: Int
    ) {
        self.owner = owner
        self.metadataFolderName = metadataFolderName
        self.safetyDirectory = safetyDirectory
        self.knownDocumentID = knownDocumentID
        self.fileSystem = fileSystem
        self.timeSource = timeSource
        self.backupInterval = backupInterval
        self.maxBackups = maxBackups
    }

    // MARK: - Loading

    /// Reads the file, migrating an older schema in memory.
    ///
    /// If it is missing or damaged, the newest backup or safety copy that decodes (by `savedAt`) is
    /// used: the damaged file is set aside beside it (`library.corrupt-….json`), the recovered document is
    /// written back as the file, and the result carries a `RecoveryReport`.
    ///
    /// A backup can be older than the last save, the safety copy is the newest state. `change` is applied to a document
    /// from a backup before it is written, so that the file never holds what must not come back, even when nothing
    /// else can be written afterwards. A changed document goes to the safety copy too, like a save.
    ///
    /// A folder copied in Finder has the backups of its original. So an id that the store didn't know, and that only the
    /// newest backup says, is a guess (`RecoveryReport.hasGuessedID`). It can be another document's, and so can the
    /// safety copy under it: what comes from that copy is changed too, and nothing is written over it. Whoever makes sure
    /// of the id calls `writeSafetyCopy(of:)`.
    ///
    /// Throws `missing` when there's nothing to load (or `owner` is missing), `unreadable` when
    /// the file is damaged and nothing could be recovered (it is then left untouched), `newerSchema` for a
    /// file from a newer Elenath, after which the store is read-only, and `unavailable` when the file, or
    /// whether there is one, can't be read just now. The same when a missing or damaged file would be replaced and the
    /// safety copy, which can be newer than every backup, can't be read. Nothing is recovered or written then.
    public func load(
        restoring change: @Sendable (inout Document) -> Void = { _ in }
    ) throws -> DocumentLoad<Document> {
        isReadOnly = false
        try requireContainedFolders()
        guard fileSystem.isDirectory(at: owner) else {
            log.error("The folder is missing")
            throw DocumentStoreError.missing
        }

        let fileExists = try isFileThere()
        var damage: DocumentStoreError?
        if fileExists {
            do {
                let data = try readFile()
                let decoded = try DocumentCodec.decode(Document.self, from: data)
                let isNewVersion = !isKnown(data)
                adopt(decoded.document.documentID, schemaVersion: decoded.schemaVersion, version: data)
                return DocumentLoad(document: decoded.document, recovery: nil, isNewVersion: isNewVersion)
            } catch let error as DocumentStoreError {
                if case .unavailable = error {
                    throw error
                }
                if case .newerSchema = error {
                    isReadOnly = true
                    log.notice("The file is from a newer Elenath; opening read-only")
                    throw error
                }
                damage = error
            } catch {
                damage = .unreadable("the file could not be decoded: \(error.localizedDescription)")
            }
            log.error("The file is damaged; looking for a backup")
        }

        guard let winner = try recoveryCandidates().first else {
            log.error("No backup or safety copy could be loaded")
            throw damage ?? DocumentStoreError.missing
        }
        var restored = winner.decoded
        var data = winner.data
        let hasGuessedID = restored.document.documentID != knownDocumentID
        // With a guessed id the safety copy was found by a backup's, and can be another document's.
        if !winner.isSafetyCopy || hasGuessedID {
            change(&restored.document)
        }
        let wasChanged = restored.document != winner.decoded.document
        if wasChanged {
            // Before the damaged file is set aside: if this throws, nothing on the disk has changed.
            data = try DocumentCodec.encode(restored.document, savedAt: timeSource.now)
            restored.schemaVersion = Document.currentSchemaVersion
        }

        var damagedFileMovedTo: URL?
        if fileExists {
            do {
                damagedFileMovedTo = try setDamagedEventsFileAside()
            } catch {
                throw DocumentStoreError.unreadable("the file is damaged and could not be set aside")
            }
        }

        var knownID = knownDocumentID
        do {
            try fileSystem.createDirectory(at: metadataFolder)
            try fileSystem.writeAtomically(data, to: file)
            knownID = restored.document.documentID
            if wasChanged, !hasGuessedID {
                writeSafetyCopy(data, documentID: restored.document.documentID)
            }
        } catch {
            // The document is still returned; the next save writes the file again.
            log.error("Could not write the recovered file", private: String(describing: error))
        }

        // Also when the write failed: then the file is still missing, or it is this version all the same. The id is only
        // taken over with the file, or the next load would take a guess for the document's own.
        adopt(knownID, schemaVersion: restored.schemaVersion, version: data)
        if winner.isSafetyCopy {
            log.notice("Recovered from the safety copy")
        } else {
            log.notice("Recovered from a backup")
        }
        let report = RecoveryReport(
            source: winner.source, recoveredSavedAt: winner.decoded.savedAt, damagedFileMovedTo: damagedFileMovedTo,
            wasChanged: wasChanged, hasGuessedID: hasGuessedID)
        return DocumentLoad(document: restored.document, recovery: report, isNewVersion: true)
    }

    // MARK: - Writing

    /// Writes a brand-new document. Refuses (throws) if `owner` is missing, the file already exists or, with
    /// `unavailable`, that can't be told just now, so an existing document is never replaced by an empty one.
    public func create(_ document: Document) throws {
        try requireContainedFolders()
        guard fileSystem.isDirectory(at: owner) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSURLErrorKey: owner])
        }
        guard try !isFileThere() else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: file])
        }
        let data = try DocumentCodec.encode(document, savedAt: timeSource.now)
        try fileSystem.createDirectory(at: metadataFolder)
        try write(data)
        adopt(document.documentID, schemaVersion: Document.currentSchemaVersion, version: data)
        writeSafetyCopy(data, documentID: document.documentID)
    }

    /// Saves the document, unless the file changed and nobody has read it.
    ///
    /// Looks at the file first. When it is the version the store last read or wrote, or missing for certain, the
    /// document is saved. A damaged one is set aside like in `load()`, and then the document is saved. Otherwise
    /// nothing is changed, and this throws:
    /// - `changedOnDisk` when the file is another version. A `load()` that works makes that the one the store knows;
    /// - `readOnly` when it is from a newer Elenath, and so does every later save until the next `load()`;
    /// - `unavailable` when it can't be read just now. The next save looks again.
    ///
    /// If no backup was made within the last `backupInterval`, the current file is first copied
    /// into `backups/` and the oldest backups beyond `maxBackups` are removed. Then the file is
    /// written atomically (a failure leaves the previous file intact and is thrown), and the same bytes
    /// go to the safety copy (a failure there is only logged).
    public func save(_ document: Document) throws {
        try save(document, backingUpNewVersion: false)
    }

    /// Saves the document like `save(_:)`. With `backingUpNewVersion`, the new file is also copied into
    /// `backups/` at once, whatever the interval: for a change that must survive the loss of the file
    /// even on a Mac without the safety copy (sealing a space).
    public func save(_ document: Document, backingUpNewVersion: Bool) throws {
        try requireContainedFolders()
        guard !isReadOnly else { throw DocumentStoreError.readOnly }
        guard fileSystem.isDirectory(at: owner) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSURLErrorKey: owner])
        }
        let now = timeSource.now
        // Before the look, because a version that comes between that and the write is replaced unseen.
        let data = try DocumentCodec.encode(document, savedAt: now)
        try lookBeforeSaving()
        try fileSystem.createDirectory(at: metadataFolder)
        backUpEventsFileIfDue(now: now)
        try write(data)
        adopt(document.documentID, schemaVersion: Document.currentSchemaVersion, version: data)
        writeSafetyCopy(data, documentID: document.documentID)
        if backingUpNewVersion {
            writeBackup(now: now)
        }
    }

    /// Writes only the safety copy, for a document that `load(restoring:)` changed under an id that wasn't known, once
    /// it is certain that the id is its own. The copy there can be as old as the backup that the document came from. A
    /// failure is only logged.
    public func writeSafetyCopy(of document: Document) {
        do {
            let data = try DocumentCodec.encode(document, savedAt: timeSource.now)
            writeSafetyCopy(data, documentID: document.documentID)
        } catch {
            log.error("Could not encode the safety copy", private: String(describing: error))
        }
    }

    // MARK: - Going on with the same file

    /// Goes on in `folder`, which is the owner under a new name or the place it is about to move to. The file goes with
    /// it, so everything the store knows about the file still holds.
    public func goOn(in folder: URL) {
        owner = folder
    }

    /// Goes on with the document under an id of its own, which the next save writes. The rest of what the store knows
    /// still holds. The safety copy is looked for under the new id: the one under the old id is another document's.
    public func goOn(as documentID: UUID) {
        knownDocumentID = documentID
    }

    // MARK: - Helpers

    /// The store knows the file, so a save may take its place. `version` is what was read from it or written there.
    private func adopt(_ documentID: UUID?, schemaVersion: Int, version: Data) {
        knownDocumentID = documentID
        loadedSchemaVersion = schemaVersion
        knownVersion = ContentHash.of(version)
        attemptedVersions = []
        isReadOnly = false
        hasLoggedUnavailable = false
    }

    /// Whether these bytes, read from the file, are a version the store knows and not someone else's.
    private func isKnown(_ data: Data) -> Bool {
        let version = ContentHash.of(data)
        return version == knownVersion || attemptedVersions.contains(version)
    }

    /// Writes the file. Whoever calls this adopts the version when that worked. When it threw, the store still knows
    /// what the file can have become.
    private func write(_ data: Data) throws {
        attemptedVersions.insert(ContentHash.of(data))
        try fileSystem.writeAtomically(data, to: file)
    }

    private func logUnavailable(_ message: StaticString, _ error: any Error) {
        guard !hasLoggedUnavailable else { return }
        hasLoggedUnavailable = true
        log.error(message, private: String(describing: error))
    }

    /// Moves the damaged file aside as `<corrupt prefix>yyyyMMdd-HHmmss.json` and returns where it
    /// went. Throws the disk's own error if it can't be moved, so it is never overwritten.
    private func setDamagedEventsFileAside() throws -> URL {
        let destination = uniqueTimestampedFile(
            in: metadataFolder, prefix: Document.corruptPrefix, date: timeSource.now)
        do {
            try fileSystem.moveItem(at: file, to: destination)
        } catch {
            log.error("Could not set the damaged file aside", private: String(describing: error))
            throw error
        }
        return destination
    }

    /// Whether the file is there (`FileSystem.isThere(_:inside:)`): a file that merely can't be looked at would
    /// otherwise be replaced by an older copy or a new one. Throws `unavailable` when the disk can't say.
    private func isFileThere() throws -> Bool {
        do {
            return try fileSystem.isThere(file, inside: owner)
        } catch {
            logUnavailable("Can't tell whether the file is there; leaving it alone", error)
            throw DocumentStoreError.unavailable("its folder could not be listed: \(error.localizedDescription)")
        }
    }

    /// The file's bytes. Throws `unreadable` when what is in its place isn't a file, which is damage: a link is never
    /// followed. Throws `unavailable` when a file can't be read: what it holds isn't known then, so it must not be
    /// taken for a damaged one.
    private func readFile() throws -> Data {
        guard !isSomethingElse(at: file) else {
            throw DocumentStoreError.unreadable("what is in the file's place isn't a file")
        }
        do {
            return try fileSystem.readData(at: file)
        } catch {
            logUnavailable("The file can't be read just now; leaving it alone", error)
            throw DocumentStoreError.unavailable("the file could not be read: \(error.localizedDescription)")
        }
    }

    /// Whether something that certainly holds no settings is at `url`: a link (which is never followed), a folder or a
    /// pipe.
    private func isSomethingElse(at url: URL) -> Bool {
        guard let info = fileSystem.info(at: url) else { return false }
        return info.isDirectory || info.isSymbolicLink || info.isSpecial
    }

    /// Looks at the file that a save would replace. Throws when it is from a newer Elenath (the store is read-only
    /// then), when it can't be read just now, and when it isn't a version the store knows. Sets a damaged one aside
    /// instead of overwriting it.
    private func lookBeforeSaving() throws {
        guard try isFileThere() else { return }
        do {
            let data = try readFile()
            guard !isKnown(data) else { return }
            _ = try DocumentCodec.decode(Document.self, from: data)
        } catch let error as DocumentStoreError {
            if case .unavailable = error {
                throw error
            }
            if case .newerSchema = error {
                isReadOnly = true
                log.notice("The file is from a newer Elenath; not saving over it")
                throw DocumentStoreError.readOnly
            }
            _ = try setDamagedEventsFileAside()
            return
        } catch {
            _ = try setDamagedEventsFileAside()
            return
        }
        // Thrown out here, because the file is good: in the `do` it would be set aside as damaged.
        log.notice("The file changed and nobody has read it; not saving over it")
        throw DocumentStoreError.changedOnDisk
    }

    private func safetyCopyFile(for documentID: UUID) -> URL {
        safetyDirectory.appending(component: "\(documentID.uuidString).json", directoryHint: .notDirectory)
    }

    private func writeSafetyCopy(_ data: Data, documentID: UUID) {
        do {
            try fileSystem.createDirectory(at: safetyDirectory)
            try fileSystem.writeAtomically(data, to: safetyCopyFile(for: documentID))
        } catch {
            log.error("Could not write the safety copy", private: String(describing: error))
        }
    }

    /// Copies the file into `backups/` unless a backup was made within `backupInterval` of now
    /// (in either direction, so a clock set back doesn't stop backups), then prunes. Failures are
    /// logged: a missing backup must not stop the user's change from being saved.
    private func backUpEventsFileIfDue(now: Date) {
        guard maxBackups > 0, fileSystem.fileExists(at: file) else { return }
        let afterMigration = loadedSchemaVersion < Document.currentSchemaVersion
        let existing = backupFiles()
        let hasRecentBackup = existing.contains { abs(now.timeIntervalSince($0.date)) < backupInterval }
        guard afterMigration || !hasRecentBackup else { return }
        writeBackup(now: now)
    }

    /// Copies the file into `backups/` now, then prunes.
    private func writeBackup(now: Date) {
        guard maxBackups > 0, fileSystem.fileExists(at: file) else { return }
        let existing = backupFiles()
        // Within one second, number past every backup already there (even after older ones were pruned),
        // so the new backup always sorts newest and pruning never removes it.
        let stamp = DocumentStoreTimestamp.string(from: now)
        var highestCounter = 0
        for backup in existing where backup.stamp == stamp {
            highestCounter = max(highestCounter, backup.counter)
        }
        do {
            try fileSystem.createDirectory(at: backupsFolder)
            let destination = uniqueTimestampedFile(
                in: backupsFolder, prefix: Document.backupPrefix, date: now, firstCounter: highestCounter + 1)
            try fileSystem.copyItem(at: file, to: destination)
        } catch {
            log.error("Could not back up the file", private: String(describing: error))
            return
        }
        pruneBackups()
    }

    /// The settings folder and its backups must be real folders inside `owner`. A `.space` or `.elenath`
    /// that is a link (to anywhere) is refused: reading through it could load someone else's settings,
    /// and writing or pruning backups through it would touch files outside the library.
    private func requireContainedFolders() throws {
        for folder in [metadataFolder, backupsFolder] {
            if let info = fileSystem.info(at: folder), info.isSymbolicLink || !info.isDirectory {
                throw DocumentStoreError.unreadable("\(folder.lastPathComponent) isn't a folder")
            }
        }
        if fileSystem.info(at: metadataFolder) != nil,
            !PathContainment.isStrictlyInside(metadataFolder, folder: owner)
        {
            throw DocumentStoreError.unreadable("\(metadataFolder.lastPathComponent) leads outside its folder")
        }
    }

    /// Keeps the newest `maxBackups` backups, by the timestamp (and counter) in their names.
    private func pruneBackups() {
        let backups = backupFiles()
        guard backups.count > maxBackups else { return }
        for backup in backups.prefix(backups.count - maxBackups) {
            do {
                try fileSystem.removeItem(at: backup.url)
            } catch {
                log.error("Could not remove an old backup", private: String(describing: error))
            }
        }
    }

    /// Elenath's backups in `backups/`, oldest first. Other files there are ignored and never touched.
    private func backupFiles() -> [DocumentStoreBackupFile] {
        guard let contents = try? fileSystem.contentsOfDirectory(at: backupsFolder) else { return [] }
        var backups: [DocumentStoreBackupFile] = []
        for item in contents {
            let name = item.lastPathComponent
            if let backup = DocumentStoreBackupFile(name: name, in: backupsFolder, prefix: Document.backupPrefix) {
                backups.append(backup)
            }
        }
        return backups.sorted { ($0.stamp, $0.counter) < ($1.stamp, $1.counter) }
    }

    /// `<prefix>yyyyMMdd-HHmmss.json` for `date` (UTC), with "-2", "-3"… added if that name is taken.
    /// `firstCounter` skips numbers that must not be reused (1 is the plain name).
    private func uniqueTimestampedFile(in folder: URL, prefix: String, date: Date, firstCounter: Int = 1) -> URL {
        let stamp = DocumentStoreTimestamp.string(from: date)
        var counter = max(firstCounter, 1)
        var url = Self.timestampedFile(in: folder, prefix: prefix, stamp: stamp, counter: counter)
        while fileSystem.fileExists(at: url) {
            counter += 1
            url = Self.timestampedFile(in: folder, prefix: prefix, stamp: stamp, counter: counter)
        }
        return url
    }

    private static func timestampedFile(in folder: URL, prefix: String, stamp: String, counter: Int) -> URL {
        let name = counter == 1 ? "\(prefix)\(stamp).json" : "\(prefix)\(stamp)-\(counter).json"
        return folder.appending(component: name, directoryHint: .notDirectory)
    }

    /// Every backup and the safety copy that decodes, newest `savedAt` first. The safety copy is the one
    /// for `knownDocumentID`, or else for the document ID in the newest backup. Throws `unavailable` when it can't be
    /// read just now.
    private func recoveryCandidates() throws -> [DocumentStoreCandidate<Document>] {
        var backups: [DocumentStoreCandidate<Document>] = []
        for backup in backupFiles().reversed() {
            if let candidate = try recoveryCandidate(at: backup.url, isSafetyCopy: false, order: backups.count) {
                backups.append(candidate)
            }
        }
        backups = DocumentStoreCandidate.newestFirst(backups)

        var candidates = backups
        if let documentID = knownDocumentID ?? backups.first?.decoded.document.documentID {
            let safetyCopy = safetyCopyFile(for: documentID)
            if let candidate = try recoveryCandidate(at: safetyCopy, isSafetyCopy: true, order: candidates.count) {
                candidates.append(candidate)
            }
        }
        return DocumentStoreCandidate.newestFirst(candidates)
    }

    /// A copy that isn't there or makes no sense is nil, and so is a backup that can't be read. A safety copy that is
    /// there, or may be, and can't be read throws `unavailable`: every backup may be older, so none takes its place.
    private func recoveryCandidate(
        at url: URL, isSafetyCopy: Bool, order: Int
    ) throws -> DocumentStoreCandidate<Document>? {
        let data: Data
        do {
            // Asked from the root of the disk: the folder of safety copies may not be there yet.
            let root = URL(filePath: "/", directoryHint: .isDirectory)
            guard try fileSystem.isThere(url, inside: root), !isSomethingElse(at: url) else { return nil }
            data = try fileSystem.readData(at: url)
        } catch {
            guard isSafetyCopy else {
                logSkippedCopy(at: url, error)
                return nil
            }
            logUnavailable("The safety copy can't be read just now; restoring nothing", error)
            throw DocumentStoreError.unavailable("the safety copy could not be read: \(error.localizedDescription)")
        }
        do {
            let decoded = try DocumentCodec.decode(Document.self, from: data)
            return DocumentStoreCandidate(
                url: url, isSafetyCopy: isSafetyCopy, data: data, decoded: decoded, order: order)
        } catch {
            logSkippedCopy(at: url, error)
            return nil
        }
    }

    private func logSkippedCopy(at url: URL, _ error: any Error) {
        let detail = "\(url.lastPathComponent): \(String(describing: error))"
        log.error("Skipping a copy that can't be read", private: detail)
    }
}

/// A backup or safety copy that decoded, with its bytes so it can be written back unchanged.
private struct DocumentStoreCandidate<Document: VersionedDocument> {
    var url: URL
    var isSafetyCopy: Bool
    var data: Data
    var decoded: DecodedDocument<Document>
    /// Tie-breaker for equal `savedAt`: lower wins (newer backups come first, the safety copy last).
    var order: Int

    var source: RecoveryReport.Source {
        isSafetyCopy ? .safetyCopy(url) : .backup(url)
    }

    static func newestFirst(_ candidates: [DocumentStoreCandidate<Document>]) -> [DocumentStoreCandidate<Document>] {
        candidates.sorted { lhs, rhs in
            let lhsSavedAt = lhs.decoded.savedAt ?? .distantPast
            let rhsSavedAt = rhs.decoded.savedAt ?? .distantPast
            if lhsSavedAt != rhsSavedAt { return lhsSavedAt > rhsSavedAt }
            return lhs.order < rhs.order
        }
    }
}

/// A file in `backups/` named `<prefix>yyyyMMdd-HHmmss.json` or `<prefix>yyyyMMdd-HHmmss-N.json`.
private struct DocumentStoreBackupFile {
    var url: URL
    /// `yyyyMMdd-HHmmss`; fixed width, so it sorts chronologically as text.
    var stamp: String
    /// 1 for the plain name, N for a "-N" suffix.
    var counter: Int
    var date: Date

    init?(name: String, in folder: URL, prefix: String) {
        let suffix = ".json"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        guard name.count > prefix.count + suffix.count else { return nil }
        let core = name.dropFirst(prefix.count).dropLast(suffix.count)
        let pieces = core.split(separator: "-", omittingEmptySubsequences: false)
        guard pieces.count == 2 || pieces.count == 3 else { return nil }
        let stamp = "\(pieces[0])-\(pieces[1])"
        guard let date = DocumentStoreTimestamp.date(from: stamp) else { return nil }
        var counter = 1
        if pieces.count == 3 {
            guard let number = Int(pieces[2]), number >= 2 else { return nil }
            counter = number
        }
        self.url = folder.appending(component: name, directoryHint: .notDirectory)
        self.stamp = stamp
        self.counter = counter
        self.date = date
    }
}

/// `yyyyMMdd-HHmmss` timestamps in UTC, built from calendar components (no DateFormatter, so the
/// user's locale and calendar can't change them).
private enum DocumentStoreTimestamp {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    static func string(from date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let time = String(format: "%02d%02d%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        return "\(day)-\(time)"
    }

    /// Parses `yyyyMMdd-HHmmss`; nil for anything else, including impossible dates.
    static func date(from text: String) -> Date? {
        let pieces = text.split(separator: "-", omittingEmptySubsequences: false)
        guard pieces.count == 2, pieces[0].count == 8, pieces[1].count == 6 else { return nil }
        guard let day = Int(pieces[0]), let time = Int(pieces[1]) else { return nil }
        let parts = DateComponents(
            year: day / 10_000, month: day / 100 % 100, day: day % 100,
            hour: time / 10_000, minute: time / 100 % 100, second: time % 100)
        guard let date = calendar.date(from: parts), string(from: date) == text else { return nil }
        return date
    }
}
