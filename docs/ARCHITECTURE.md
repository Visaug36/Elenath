# Elenath architecture

Elenath is one Xcode project with three targets:

| Target | What lives there |
|---|---|
| `Elenath` (app) | SwiftUI views, AppKit where SwiftUI falls short (the text editor, floating panels), the `@Observable` app model, user-facing strings (`Localizable.xcstrings`). |
| `ElenathCore` (static framework) | Every piece of logic that can be tested without a window: the folder format, storage, notes, Markdown scanning, links, the index and retrieval, capture, import planning. No SwiftUI, no AppKit, no user-facing strings. |
| `ElenathCoreTests` | Swift Testing tests for `ElenathCore`. Not hosted, so they run without launching the app. |

`ElenathCore` is static so ad-hoc-signed builds don't trip hardened-runtime library validation.

This document is the contract. Each module's API is written here first, then implemented against it, reviewed
independently and integrated; CI on the pushed branch is the judge. Everything below is built for version 0.1
(Phase 2) unless it says otherwise. The signatures show the shape of each API; the code's documentation
comments are the detail.

## Rules that apply everywhere

- **The folder is the truth** (docs/FORMAT.md). Everything else is derived from it and can be rebuilt.
- **The main thread never waits** on disk, the index or the model. Storage and index work run on actors or
  background tasks; the app model updates its in-memory state first and saves asynchronously.
- **Nothing is written outside the library folder**, except Elenath's index, safety copies and recovery files
  in its container. Every operation that creates, writes, moves or trashes checks that its target is inside
  the library, with symbolic links resolved.
- **Nothing is deleted.** Notes, files and folders go to the Trash. Only Elenath's own old backups are removed.
- **Sealing has one choke point.** Only `Retrieval` reads the index, and every query passes through `Reach`
  (see "Index and retrieval"). Nothing else may read a space's content on behalf of another space.
- **Time, the file system, the embedder, the language model and Ithil's folder sit behind protocols**
  (`TimeSource`, `FileSystem`, and later `Embedder`, `BotModel`, `IthilReading`), so tests use fakes. No test
  needs Apple Intelligence.
- **Logs** go through `CoreLog`, which is `os.Logger` on macOS. Note titles, note text, file names and prompts
  are always private.
- **No third-party packages, no network, one language model.** `scripts/check-rules.sh` fails the build on a
  Swift package, on a UI import in `ElenathCore`, on any entitlement beyond the App Sandbox, app-scope bookmarks
  and user-selected read-write files (naming Private Cloud Compute and the network ones), both in the project
  and in the built app, and on code that would let something leave the Mac: a language model other than
  Apple's on-device one, Core Spotlight, or network code (rule 7). `scripts/check-rules-test.sh` plants each
  kind of violation and fails if one gets through.
- **macOS 27.0 is the deployment target, arm64 only**, with no availability checks: the macOS 27 SDK is used
  as it is. CI builds with the newest stable Xcode 27.x on GitHub's `xcode-27` runner (see "macOS 27"), which
  `scripts/ci/select-xcode.sh` picks for every workflow: betas and release candidates are left out, even when
  a plain name such as `Xcode_27.3.app` points at one. `scripts/ci/select-xcode-test.sh` proves it.

### ElenathCore builds without a Mac

`ElenathCore` and its tests also build and run with the open-source Swift toolchain on Linux
(`scripts/dev/core-test.sh`). That is how most logic is checked in seconds before CI builds the app with Xcode,
and it keeps the door open for the folder format to be read on another platform.

- Code that only exists on Apple platforms sits behind `#if canImport(…)` with a plain fallback (the Trash,
  `os.Logger`), or behind a protocol whose Apple implementation is the only one that imports the framework.
- Tests never depend on the machine's time zone, locale, current date or home folder.
- The Linux toolchain is the Swift that Xcode 27.2 has (`scripts/dev/bootstrap-swift.sh`; CI prints
  `xcrun swift --version` when it selects Xcode).
- A part of the app runs on Linux too, with stand-ins for AppKit and the rest of `AppModel`: the calendar's model, what it
  asks of the library, and the crash check's steps for them (`scripts/dev/app-steps/run.sh`, and the README beside it).
  It says nothing about SwiftUI or a real Mac. A change to those parts takes the stand-ins along.

## macOS 27

From version 0.3.1 Elenath runs on macOS 27 only (the user's Mac moved to 27.2.1 on 2026-12-02). What macOS 27
changed, read in Apple's documentation, and what Elenath does with it:

| Area | What changed | What Elenath does |
|---|---|---|
| Foundation Models | The on-device model was rebuilt. `SystemLanguageModel.contextSize` reports the window (Apple's example prints 8,192; it depends on the hardware); `tokenCount(for:)` and a response's `usage` count tokens. `LanguageModelSession.DynamicProfile` switches instructions and tools inside one session; `Attachment` passes images; errors are `LanguageModelError`, `SystemLanguageModel.Error` and `LanguageModelSession.Error`; the Evaluations framework scores models. | Phase 7 (Nano bot) is built on 27 from the start: a profile per job, images through `Attachment`, every error type handled, prompts designed for 4,096 tokens with the size read at run time, every prompt re-tested on 27 through the self-test. |
| Other models in Foundation Models | The `LanguageModel` protocol lets any model, on a server or on the device, answer a session: `PrivateCloudComputeLanguageModel` (with the `com.apple.developer.private-cloud-compute` entitlement), `CoreAILanguageModel`, `MLXLanguageModel`. | Not used. Nano bot is Apple's on-device model only; check-rules fails on the entitlement, on those types and on a type of ours conforming to `LanguageModel`. A stronger local model would come through Core AI behind `LanguageModel`, and only with the user's OK. |
| Core AI (new) | Runs `.aimodel` files on the CPU, GPU and Neural Engine. `AIModel(contentsOf:)` specializes a model for the device and caches it (`AIModelCache.default`; an OS update clears it); `InferenceFunction.run(inputs:)` works on `NDArray`s. Xcode compiles an `.aimodel` in a target and needs the Metal Toolchain for it; `coreai-build` compiles ahead of time into one `.aimodelc` per chip. Models are made with Apple's Python packages (`coreai-torch`). | Runs the bundled sentence-embedding model (phase 6, "Meaning"). The candidates are exported by a CI job, never by the app; the Metal Toolchain is cached in CI once a model is part of the build. |
| Vision | No new text-recognition request (`RecognizeDocumentsRequest` came with 26). `OCRTool` lets a Foundation Models session read text in an image. | Scanned pages and pictures are read as before, now down to text 1/200 of the height (Vision's default of 1/32 skipped a page's body text, which is why a scanned page gave nothing on the macOS 27 runner). On that runner, a virtual machine, the accurate level fails on every image and the fast level reads them. `OCRTool` is for Nano bot's tools, if any. |
| The look | Liquid Glass and app icons changed again. | Content keeps its opaque token backgrounds (no glass on glass). Every screen is checked in Night and Dawn on 27 in the screenshots. The icon isn't boxed on 27: the Screenshots workflow draws it as Finder and the Dock get it from macOS (`icon-shown-night.png`, `icon-shown-dawn.png`) and captures the Dock, where it is a rounded square the size of Apple's icons. So it stays as it is, with no Icon Composer `.icon`, while those images keep checking it. |
| Spotlight | `SpotlightSearchTool` and `CSUserQuery`'s semantic search reach what apps gave Core Spotlight. | Not used: items given to Core Spotlight can appear in system-wide search, past every seal (check-rules rule 7). |

## Foundations (`ElenathCore/`): built

```swift
public protocol TimeSource: Sendable { var now: Date { get } }
public struct SystemTimeSource: TimeSource { public init() }
public struct FixedTimeSource: TimeSource { public init(_ now: Date) }      // tests and -demo

public protocol FileSystem: Sendable {
    func fileExists(at url: URL) -> Bool
    func isDirectory(at url: URL) -> Bool
    func contentsOfDirectory(at url: URL) throws -> [URL]   // includes hidden files
    func createDirectory(at url: URL) throws                  // with intermediates; fine if it exists
    func readData(at url: URL) throws -> Data
    func writeAtomically(_ data: Data, to url: URL) throws    // temp file in the same folder, then rename
    func copyItem(at source: URL, to destination: URL) throws
    func moveItem(at source: URL, to destination: URL) throws
    func removeItem(at url: URL) throws                       // only for Elenath's own housekeeping files
    func trashItem(at url: URL) throws
    func trashItemReturningURL(at url: URL) throws -> URL?   // where it went, for Undo (nil = unknown)
    func modificationDate(at url: URL) -> Date?
}
public struct LocalFileSystem: FileSystem { public init() }
```

Added in Phase 2:

```swift
public struct FileIdentity: Hashable, Sendable { }           // volume and file number: survives a rename
public struct FileInfo: Hashable, Sendable {
    public var isDirectory: Bool
    public var byteCount: Int64
    public var modified: Date?
    public var created: Date?
    public var identity: FileIdentity?
}
extension FileSystem { func info(at url: URL) -> FileInfo? }  // nil when nothing is there

public struct CoreLog: Sendable {
    public init(category: String)                             // subsystem io.github.visaug36.Elenath
    public func notice(_ message: StaticString)
    public func error(_ message: StaticString)
    public func error(_ message: StaticString, private detail: String)   // detail is never public
}
```

`CoreLog` has no way to log a dynamic value publicly, so the privacy rule can't be broken by accident.

`TurnQueue` (internal) lets an actor do one thing at a time. A function that waits for something in the middle, and must
not meet another one there, begins with `await turns.begin()` and `defer { turns.end() }`. The calls then run one after
another, in the order they reached the actor. One that throws, or whose task was cancelled, hands its turn on. A function
that has the turn never calls another one that asks for it. `LibraryCatalog` and `AlertSynchronizer` use it.

## Model (`ElenathCore/Model`): built

```swift
public struct LibraryID: Hashable, Sendable, Codable { public var rawValue: UUID }
public struct SpaceID: Hashable, Sendable, Codable { public var rawValue: UUID }
public struct NoteID: Hashable, Sendable, Codable { public var rawValue: UUID }

public enum PaletteColor: String, CaseIterable, Codable, Sendable { case clay, teal, iris, fern, rose }
public enum SpaceColor: Hashable, Sendable, Codable {          // stored as "teal" or "#RRGGBB"
    case palette(PaletteColor)
    case custom(red: UInt8, green: UInt8, blue: UInt8)
    public init?(hexString: String)
    public var hexString: String? { get }
}

public struct Space: Hashable, Sendable, Identifiable {
    public var id: SpaceID
    public var name: String                 // the folder's name
    public var color: SpaceColor
    public var symbol: String               // an SF Symbol name
    public var isSealed: Bool
    public var description: String
    public var keywords: [String]
    public var isReadOnly: Bool             // its space.json comes from a newer Elenath
    /// This space, with what differs between `shown` and `edited` taken from `edited`. Never the id or `isReadOnly`.
    public func applying(changesFrom shown: Space, to edited: Space) -> Space
}
extension [Space] {
    /// The space that `shown` is by now: the one with its id, or else the one in the folder with its name.
    public func current(of shown: Space) -> Space?
}

public enum NoteKind: String, CaseIterable, Sendable { case note, idea, goal }

/// Where an item lives: in a space or in the Inbox.
public enum Container: Hashable, Sendable { case space(SpaceID), inbox }

/// A path inside a container, e.g. "Physics/Lecture 7 notes.md". Never absolute, never contains "..".
public struct ItemPath: Hashable, Sendable {
    public static let root: ItemPath
    public init?(_ string: String)
    public var components: [String] { get }
    public var name: String { get }                 // last component
    public var title: String { get }                // name without its extension
    public var folder: ItemPath { get }
    public func appending(_ component: String) -> ItemPath
}

public struct NoteRef: Hashable, Sendable {
    public var container: Container
    public var path: ItemPath
}
```

All model types are `Sendable` and `Hashable`. A note's identity for the app is its `NoteRef`; the `NoteID` in
its front matter is what lets the index follow it when the file moves outside Elenath.

## Names (`ElenathCore/Names`): built

```swift
public enum NameSanitizer {
    public static let maximumTitleLength = 120       // characters; at most 200 UTF-8 bytes
    public static let maximumCaptureTitleLength = 60
    public static let fallbackTitle = "Untitled"
    public static func sanitizedTitle(_ title: String) -> String
    public static func captureTitle(firstLine: String?, now: Date, timeZone: TimeZone) -> String
        // the first line, or "Capture 2026-11-10 14.30"
    public static func conflictTitle(for title: String, now: Date, timeZone: TimeZone) -> String
        // "Title (conflict 2026-11-10 14.30)"
    public static func key(_ name: String) -> String    // case-folded, NFC: how names are compared
    public static func isReservedAtLibraryRoot(_ name: String) -> Bool   // ".elenath", "Inbox", hidden names
    public static func isReservedInSpace(_ name: String) -> Bool         // ".space", "Attachments", "*.board"
}
public enum UniqueName {
    /// "Notes.md", then "Notes 2.md", "Notes 3.md"…, like Finder. The number goes before the extension.
    public static func available(_ name: String, isTaken: (String) -> Bool) -> String
}
```

The rules are the "Names" section of docs/FORMAT.md. Sanitizing follows Ithil's `FolderNaming.sanitizedTitle`.

## Storage (`ElenathCore/Storage`): built

`library.json` and `space.json` are saved by one generic store, which is Ithil's `LibraryStore` with the
document type taken out.

```swift
public protocol VersionedDocument: Codable, Hashable, Sendable {
    static var fileName: String { get }                 // "library.json"
    static var backupPrefix: String { get }             // "library-"
    static var corruptPrefix: String { get }            // "library.corrupt-"
    static var currentSchemaVersion: Int { get }
    static var migrator: SchemaMigrator { get }         // JSON-object steps, version n → n + 1
    var documentID: UUID { get }
}
public struct LibraryDocument: VersionedDocument {      // library.json
    public var id: LibraryID
    public var spaces: [SpaceID]                        // sidebar order
    public var settings: [String: JSONValue]            // unknown keys are kept
}
public struct SpaceDocument: VersionedDocument {        // space.json
    public var id: SpaceID
    public var color: SpaceColor
    public var symbol: String
    public var sealed: Bool
    public var description: String
    public var keywords: [String]
    public var unknownKeys: [String: JSONValue]         // keys this version doesn't know, written back as they were
}

public enum DocumentStoreError: Error, Equatable, Sendable {
    case missing                                     // nothing to load and nothing to recover from
    case newerSchema(found: Int, supported: Int)     // never overwritten: opened read-only
    case unreadable(String)                          // damaged, and no good backup or safety copy
    case unavailable(String)                         // there, or may be, but can't be read just now
    case changedOnDisk                               // save(): the file isn't the version the store knows
    case readOnly                                    // save(): the file is from a newer Elenath
}
public struct RecoveryReport: Hashable, Sendable {
    public enum Source: Hashable, Sendable { case backup(URL), safetyCopy(URL) }
    public var source: Source
    public var recoveredSavedAt: Date?
    public var damagedFileMovedTo: URL?
    public var wasChanged: Bool                      // load(restoring:) changed what the copy held
    public var hasGuessedID: Bool                    // the id isn't one the store knew: only a backup says it
}
public struct DocumentLoad<Document: VersionedDocument>: Sendable {
    public var document: Document
    public var recovery: RecoveryReport?
    public var isNewVersion: Bool                    // not the one the store last read or wrote, or restored
}

public actor DocumentStore<Document: VersionedDocument> {
    public init(owner: URL,                            // the library folder, or a space's folder
                metadataFolderName: String,            // ".elenath" or ".space"
                safetyDirectory: URL,                  // the safety copy is <safetyDirectory>/<document id>.json
                knownDocumentID: UUID?,                // finds the safety copy when the file is damaged
                fileSystem: any FileSystem, timeSource: any TimeSource,
                backupInterval: TimeInterval, maxBackups: Int)
    public func load(restoring change: @Sendable (inout Document) -> Void = { _ in }) throws -> DocumentLoad<Document>
    public func create(_ document: Document) throws    // refuses when the file already exists
    public func save(_ document: Document) throws      // looks at the file first, always
    public func writeSafetyCopy(of document: Document) // once the id that a restored document came with is certain
    public func goOn(in folder: URL)                   // the owner moves; what the store knows still holds
    public func goOn(as documentID: UUID)              // the same for a document that gets an id of its own
}

public enum LibraryFolderPolicy {                      // Ithil's RootFolderPolicy, for ".elenath"
    public static let defaultFolderName = "Elenath"
    public static func isLibrary(_ url: URL, fileSystem: any FileSystem) -> Bool
    public static func isEffectivelyEmpty(_ url: URL, fileSystem: any FileSystem) -> Bool
    public static func libraryFolder(forChosen url: URL, fileSystem: any FileSystem) throws -> URL
}
public enum LibraryMove {
    public static func move(from oldRoot: URL, to newRoot: URL, fileSystem: any FileSystem) throws
}
/// What a batch of FSEvents paths means: noise, a container's index to refresh, a note to look at again,
/// the catalog to open again, or everything (`LibraryChange.everything`), when a path can't be placed.
public enum LibraryPathClassifier {
    public static func classify(paths: [String], rootPath: String, spaces: [Space]) -> LibraryChange
}
```

- Loading, saving, backups, the safety copy, recovery and newer schemas behave exactly as described in
  docs/FORMAT.md ("Saving, backups and recovery") and as in Ithil: the first candidate that decodes wins, by
  newest `savedAt`; the damaged file is set aside, never overwritten; nothing is written when the folder is
  missing.
- **What comes from a backup can be changed before it is written.** A backup can be older than the last save, so
  `load(restoring:)` hands the caller a document restored from one first. The file gets the changed document in the
  one write that restores it, so it never holds what must not come back, even when that is the last write that
  works. A changed document goes to the safety copy too, like a save, and `RecoveryReport.wasChanged` tells of it.
  The safety copy is the newest state, so what comes from it isn't changed. It is restored byte for byte, and so is a
  backup that needs no change. A safety copy under an id the store didn't know is another matter: a folder copied in
  Finder has the backups of its original, so the id in the newest one, and the safety copy under it, can be another
  document's. What comes from that copy is changed too, and nothing is written over it until whoever settles the ids
  says so (`writeSafetyCopy(of:)`).
- **An id that only a backup says is a guess** (`RecoveryReport.hasGuessedID`): the store knew none, or another one, as
  for a copy whose own id couldn't be written. The store takes an id over only with a file that has it, one that it read
  or wrote. When the write that restores a document fails, the next `load()` guesses again, and doesn't take the safety
  copy under that id for its own.
- **A file that can't be read just now isn't damaged.** Damage is bytes that were read and don't decode, or a
  link, a folder or a pipe in the file's place, which certainly holds no settings (a link itself is set aside,
  and what it points at is never read or touched). When reading a file fails (a disk error, no permission, a file
  iCloud can't deliver), what it holds isn't known, so `load()` and `save(_:)` throw `unavailable`, and nothing is
  recovered, set aside, made or written. Trying again can work: every `save(_:)` looks at the file anew.
- **Nothing is saved over a file nobody read.** The file can become another one at any time (a sync, another app, a
  restored copy), and the watcher tells of it a moment later. The store knows one version of it: the hash
  (`ContentHash`) of the bytes it last read or wrote there. Every `save(_:)` looks at the file before it writes:
  - *The version the store knows,* or a file that is missing for certain: it saves.
  - *Damaged, or something else in its place:* that is set aside, and then it saves. When it can't be moved, the disk's
    own error is thrown.
  - *Another version:* it throws `changedOnDisk` and writes nothing. A `load()` that works makes that version the one
    the store knows. A store that has read and written nothing yet knows none, so it goes over nothing.
  - *One from a newer Elenath:* it throws `readOnly`, and so does every later one until the next `load()`.
  - *It can't be read just now:* it throws `unavailable`, as above.

  A version that comes in the moment between the look and the write is still replaced. A space keeps the store its
  folder was read or adopted with, also when it is renamed (`goOn(in:)`) or gets an id of its own (`goOn(as:)`): a new
  one would know nothing about the file.
- **A write that threw can have got there all the same.** So the store also knows the versions that its failed writes
  were to leave there, until it has read or written the file again. No save and no `load()` takes them for another's.
- **`load()` says whether it read another version** than the one the store knew (`DocumentLoad.isNewVersion`). A file
  that only got a new date isn't one, and neither is what the store wrote itself. It is one when the store knew none,
  and when the document was restored. Whoever has a change that couldn't be saved can tell by it whether the file still
  says what the change was made in.
- **An older backup never takes the place of a newer copy.** The safety copy is the newest state. While it is there, or
  may be, and can't be read, `load()` throws `unavailable` instead of restoring a backup, and nothing is set aside or
  written. It is skipped only when it is missing for certain (asked from the root of the disk, since a new Mac has no
  folder of safety copies yet), when it was read and makes no sense, or when a link, a folder or a pipe is in its
  place.
- **Missing has to be certain.** A file counts as missing only when the folder it would be in was listed without
  it or, when that folder isn't there either, when the owner was listed without that folder
  (`FileSystem.isThere(_:inside:)`, which `CalendarStore` asks too). Otherwise `load()`, `create(_:)` and `save(_:)`
  throw `unavailable`: a file that merely can't be seen is never replaced by an older copy or an empty one.
- **Choosing a folder:** an empty folder or an existing library is used as is. Any other folder gets an
  `Elenath` subfolder (`Elenath 2`… if that name is taken by something else).
- `LibraryMove` moves the spaces' folders and the Inbox, then `.elenath` last, leaves loose files, and moves
  everything back if one item fails.

### The library on disk

```swift
public struct LibrarySnapshot: Sendable {
    public var id: LibraryID
    public var spaces: [Space]                        // in sidebar order
    public var isReadOnly: Bool
    public var recoveries: [RecoveryReport]           // tell the user
    public var sealedByDefault: [SpaceID]             // spaces whose space.json could not be restored
}
public struct FolderListing: Sendable {
    public var folders: [ItemPath]
    public var notes: [NoteEntry]                     // path, title, modified, byteCount
    public var files: [FileEntry]                     // other documents
}

public actor LibraryCatalog {
    public init(root: URL, safetyDirectory: URL, knownLibraryID: LibraryID? = nil,
                fileSystem: any FileSystem, timeSource: any TimeSource,
                backupInterval: TimeInterval = 15 * 60, maxBackups: Int = 50)
    public nonisolated let root: URL
    public func open() async throws -> LibrarySnapshot     // loads library.json, finds and adopts spaces
    public func create() async throws -> LibrarySnapshot   // a brand-new library in an empty folder
    public func spaces() -> [Space]
    public func heldSnapshot() -> LibrarySnapshot          // from memory, for when `open()` throws
    public func createSpace(named name: String, color: SpaceColor, symbol: String, sealed: Bool,
                            description: String, keywords: [String]) async throws -> Space
    /// Everything but the name. Changes only what differs between `shown` (nil: the space as it is) and `edited`, and
    /// returns the space as saved.
    public func update(_ edited: Space, changedFrom shown: Space? = nil) async throws -> Space
    public func renameSpace(_ id: SpaceID, to name: String) async throws -> Space
    public func reorderSpaces(_ order: [SpaceID]) async throws
    public func trashSpace(_ id: SpaceID) async throws -> URL?   // the whole folder goes to the Trash
    public func calendarSettings() -> CalendarSettings    // "Subjects and their homes"
    /// Changes only what differs between `shown` and `edited`, and returns the settings as library.json has them then.
    public func saveCalendarSettings(_ edited: CalendarSettings, changedFrom shown: CalendarSettings) async throws
        -> CalendarSettings
    public func folderURL(of container: Container) throws -> URL
    public func url(for path: ItemPath, in container: Container, isDirectory: Bool) throws -> URL
    public func ensureInbox() throws
    public func listing(of folder: ItemPath, in container: Container) throws -> FolderListing
    public nonisolated func contains(_ url: URL) -> Bool   // inside the root, links resolved
}
public enum LibraryCatalogError: Error, Equatable, Sendable {
    case readOnly, unknownSpace, nameTaken(String), reservedName(String), outsideLibrary, notOpen
}
```

- **One change at a time.** `create`, `open` and every function that changes something take turns (`TurnQueue`), because
  they wait for the disk in the middle: a change to library.json is made in a copy of it, and `open()` puts what it has
  read in the place of what the catalog knew. Each works with what the one before it left. Functions that only read
  (`spaces()`, `heldSnapshot()`, `calendarSettings()`, `url(for:in:isDirectory:)`, listings) and `ensureInbox()` don't
  wait. Finder and other Macs know no turns: what they do can still come in the middle.
- **When `open()` throws, the catalog still holds the library** as it last read it, with every change saved since: a
  space's settings are in a file of their own, so they can be saved while library.json can't be read. `heldSnapshot()`
  gives that. It names no recoveries and no `sealedByDefault`: only `open()` tells of those.
- `open()` reads every visible top-level folder except `Inbox` as a space. A folder Elenath has never seen
  gets a `space.json` (not sealed). A `space.json` that can't be read or restored makes the space sealed and
  lists it in `sealedByDefault`; so does a `.space` folder that vanished from a space Elenath knows, when
  its safety copy is gone too. To tell the two apart, the safety directory keeps a record of which folder
  was which space (`<library id>/folders.json`). Every space has a line in it, a sealed stand-in too: a folder
  without one would come back as a new space, which isn't sealed.
- **A space restored from a backup is sealed** in the write that restores it (`load(restoring:)`), since the backup
  can be older than the last sealing. So it stays sealed when nothing more can be written, in a read-only library
  too, and when its settings are only read for a change. `sealedByDefault` lists it if the backup had it unsealed.
  The same goes for a space that comes from a safety copy while its folder isn't on record: the copy can be another
  space's. When `open()` has settled who has which id, it writes the safety copies of the restored spaces in that list
  and of those that keep a guessed id (below), never of a stand-in, and only then records the folders.
- **Two folders with one id.** A stand-in for settings that weren't read has the id recorded for its folder's name,
  and folders can have been renamed in Finder since. So a space that was read keeps its id over a stand-in,
  whichever comes first. The stand-in gets another id, which `open()` writes into folders.json and into no
  space.json. Of two that were read (a folder copied in Finder), the one Elenath knew keeps the id, and the other
  gets a new one in its space.json. Only `open()` settles this: `update(_:changedFrom:)` throws `unavailable`,
  writing nothing, when the settings it reads have the id of another stand-in.
- **A guessed id gives way first** (`RecoveryReport.hasGuessedID`), whichever folder comes first, and whether the other
  one was read, restored or stands in. A folder copied in Finder that lost its space.json has only the backups of its
  original. So it gets an id of its own in its space.json, and the original keeps its id and its safety copy.
  `update(_:changedFrom:)` doesn't throw then: the space keeps the id it stands in with. When nobody else has the id, it is
  kept, because the folder is the space itself, renamed in Finder, or all that is left of it. And when a change fails, the
  space's store goes on with the id that the space has, whatever id it read for the change.
- **A new space is in library.json before it has a folder.** `createSpace` saves the order with the new id first. When
  that throws, nothing was made and nothing in memory changed, so the space can be made again under the same name. An
  id without a folder does no harm there: a space in the Trash keeps its place the same way.
- **A new space shows up only when it is complete.** `open()` takes a folder without settings for one made in Finder,
  which mixes, whatever the user asked for. So `createSpace` makes the folder as `.elenath/new-space-<id>`, where the
  watcher ignores it, writes its space.json there and moves it to its place in one step, where its store goes on
  (`goOn(in:)`). The name is checked again right before the move, because it can have been taken in Finder
  meanwhile. When any of it fails, the unfinished folder is removed and the error thrown. One
  that a crash left there does no harm: nothing reads it, and it goes along when the library is moved. `.elenath`
  itself is never made for it: a folder that has one is a library, so when the library has gone meanwhile,
  `createSpace` throws.
- **Settings that nobody has read are never written over.** A change to library.json or to a space, renamed or not,
  throws `changedOnDisk` when its file isn't the version the catalog knows, such as a space.json that another Mac
  sealed, until `open()` has read it. With nothing changed (the app saves a space's settings after a rename too),
  they are neither read nor written, so a rename isn't refused for them.
- **Settings that can't be read just now** (`DocumentStoreError.unavailable`): `open()` passes the error on for
  library.json. A space's gives a sealed stand-in, listed in `sealedByDefault`, and its space.json is left alone.
  The catalog remembers that the stand-in isn't what the file says, also when the space is renamed or needs an id
  of its own (which is then not written). `update(_:changedFrom:)` reads the settings first and throws, writing
  nothing, while they still can't be read. Then it changes in them only what the user changed in the stand-in, so
  deciding that the space mixes keeps its color, symbol, description and keywords. The id in the file is the space's,
  unless another space that was read has it (a folder copied in Finder). A file that turns out to be damaged is
  recovered as usual; the next `open()` reports it, and a space restored from a backup stays sealed unless the user has
  just decided. A stand-in for settings that are lost (gone or damaged, with nothing to restore) works the same way: a
  change looks for them once more and, when there are none, writes the stand-in with what the user changed.
- **A change to a space is what differs** between the space as the user saw it and what they made of it
  (`Space.applying(changesFrom:to:)`), never whole settings: the library can read a space again while its sheet is
  open, or before a change to it is undone. The sheet and the undo step hand both to `update(_:changedFrom:)`, which
  makes the change in the settings as they are by then. What undoes it is the space as saved, with what was changed
  as it was before: `saved.applying(changesFrom: edited, to: before)`. Undoing a decision about a stand-in
  therefore seals the space again, and keeps the id and the other settings in its file.
- **The space that a change goes to** is the one that the user saw, as it is by then (`[Space].current(of:)`): the one
  with its id, or else the one in the folder with its name, because a stand-in can have an id of its own until its
  settings are read. `AppModel`'s step gives that id to both, the space as shown and as edited, before it saves. When
  there is no such space any more, it throws `unknownSpace` and the user is told. Undo goes the same way. Steps run one
  after the other, and one that still waits when another library opens isn't made there (`AppModel.run`): that library can
  have a space, or a note, of the same name.
- **Keys of a space.json that Elenath doesn't know** are kept by every change, and by a copied folder that gets an
  id of its own: the catalog remembers them with the space.
- Every path it hands out is checked with `PathContainment`: inside the library, symbolic links resolved.
  Listings leave out hidden items, Elenath's own folders, `Attachments`, board packages and links; a listing
  names a folder's attachments folder (`FolderListing.attachmentsFolder`), and `attachmentFiles(in:of:)` lists the
  files in it for the index.
- Sealing a space, or unsealing one, is `update(_:changedFrom:)`. The index needs no rebuild: each space has its own
  database, and `Reach` decides at query time what may be read.

## Notes (`ElenathCore/Notes`): built

```swift
public enum LineEnding: Sendable { case lf, crlf }
public enum NoteTextError: Error, Sendable { case notUTF8 }

/// A note file split into its parts without losing a byte.
public struct NoteText: Hashable, Sendable {
    public var hasByteOrderMark: Bool
    public var lineEnding: LineEnding          // what new lines Elenath adds will use
    public var frontMatter: FrontMatter?
    public var body: String
    public init(data: Data) throws(NoteTextError)
    public init(newNoteWithID id: NoteID, created: Date, timeZone: TimeZone, kind: NoteKind, body: String)
    public func data() -> Data
}

/// The front matter block. Its text is kept as written; each setter rewrites only its own key's lines.
public struct FrontMatter: Hashable, Sendable {
    public var id: NoteID?
    public var created: Date?
    public var kind: NoteKind
    public var tags: [String]
    public var goals: [String]                 // link targets, without the brackets
    public var event: EventLink?
    public var rawText: String { get }         // the block between the two "---" lines
}
public struct EventLink: Hashable, Sendable { public var eventID: UUID; public var day: String }
```

- **Round trip:** `try NoteText(data: d).data() == d` for every `d` that is valid UTF-8, whatever its front
  matter, line endings or byte order mark. Reading a key never changes the text.
- Changing a key touches that key's lines only. Unknown keys, comments, order and quoting stay byte for byte.
- A key at its default is removed rather than written (`kind: note`, an empty `tags`).

```swift
/// What a file looked like when Elenath last read or wrote it.
public struct DiskStamp: Hashable, Sendable {
    public var contentHash: UInt64
    public var byteCount: Int
    public var modified: Date?
}
public struct LoadedNote: Sendable {
    public var ref: NoteRef
    public var text: NoteText?                 // nil when the file isn't UTF-8: shown read-only as raw text
    public var stamp: DiskStamp
    public var isReadOnly: Bool
}
public enum SaveOutcome: Sendable {
    case saved(DiskStamp)
    case conflict(yourEditsSavedAs: NoteRef, stamp: DiskStamp)   // the file changed on disk meanwhile
    case recreated(DiskStamp)                                     // the file was gone; it was written again
}

public actor NoteStore {
    public init(catalog: LibraryCatalog, fileSystem: any FileSystem, timeSource: any TimeSource,
                timeZone: @escaping @Sendable () -> TimeZone = { .current },
                makeID: @escaping @Sendable () -> NoteID = { NoteID() })
    public func read(_ ref: NoteRef) async throws -> LoadedNote
    public func save(_ text: NoteText, to ref: NoteRef, expecting stamp: DiskStamp) async throws -> SaveOutcome
    public func create(title: String, in folder: ItemPath, container: Container, kind: NoteKind = .note,
                       body: String = "", created: Date? = nil) async throws -> LoadedNote
    public func importNote(from source: URL, title: String, in folder: ItemPath, container: Container) async throws -> NoteRef
    public func importFiles(_ sources: [URL], into folder: ItemPath, container: Container,
                            progress: ...) async throws -> [ItemPath]
    public func rename(_ ref: NoteRef, to title: String) async throws -> NoteRef
    public func move(_ ref: NoteRef, to folder: ItemPath, in container: Container,
                     sharedAttachments: Set<String>? = nil) async throws -> NoteRef
    public func moveItem(_ path: ItemPath, in container: Container, to folder: ItemPath,
                         in destination: Container) async throws -> ItemPath
    public func trash(_ ref: NoteRef) async throws -> URL?
    public func trashItem(_ path: ItemPath, in container: Container) async throws -> URL?
    public func restore(from trashed: URL, to path: ItemPath, in container: Container) async throws -> ItemPath
    public func createFolder(named name: String, in folder: ItemPath, container: Container) async throws -> ItemPath
    public func renameFolder(_ folder: ItemPath, in container: Container, to name: String) async throws -> ItemPath
    public func addAttachments(_ sources: [URL], to ref: NoteRef, progress: ...) async throws -> [ItemPath]
    public func addAttachment(_ data: Data, named name: String, to ref: NoteRef) async throws -> ItemPath
    public func attachmentURL(named name: String, for ref: NoteRef) async -> URL?
}
```

- **Autosave is atomic.** `save` writes a temporary file beside the note and renames it over the note. A save
  that is interrupted leaves the old note whole; tests cut writes midway to prove it.
- **Conflicts.** `save` compares the file on disk with `stamp`. If the file changed (another editor, a sync)
  the note on disk is left as it is, the text being saved goes to `Title (conflict yyyy-MM-dd HH.mm).md`
  beside it, and the outcome says so. Nothing is ever picked silently.
- **First edit of a foreign note** adds `id` and `created` to its front matter (docs/FORMAT.md).
- **Rename and move** change the file only. The links that point to it are rewritten by the caller with
  `LinkRewriter`, in the same undo step. A move takes the note's attachments along: moved when the index says
  no other note uses them (`Retrieval.attachmentNamesShared(by:)`), copied otherwise.
- **A folder never holds two notes with one title**, whatever their extensions, since a link couldn't tell
  them apart. A second "Lecture 7" is "Lecture 7 2", never "Lecture 8".
- **Attachments** are copied under a hidden temporary name and renamed into place when complete, with
  Finder-style numbers on clashes (Ithil's `FileImport`). Originals are never moved.
- **A vanished space or library is never brought back.** Saving a note whose file is gone writes it again,
  but only while its space's folder (for the Inbox, the library's folder) is there; otherwise `save` and
  `create` throw `notFound` and write nothing.
- **A note that can't be saved** (the disk is full, the drive is gone) is never dropped: the app keeps the
  text, writes it to `Recovery/` in its container, says what happened and retries.
- **Edits to a note whose file vanished** become a conflict copy where the note was (its folder is made
  again), while its space is there. Only a space that mixes may send them to the Inbox; a sealed space's
  text never leaves the space, and goes to Recovery when the space is gone.
- **Files that aren't regular files** (named pipes, sockets, devices) are never opened: `readData` refuses
  them before opening, and listings, the index, attachments and imports leave them out.

### Recovery (`RecoveryFolder`)

```swift
public struct RecoveryFolder: Sendable {
    public struct Copy: Hashable, Sendable {
        public var file: URL
        public var space: SpaceID?               // nil: the Inbox, or a copy kept by 0.1.0
        public var title: String                 // "Title (unsaved 2026-11-10 14.30.05)"
    }
    public init(folder: URL, fileSystem: any FileSystem)   // Recovery/<library id>
    public func keep(_ data: Data, title: String, from container: Container, now: Date,
                     timeZone: TimeZone) throws -> URL
    public func copies() -> [Copy]
}
```

- Copies of the Inbox's notes are at the top of the library's Recovery folder, those of a space's notes in a
  folder named by the space's id (docs/FORMAT.md, "Outside the library").
- A copy is never replaced: it is written under a hidden name and then renamed, which fails rather than
  replace a copy that took the name meanwhile, and the next number is tried. A long title is shortened so
  the time always fits.
- At the next launch each copy is put back at the top of its own space or of the Inbox. A copy whose space is
  gone stays in Recovery and is shown in Finder: it may come from a sealed space.

### Opening links and files (`OpenPolicy`)

```swift
public enum OpenPolicy {
    public enum Decision: Hashable, Sendable { case open, ask }
    public static func decision(forLink address: String) -> Decision
    public static func decision(forFileNamed name: String) -> Decision
}
```

- Web and mail links (`http`, `https`, `mailto`) open at once. Any other scheme asks first, naming the app
  that would open it.
- Documents, pictures, sound and video open at once, by extension. Anything else, unknown kinds included,
  asks first, with "Show in Finder" as the default: an app, a script, an installer or a link file could run
  something.
- A Markdown link to a file opens regular files only.

### Limits (`NoteLimits`)

| | |
|---|---|
| A note isn't opened over | 16 MB (`NoteStore.read` throws `tooLarge`; a banner offers another app) |
| A note is shown as plain text over | 2 MB (typing stays quick) |
| The index reads a note's first | 4 MB |
| Text is imported as a file, not a note, over | 16 MB |
| A document's text isn't converted over | 64 MB (it is imported as a file) |
| A settings file (library.json, space.json) is refused over | 8 MB or 64 levels of nesting |

`FileSystem.readData(at:upTo:)` reads a file's beginning without reading the rest.

## Markdown (`ElenathCore/Markdown`): built

A small scanner of our own: the editor needs source ranges for every construct, which Foundation's Markdown
parsing doesn't give. Ranges are UTF-16 offsets into the body, the unit the text view uses.

```swift
public struct MarkdownScan: Sendable {
    public var lines: [LineInfo]                  // each line's range and block kind
    public var spans: [InlineSpan]                // emphasis, code, links, tags, task boxes, markers
    public var headings: [Heading]                // level, text, range
    public var links: [LinkSpan]                  // wiki links, embeds and Markdown links
    public var tags: [TagSpan]
    public var tasks: [TaskSpan]                  // text, isDone, the range of the box
}
public enum BlockKind: Hashable, Sendable {
    case paragraph, heading(level: Int), quote, listItem(indent: Int), codeFence, codeBlock, table,
         thematicBreak, blank
}
/// What the scanner carries from one line to the next, so the editor can rescan only what an edit changed.
public struct BlockState: Hashable, Sendable { public static let start: BlockState }

public enum MarkdownScanner {
    public static func scan(_ body: String) -> MarkdownScan
    public static func scanLines(_ body: String, in range: NSRange, from state: BlockState)
        -> (lines: [LineInfo], spans: [InlineSpan], endState: BlockState)
}
```

- Blocks: ATX headings, block quotes, bullet and numbered lists with tasks, fenced and indented code, pipe
  tables, thematic breaks. Inlines: emphasis, strong, strikethrough, code spans, links, images, wiki links,
  embeds, tags, bare URLs.
- Nothing inside code is a link, a tag or a task.
- `scanLines` is incremental: after an edit the editor rescans from the first changed line until the block
  state at a line's end equals what it was before the edit. A 1 MB note never rescans whole on a keystroke.
- **Linear time, whatever the text.** Brackets and parentheses are matched once per stretch of a line, a code
  span looks up the next run of backticks of its length, a URL's parentheses are counted once, and emphasis
  keeps CommonMark's "openers bottom", so no line costs more than a few passes over it. `HostileInputTests`
  checks that pathological notes take time that grows with their length, not faster.
- Tags and tasks follow docs/FORMAT.md.

## Links (`ElenathCore/Links`): built

```swift
public struct WikiLink: Hashable, Sendable {
    public var target: String                    // "Title", "Folder/Title", "Space/Folder/Title"
    public var heading: String?                  // after "#"
    public var shownText: String?                // after "|"
    public var isEmbed: Bool
    public init?(inner: String, isEmbed: Bool)   // the text between "[[" and "]]"
    public var written: String { get }           // "[[Folder/Title#Heading|shown]]"
}
public enum LinkResolution: Hashable, Sendable {
    case resolved(NoteRef)
    case ambiguous([NoteRef])
    case unresolved
}
/// The notes a link may point to: every note within one `Reach`, by title.
public struct TitleCatalog: Sendable { }
public struct LinkResolver: Sendable {
    public init(catalog: TitleCatalog, spaceNames: [SpaceID: String])
    public func resolve(_ link: WikiLink, from source: NoteRef) -> LinkResolution
    public func shortestTarget(for note: NoteRef, from source: NoteRef) -> String
}
public struct LinkEdit: Hashable, Sendable {
    public var note: NoteRef
    public var range: NSRange                    // in that note's body
    public var replacement: String
}
public enum LinkRewriter {
    /// The edits that keep every link pointing at a note after it is renamed or moved.
    public static func edits(forMoving old: NoteRef, to new: NoteRef, linkingNotes: [(NoteRef, String)],
                             before: LinkResolver, after: LinkResolver) -> [LinkEdit]
}
```

- Resolution is the "Links" section of docs/FORMAT.md, and it is pure: the resolver only sees the
  `TitleCatalog` it is given. `Retrieval` builds that catalog from a `Reach`, so a link can never resolve
  across a sealed boundary.
- `LinkRewriter` only rewrites links that resolved to the note before the move. Shown text and headings are
  kept. The app applies the edits and the file move as one undo step.
- When a file is renamed or moved outside Elenath, the indexer recognizes it (by `id`, else by file identity,
  else by content hash) and reports it in `IndexReport.moved`. `Retrieval.linkingNotes(toMoved:)` finds the
  notes whose links pointed at it, judged with the catalog as it was (every moved note back in its old place).
  The app offers the same rewrite in a banner ("Update Links"); accepted, it is one undo step, and Undo puts
  back each note's text if the note still says what Elenath wrote. Nothing is changed until it is accepted.
  Moves are looked for whenever the watcher's changes are processed and when the index is refreshed at launch;
  while one of Elenath's own steps runs, the watcher's changes wait, so its own renames are never offered.

## Index and retrieval (`ElenathCore/Index`): built

The index is a cache that can be rebuilt at any time: one SQLite database per space and one for the Inbox,
in Elenath's container (`Index/<library id>/<space id>.sqlite`), never inside the library. SQLite is the
system's library. Its FTS5 and trigram tokenizer are checked by `SQLiteProbeTests`.

Version 0.1 indexes notes (title, text, links, tags, tasks) and the names of other files. Chunks, vectors and
the text of PDFs, pictures and event files come in 0.3 ("Meaning" below).

### Sealing: `Reach` is the choke point

```swift
/// Where the user is working.
public enum Workplace: Hashable, Sendable {
    case space(SpaceID)
    case everywhere            // Today, search everywhere, jump to a note
    case inbox
}

/// The containers whose content a workplace may read. This is the only place that decides it.
public struct Reach: Hashable, Sendable {
    public let workplace: Workplace
    public let containers: Set<Container>
    public init(workplace: Workplace, spaces: [Space])
    public func allows(_ container: Container) -> Bool
}
```

| Workplace | May read |
|---|---|
| a sealed space | that space only |
| an unsealed space | every unsealed space |
| everywhere | every unsealed space |
| the Inbox | the Inbox only |
| a space that doesn't exist | nothing |

- A sealed space's content is read only from inside it, and nothing else is read from inside it. The Inbox is
  read only from the Inbox.
- **One crossing:** `filingDestinations()` returns every space's name, description and keywords, sealed ones
  included, so something can be filed there. For a sealed space it returns no folder names.
- `SpaceIndex`, the type that opens a database, is internal to `ElenathCore`. The app and Nano bot can only
  ask `Retrieval`.
- `Retrieval` takes a `Workplace`, never a `Reach`: it builds the reach itself from the spaces as they are
  now, so a caller can't hand it a wider one. **Every query takes the workplace it is asked from**, also the
  queries about one note (`backlinks`, `resolve`, `note`, `linkContext` …): asked about a note in a container
  the workplace may not read, they answer with nothing, so a caller that passes the wrong note can't reach
  across a seal. Views that show a container ask from that container's workplace
  (`Reach.workplace(of:)`); anything that builds content for somewhere else asks from there.
- **Reading a note for anything other than showing it to the user** (related notes, a summary, anything put
  in front of the model) goes through `Retrieval.text(of:from:)`, which gives nothing for a note outside the
  workplace's reach. `NoteStore` and `LibraryCatalog` are for the editor and the sidebar, which show the user
  the place they opened. Nano bot is handed a `Retrieval` and nothing else.

```swift
public actor Retrieval {
    public init(indexDirectory: URL, spaces: @escaping @Sendable () async -> [Space])

    public func search(_ query: SearchQuery, from workplace: Workplace) async throws -> [SearchHit]
    public func titles(matching text: String, from workplace: Workplace, limit: Int) async throws -> [TitleHit]
    public func resolve(_ link: WikiLink, in source: NoteRef, from workplace: Workplace) async throws -> LinkResolution
    public func backlinks(to note: NoteRef, from workplace: Workplace) async throws -> [Backlink]
    public func tags(from workplace: Workplace) async throws -> [TagCount]
    public func notes(tagged tag: String, from workplace: Workplace) async throws -> [NoteHit]
    public func openTasks(from workplace: Workplace, limit: Int) async throws -> [TaskHit]
    public func recentNotes(from workplace: Workplace, limit: Int) async throws -> [NoteHit]
    public func linkingNotes(to note: NoteRef, from workplace: Workplace) async throws -> [NoteRef]  // LinkRewriter
    public func linkingNotes(toMoved moves: [NoteMove], from workplace: Workplace) async throws -> [NoteRef]
    public func notesLinking(throughFolderNamed name: String, from workplace: Workplace) async throws -> [NoteRef]
    public func linkContext(for container: Container, from workplace: Workplace) async throws -> LinkContext
    public func attachmentNamesShared(by note: NoteRef, from workplace: Workplace) async throws -> Set<String>
    public func notes(in folder: ItemPath, of container: Container, from workplace: Workplace) async throws
        -> [NoteHit]
    public func folders(of container: Container, from workplace: Workplace) async throws -> [ItemPath]
    public func note(_ note: NoteRef, from workplace: Workplace) async throws -> NoteHit?
    public func hasDuplicatedIdentity(_ note: NoteRef, from workplace: Workplace) async throws -> Bool
    public func text(of note: NoteRef, from workplace: Workplace) async throws -> String?   // nil outside the reach
    public func inboxCount() async throws -> Int                             // a number, never content
    public func filingDestinations() async -> [FilingDestination]
}

public struct SearchQuery: Hashable, Sendable {
    public var text: String
    public var folder: ItemPath?            // within the workplace's space
    public var tag: String?
    public var kind: NoteKind?
    public var modifiedAfter: Date?
    public var modifiedBefore: Date?
    public var limit: Int
}
public struct SearchHit: Hashable, Sendable {
    public var note: NoteRef
    public var title: String
    public var snippet: String              // with the matched words marked
    public var matchedTerms: [String]       // so the editor can open at the first match
    public var modified: Date?
}
```

- **Keyword search** is FTS5 with `unicode61 remove_diacritics 2`: every term must match, the last term as a
  prefix (search as you type), titles weighted above text, newer notes first on a tie. A second table with
  the `trigram` tokenizer serves text written without spaces between words.
- **Search terms** (`SearchTerms`): words split at whitespace, without quotes and control characters, at most
  32 of them (a thousand would be more than SQLite takes). A last word of one character is matched as a whole
  word, not as a prefix, which would read nearly every note; one or two letters of a script with spaces
  aren't looked for inside words. Scripts without spaces are looked for inside text at any length.
- **Text is bound and read by its length in bytes**, so a NUL inside a note doesn't cut it short.
- Results from several databases are merged by rank, then by date.
- **Leak tests** (`SealingLeakTests`) plant one marker word in a sealed space (title, text, tag, task, file
  name, folder name) and another in an unsealed one. For every query of `Retrieval` and every workplace, the
  sealed marker appears only from inside the sealed space and the other marker never appears inside it.
  `scripts/check-rules.sh` fails when a public query of `Retrieval` has no entry in that test.

```swift
public actor Indexer {
    public init(catalog: LibraryCatalog, indexDirectory: URL, fileSystem: any FileSystem)
    public func refresh(_ container: Container) async throws -> IndexReport   // only what changed
    public func update(_ paths: [ItemPath], in container: Container) async throws
    public func rebuild(_ container: Container) async throws
    public func pause()
    public func resume()
    public func status() -> IndexStatus
}
```

- **Incremental:** a file is read again only when its size, date or content hash changed. A file that
  disappeared and one that appeared with the same `id`, file identity or content hash are one note that
  moved.
- Each database records its schema version; a different one means the database is dropped and rebuilt.
- One writer (the indexer) and many readers per database (WAL mode).
- **A damaged database** (`SQLITE_CORRUPT`, `SQLITE_NOTADB`) is thrown away, with its `-wal` and `-shm`, and
  the container is indexed again from its folder. A database that can't be opened is left out of queries, so
  one damaged space doesn't empty every search; `Retrieval` lets go of a database file that was replaced.
- **Big notes:** the index reads at most a note's first `NoteLimits.maximumIndexedBytes` (4 MB), cut where no
  character is split, and records the file's real size, so the next pass sees nothing changed.

## Capture (`ElenathCore/Capture`): built

```swift
public enum CaptureDestination: Hashable, Sendable {
    case inbox
    case space(SpaceID, matched: String)       // the name or keyword that was typed
}
public struct CaptureDraft: Hashable, Sendable {
    public var destination: CaptureDestination
    public var title: String
    public var body: String                    // without the "uni: " prefix
}
public struct CaptureParser: Sendable {
    public init(spaces: [Space])
    public func parse(_ text: String, now: Date, timeZone: TimeZone) -> CaptureDraft?   // nil for blank text
    public func split(_ text: String) -> (destination: CaptureDestination, content: String)?
}
/// Quick Capture's event (⌥↩), in ElenathCore/Calendar/QuickAdd.
public enum CaptureEvent {
    public enum Reading { case event(QuickAddDraft), noSubjectIn(SpaceID) }
    public static func read(_ text: String, spaces: [Space], subjects: [Subject], settings: CalendarSettings,
                            parse: (String) -> QuickAddDraft?) -> Reading?
}
```

- Text that starts with a space's name or one of its keywords, a colon and whitespace (`uni: ask about the
  exam`) goes straight to that space, sealed ones included: it is the user's own choice, not retrieval. The
  longest match wins. Anything else goes to the Inbox.
- A pasted link stays a link. Elenath can't fetch pages.
- **An event goes where the text says** (`CaptureEvent`): Quick Add reads only the first line after the
  space's name, at most 300 characters, so the name isn't part of the event and a pasted page is never
  read at every keystroke. The event's subject is one whose home is that space (Quick Add's, if it lives
  there, else the first that does). Text for a sealed space where no subject lives gives no event, since
  it would have no home and show everywhere; the panel says so.

## Import (`ElenathCore/Import`): built

```swift
public indirect enum ImportItem: Hashable, Sendable {
    case note(source: URL, title: String)             // .md, .markdown, .txt: copied as a note, bytes unchanged
    case document(source: URL, title: String)         // .rtf, .rtfd, .doc, .docx, .odt, .html: text becomes a note
    case chatExport(source: URL)                      // a WhatsApp export: its messages become Inbox notes
    case file(source: URL)                            // PDFs, images and everything else: copied as they are
    case folder(name: String, items: [ImportItem])
    case skipped(source: URL, reason: SkipReason)     // hidden items, another app's settings folder
}
public enum ImportPlanner {
    public static func plan(_ sources: [URL], fileSystem: any FileSystem) throws -> [ImportItem]
}
/// Turns a rich-text document into Markdown. The app's implementation uses AppKit; tests use a fake.
public protocol DocumentConverting: Sendable {
    func markdown(from url: URL) throws -> String
}
public actor Importer {
    public init(noteStore: NoteStore, converter: any DocumentConverting, fileSystem: any FileSystem)
    public func run(_ items: [ImportItem], into folder: ItemPath, container: Container,
                    progress: @escaping @Sendable (ImportProgress) -> Void) async throws -> ImportReport
}
public struct ChatMessage: Hashable, Sendable {
    public var sent: Date?
    public var sender: String
    public var text: String
    public var attachmentNames: [String]
}
public enum ChatExport {
    public static func isChatExport(_ text: String) -> Bool
    public static func messages(from text: String, timeZone: TimeZone) -> [ChatMessage]
    /// Messages sent within `gap` of each other become one note, dated when the first was sent.
    public static func notes(from messages: [ChatMessage], gap: TimeInterval) -> [[ChatMessage]]
}
```

- Everything is **copied**. Originals are never moved or changed.
- A converted document keeps its original: it is copied to `Attachments` and linked from the top of the note.
- **Web pages and web archives** are read by `HTMLText`, never by WebKit: headings, paragraphs, lists,
  quotes, line breaks and `<pre>` as a fenced block; scripts, styles and the page's head are left out, and
  nothing is fetched. The app reads other documents with AppKit as the type their extension names, so AppKit
  never guesses a file is a web page. All of it runs off the main thread.
- **Links, named pipes and devices** in a dropped folder are skipped; a copied folder never holds a link.
- **A vault's own `Attachments` folder** (Obsidian keeps one) is merged into Elenath's `Attachments` beside
  the notes, where embeds find it.
- **A chat's attachment names** come from the chat's text, so a name is used only when it is a regular file
  right in the export's folder: never a path, a hidden name, a folder, a link or a pipe.
- A chat export is a chat with oneself: every message is a note to file. Its notes go where it was dropped
  (usually the Inbox), each with `created` set to when it was sent, and its photos and files in `Attachments`.
- Folders keep their structure. Clashes get Finder-style numbers. Cancelling leaves what is already done.
- docs/IMPORT.md has the steps for each place notes come from.

## Demo (`ElenathCore/Demo`): built

```swift
public enum DemoLibrary {
    /// Writes an invented library: Uni, a sealed Red Cross space, Ideas, and an Inbox with a few captures.
    public static func write(to root: URL, now: Date, timeZone: TimeZone, fileSystem: any FileSystem) throws
}
```

The `-demo` launch argument writes it into a temporary folder with its own safety copies and index, so the
user's library, bookmark and settings are never touched. Every id is fixed, so equal arguments give equal
libraries.

## App layer (`Elenath/`)

Built so far:

```
Elenath/
  ElenathApp.swift               scenes, commands, environment wiring
  App/AppSettings.swift          @Observable UserDefaults-backed settings (appearance)
  App/Appearance.swift           Night / Dawn / Match System → NSApp.appearance
  App/LaunchOptions.swift        -demo
  App/DemoScene.swift            -demoAppearance, -demoWindowSize
  App/DemoSceneDirector.swift    sets a screenshot scene up
  App/AppLinks.swift             GitHub URLs for the Help menu, opened in the browser
  App/ElenathCommands.swift      the menu bar
  Views/MainView.swift           the themed shell
  Views/StarField.swift          the star-field tile and .starryBackground
  Views/EmptyStateView.swift     illustration, headline, secondary line
  Views/Settings/*.swift         General: the appearance choice
  Theme/Metrics.swift, Theme/Typography.swift
```

Contract for version 0.1, by area. Each area has one owner when the work is split; shared types are declared
once by the owner listed.

```
  App/AppModel.swift             library state, workplace, selection, navigation history        (shell)
  App/AlertQueue.swift           what the main window's alert says, one thing after another     (shell)
  App/FolderAccess.swift         security-scoped bookmark, open and save panels (from Ithil)    (shell)
  App/LibraryWatcher.swift       FSEvents on the library, classified by ElenathCore             (shell)
  App/IndexController.swift      runs the Indexer in the background, pauses on Low Power Mode   (shell)
  App/AppDelegate.swift          quitting waits (up to 5 s) for the last saves                  (shell)
  Views/MainView.swift           one screen per library state; the alert                        (shell)
  Views/FolderSetup/*.swift      choose folder, folder missing, library problems (from Ithil)   (shell)
  Views/LibraryWindow.swift      NavigationSplitView, toolbar, search field                     (sidebar)
  Views/Sidebar/*.swift          Today, Inbox, spaces with folders, tags                        (sidebar)
  Views/Today/*.swift            the landing screen                                             (sidebar)
  Views/Search/*.swift           search results, jump to a note                                 (sidebar)
  Views/Editor/*.swift           MarkdownTextView, styling, autocomplete, backlinks             (editor)
  App/EditorSession.swift        one open note: text, autosave, conflicts, undo                 (editor)
  Views/Inbox/*.swift            the Inbox list, filing by hand                                 (capture)
  Views/Capture/*.swift          the Quick Capture panel                                        (capture)
  App/HotKey/*.swift             the global shortcut (from Ithil), default ⌥Space               (capture)
  App/Import/*.swift             drop targets, DocumentConverter (AppKit), progress             (import)
  Views/Onboarding/*.swift       welcome, choose folder, first spaces                           (onboarding)
  Views/Settings/*.swift         General, Spaces, Files                                         (settings)
  App/Diagnostics.swift          the report for the checks only a real Mac can make             (settings)
```

### `AppModel` (`@Observable @MainActor final class`)

```swift
enum LibraryState: Equatable {
    case needsFolder                                 // first launch
    case loading
    case ready
    case folderMissing(path: String)                 // "Locate or choose folder": never quietly empty
    case noLibrary(path: String)                     // the folder exists but holds no library
    case unreadable(path: String, message: String)
}
private(set) var state: LibraryState
private(set) var spaces: [Space]
private(set) var isReadOnly: Bool
var workplace: Workplace                             // follows what is open: a space, the Inbox, Today
var selection: SidebarItem?                          // Today, Inbox, a space, a folder, a tag
var openNote: NoteRef?
func open(_ note: NoteRef)                           // adds to the back and forward history
func goBack(); func goForward()
func useFolder(_ chosen: URL)                        // LibraryFolderPolicy, then create or open
func relocateFolder(_ chosen: URL)                   // only an existing library
```

- The states, the folder screens, the security-scoped bookmark, the recovery and save-error alerts, the
  read-only banner and moving the library all work as in Ithil (`AppModel`, `FolderAccess`, `MainView`,
  `FilesController.moveLibrary`), with `LibraryCatalog` in place of `LibraryStore`.
- **Everything that goes wrong gets an alert of its own** (`AppModel.alerts`, an `AlertQueue`). SwiftUI ignores what
  changes in an alert after it was presented, so a message that took the place of an open one would never be seen. An
  `AppAlert` is a kind, which gives it its title and buttons, and its words. They come on the screen in the order they
  were added (`add(_:)`), and the same one isn't there twice. `close(_:)` closes only the alert whose button was
  pressed, because SwiftUI can say so late. `remove(_:)` takes away a kind when what it says is over: what waits, and
  the open one, which closes by itself when `isPresented` turns false. What one action of the user meets in many
  places, such as a full disk at every note, is one alert (`report(_:)` with all the errors). The calendar's alerts are
  in the same queue, which `CalendarModel` gets when it is made.
  - *The next one comes when the sheet of the one before is gone.* `isPresented` is false earlier than that: `NSAlert`
    calls its handler first, and takes its sheet away after it. So the window is asked (`showWaiting(on:)`). It has to
    be on the screen without an `attachedSheet` twice in a row, with a pause between, in case it lets go of a sheet
    that is still closing. In the pause SwiftUI also draws the window without an alert, or it wouldn't present the next
    one. An alert waits for every other sheet of the window in the same way.
  - *Seen on macOS 27, by the crash check:* an alert is its window's `attachedSheet`, with its title and its words in
    `NSTextField`s. A `performClick` on its button closes it, and so does `remove(_:)`, and the next one comes after
    that. In its words, `AttributedString(localized:)` makes "2 notes" of a count.
  - *What waits doesn't have the view drawn again under an open alert:* `hasAlerts` looks at it only while none is open.
    On Apple's forums, an alert whose view is evaluated again can miss that it was closed. `MainView` can still be drawn
    again for a reason of its own, such as another state of the library.
  - *An alert that nobody says was closed doesn't hold up the others.* They would wait until the window is closed and
    opened again. So the window is asked while an alert is open, too. Once the alert's sheet was there, and the window
    is without one twice in a row, the alert counts as closed. One whose sheet was never seen is left alone, because
    SwiftUI can still be on its way to presenting it.
  - *Without a window nothing is shown.* When it closes under an alert, nobody has pressed a button, and the same alert
    is the first one when there is a window again.
- **Undo and Redo.** Text edits use the text view's own undo. Everything else (create, rename, move, delete,
  file, tick a task from a list, a link rewrite, a space change, every calendar change) registers one step on
  the window's undo manager that does the opposite through the same code path. Each step is an undo group of
  its own (`UndoManager.registerAsOwnGroup`), also when it happens without a key press or click: AppKit
  groups by event and closes a group only after the next event, and an explicit `beginUndoGrouping()` at
  level 0 opens that event group too, so such steps used to share one group. The group is opened with
  `groupsByEvent` off. The crash check names every Undo and Redo it expects.
- **The watcher.** FSEvents on the library folder (file level, 0.3 s). `ElenathCore` sorts the paths:
  Elenath's own writes and noise are dropped; a changed note goes to the indexer and, if it is open, to its
  `EditorSession`; a structural change reloads the sidebar. When macOS lost count of the changes, and after a move of
  the library that failed, during which nobody looked, everything is read again (`LibraryChange.everything`).

### The editor

- An `NSTextView` on TextKit 1 (`NSLayoutManager`, non-contiguous layout). TextKit 1 is chosen for now because
  its behavior with megabyte documents and attribute-only restyling is well known; the choice is contained
  in `MarkdownTextView`.
- The text view holds the note's body. Front matter is not in the text: the title field shows the file name,
  and kind and tags sit in a row under it.
- **Styling** applies attributes over the source text, which is never changed by styling: markers are dimmed,
  not hidden. Only the lines the scanner reports as changed are restyled.
- **Autosave** 0.5 s after the last change, and at once when the note loses focus, another note opens, the
  window closes or the app quits.
- **`EditorSession` owns the text when no view does.** The text view registers with `attachTextView`; the
  session reads it on every save and, synchronously, whenever the view may go away (`captureText` when the
  note closes, `detachTextView` when the view is taken down). A text view made later (the window opened
  again) shows the newest text, and a save after the view is gone still has every keystroke.
- **Elenath's own steps hold the open note.** `AppModel.run` calls `beginStep` (save what was typed, then
  write nothing) and `endStep` (show what the step did to the file; save what was typed meanwhile where the
  note is now). A step that moves the open note calls `follow(to:)`; one that trashes it calls
  `noteWasTrashed()`, and the note is never written back.
- **Nothing typed is dropped when a note closes or the app quits** (`saveEverything`): edits to a note whose
  file, space or library vanished become "Title (conflict …)" in the Inbox; edits that can't be written at
  all go to `Recovery/` with the time in their name, and the next time the library opens an alert offers to
  put them back, in the Inbox or their space (each copy then goes to the Trash). Quitting waits at most five
  seconds; indexing is never waited for.
- **Moving the library** closes the open note, refuses while a step runs, and pauses the watcher, so files
  leaving don't look like changes; nothing can be edited, captured or imported meanwhile. Events.json isn't read
  meanwhile either: the store would find nothing and make a calendar in the folder that is being emptied. So the move
  waits until the calendar has been opened or read (`CalendarModel.isUsingDisk`), as it does for a save.
- Writing direction is natural per paragraph, so right-to-left and mixed text work.
- ⌘F is the text view's own find bar. `[[` opens a completion list fed by `Retrieval.titles`.

### What CI can't check

A real Mac is needed for: the on-device model answering from the sandboxed, ad-hoc-signed app; the embedding
assets arriving without a network entitlement; and the folder bookmark surviving an update to a new
ad-hoc-signed build. Version 0.1 has a diagnostics report (Settings → Files) that checks all three and can be
copied.

## Calendar (`ElenathCore/Calendar`): phase 4

Elenath takes over everything Ithil 1.0.0 does. IthilCore's code and its tests are **ported, not
rewritten**: the files keep their logic and comments, and only what clashes with Elenath's own types is
renamed. The Ithil repository stays as it is at 1.0.0, and Elenath's repository never depends on it.

### What comes across, and under which names

| Ithil 1.0.0 | Elenath | Notes |
|---|---|---|
| `CalendarDate`, `Event`, `EventTiming`, `AlertOffset`, `RecurrenceRule`, `SeriesOccurrence`, `Occurrence` | the same | `ElenathCore/Calendar/Model` |
| `Subject`, `SubjectColor`, `PaletteColor` | the same | a subject's palette is the spaces' palette |
| `Library` (the events.json document) | `CalendarDocument` | `Library` would clash with Elenath's library |
| `CalendarSpan`, `RelativeDay`, `CalendarMath`, `OccurrenceExpander`, `OccurrenceDayMath`, `DayLayout`, `SeriesEditing`, `EventSearch` | the same | `ElenathCore/Calendar/Dates` |
| `QuickAddDraft`, `QuickAddParser` | the same | `ElenathCore/Calendar/QuickAdd`; `NSDataDetector` behind `#if canImport(Darwin)`, so the core still builds on Linux |
| `PlannedAlert`, `AlertPlanner`, `NotificationScheduling`, `AlertSynchronizer`, `AlertSyncResult` | the same | identifiers start `elenath.alert.`, so Elenath's alerts never touch Ithil's |
| `EventFolders`, `EventFoldersError`, `EventFolderMarker`, `EventFile`, `FolderNaming` | the same | `ElenathCore/Calendar/Files` |
| `LibraryStore`, `LibraryCodec`, `DecodedLibrary`, `LibraryLoad`, `LibraryStoreError`, `RecoveryReport`, `SchemaMigrator` | `DocumentStore<CalendarDocument>`, `DocumentCodec`, `DecodedDocument`, `DocumentLoad`, `DocumentStoreError`, `RecoveryReport`, `SchemaMigrator` | Elenath's store was made from Ithil's; it keeps the same backups, safety copy and recovery |
| `FileImport`, `FileCopyProgress` | `FileCopier`, `FileCopyProgress` | already ported in 0.1 |
| `FileSystem`, `LocalFileSystem`, `TimeSource` | Elenath's | already ported in 0.1 |
| `RootFolderPolicy`, `LibraryMove` | not needed | the calendar lives inside the library and moves with it |
| `DemoLibrary` | `DemoCalendar` | Ithil's sample week, placed in Elenath's demo library |

Ithil's tests come across into `ElenathCoreTests/Calendar` the same way. Its contracts (docs/ARCHITECTURE.md
of Ithil 1.0.0: Model, Dates, Storage, Quick Add, Notifications, Files) hold unchanged unless this section
says otherwise.

One change to Ithil's Dates, found in the review for 0.2.0: a repeating event whose occurrences last for
years (only a hand-edited or damaged events.json has one) expanded its whole series for every query, which
froze the calendar. `OccurrenceExpander` now looks back at most `maximumLookbackDays` (366) for occurrences
that last into a range, and keeps the latest `maximumSpanningOccurrences` (32) of them per series.

### The calendar in the library

```
<library>/Calendar/                      reserved, like Inbox: never a space
  .ithil/events.json                     Ithil's format, unchanged (schema version 1)
  .ithil/backups/events-yyyyMMdd-HHmmss.json
  2026-11-16/14.00 Physics Lecture/      one folder per occurrence, made when the first file arrives
  2026-11-16/14.00 Physics Lecture/.ithil-event
```

```swift
/// events.json: the subjects and events (Ithil's `Library`).
public struct CalendarDocument: VersionedDocument {      // fileName "events.json", backups "events-",
    public var id: UUID                                   // damaged files "events.corrupt-", schema 1,
    public var subjects: [Subject]                        // read up to 128 MB (settings files: 8 MB)
    public var events: [Event]
}

/// The calendar folder of a library: its store and its event folders.
public actor CalendarStore {
    public init(libraryRoot: URL, libraryID: LibraryID, safetyDirectory: URL, knownCalendarID: UUID?,
                fileSystem: any FileSystem, timeSource: any TimeSource,
                backupInterval: TimeInterval = 15 * 60, maxBackups: Int = 50)
    public nonisolated let folder: URL                    // <library>/Calendar
    public nonisolated let eventFolders: EventFolders     // rooted at the Calendar folder
    public func load(readOnly: Bool = false) async throws -> CalendarLoad
    public func save(_ document: CalendarDocument) async throws
}
public struct CalendarLoad {
    public var document: CalendarDocument
    public var recovery: RecoveryReport?                  // came back from a backup or the safety copy
    public var isReadOnly: Bool                           // newer schema, or a read-only library
    public var isNew: Bool                                // made just now
    public var startedOverLostFile: Bool                  // made although event folders or backups were there
    public var isNewVersion: Bool                         // DocumentLoad's; also when made just now or read-only
}
public enum CalendarStoreError { case nameTakenBySpace, notAFolder }
```

- **The format on disk is Ithil's.** Elenath writes events.json with Ithil's keys and schema version, byte
  for byte as Ithil 1.0.0 does (`CalendarFormatTests.bytesAreIthils`), so the `Calendar` folder stays a
  valid Ithil folder and Ithil 1.0.0 could still open it. Nothing of Elenath's goes into events.json.
- **The first launch with a calendar** makes `Calendar/.ithil/events.json` with no subjects and no events.
  A library made by Elenath 0.1 gets its `Calendar` folder then. `load(readOnly: true)` (a library from a
  newer Elenath) makes, recovers and writes nothing: a calendar that is missing for certain reads as empty.
- **A space called "Calendar"** made by Elenath 0.1 (a `.space` folder and no `.ithil`) stays a space, so
  nothing in it leaves the sidebar: `LibrarySnapshot.spaceNamedCalendar` names it, `load` throws
  `nameTakenBySpace`, and the app asks the user to rename it. A new space can't take the name, and a
  space put back from the Trash under it becomes "Calendar 2".
- **Never through a link:** a `Calendar` that is a link or a file is refused (`notAFolder`), and the
  library folder is never recreated.
- **An events.json that can't be read just now**, or that may be there but can't be seen, throws
  `DocumentStoreError.unavailable`, in a read-only library too: no calendar is made, recovered or written, none is
  shown as empty (which would cancel its alerts), and it opens as it was once the file can be read. A `save` looks at
  the file first (`DocumentStore.save(_:)`), so it throws `unavailable` just as well, and `changedOnDisk` when the
  file isn't the version Elenath read or wrote last.
- **Backups, the safety copy and recovery** are `DocumentStore`'s: `SafetyCopies/<library id>/` holds the
  calendar's safety copy as `<calendar id>.json`, beside the spaces'. The calendar's id is kept in
  library.json (`CalendarSettings.calendarID`), so the safety copy is found when the calendar's own
  folder is gone. With nothing to recover from, an empty calendar starts and `startedOverLostFile` says so.
- **The watcher** (`LibraryChange`): `reloadsCalendar` when `.ithil/events.json` changed (or `Calendar` or `.ithil`
  came or went: macOS names only the folder when one is moved as a whole, and the same holds for a space's `.space`),
  `calendarFiles` when anything in an event folder did, and both in `everything`. The catalog is read as well when
  `Calendar` itself came or went, because that can be a space's folder. Backups and `.DS_Store` cost nothing.
- **Markers** are read up to 64 KB, never through a link.

### Subjects and their homes

```swift
/// Where a subject's notes go and where its events' files belong: a space and a folder in it.
public struct SubjectHome: Hashable, Sendable {
    public var space: SpaceID
    public var folder: ItemPath                           // root for the top of the space
}
public enum SubjectHomeEntry { case none, home(SubjectHome), unreadable }
/// Elenath's own calendar settings, kept in library.json under settings["calendar"], so events.json
/// stays Ithil's. Keys this version doesn't know are kept.
public struct CalendarSettings: Hashable, Sendable {
    public var calendarID: UUID?
    public private(set) var homes: [UUID: SubjectHome]    // by subject id
    public init(from settings: [String: JSONValue])
    public func entry(forSubject: UUID?) -> SubjectHomeEntry
    public mutating func setHome(_ home: SubjectHome?, forSubject: UUID)
    public var isDamaged: Bool                            // settings.calendar or its homes isn't an object
    public mutating func settleDamage(subjects: [UUID]) -> Bool
    /// These settings with what differs between `shown` and `edited` taken from `edited`.
    public func applying(changesFrom shown: CalendarSettings, to edited: CalendarSettings) -> CalendarSettings
    public func written(into settings: inout [String: JSONValue])
}
// LibraryCatalog: calendarSettings(), saveCalendarSettings(_:changedFrom:); LibrarySnapshot.calendarSettings
```

- A subject without a home, and an event without a subject, have **no home**: never sealed, and their notes
  go to the Inbox.
- **A home that can't be used fails closed.** An entry that can't be read, two entries for one subject
  (keys that differ only in case), or a home whose space is gone may have named a sealed space: the
  subject's events are read from nowhere (`CalendarReach.hasMissingHome`) until the user gives the subject
  a home again in Settings. Their notes go to the Inbox meanwhile.
- **Damaged settings fail closed too.** When `settings.calendar` or its `homes` isn't an object at all,
  every subject's home reads as unreadable (`isDamaged`) and the value is written back as it was found.
  When the calendar opens, the app settles it (`settleDamage(subjects:)`): each of the calendar's subjects
  gets an entry that can't be read, so its events stay sealed until it gets a home again, and what was
  found is kept under `foundUnreadable`. A subject made later has no home, as usual.
- **A change to a home is what differs** between the settings as they were shown and what the user made of them
  (`CalendarSettings.applying(changesFrom:to:)`), never whole settings: another Mac can have written library.json
  meanwhile, and a home decides what is sealed. `saveCalendarSettings(_:changedFrom:)` makes the change in the settings
  as they are by then, and writes nothing when they say it already. Three things can be changed: the calendar's id, a
  subject's home (another one, or none), and damage, which is settled for every subject that the settled settings name.
  The rest stays as it is in library.json: homes only it has, entries that can't be read, keys Elenath doesn't know, and
  what another Mac made of the damage. Nobody chooses an entry that can't be read, so one that only the user's settings
  have takes no home away. But a subject without an entry gets it, because it would never be sealed otherwise: another Mac
  can have settled the damage for a calendar that lacks that subject.
- **Damage that nobody has settled takes no change**, because it is written back as it was found. The core can't settle
  it by itself: only the app knows the calendar's subjects, and one that is left out would have no home, which is never
  sealed. So `saveCalendarSettings(_:changedFrom:)` throws `changedOnDisk` and writes nothing. Whoever saves opens the
  library again, settles the damage and saves once more.
- **A home is backed up at once.** `saveCalendarSettings` writes a backup of the new library.json whenever
  the settings change, as a space's seal does: a library recovered from a backup never forgets a sealed
  home.
- **Deleting a subject never unseals its events.** Its events would have no home, and an event without a
  home is read wherever the spaces that mix are. So a subject with events whose home is a sealed space, a
  space that is gone or an entry that can't be read isn't deleted (`CalendarReach.deletingSubjectWouldUnseal`);
  Settings says why, and its events need another subject first. The editor doesn't change the subject of
  an event whose notes it doesn't show.
- A home folder through a hidden, attachments or board folder reads as the top of the space.
- **Sealing follows the home.** An event whose subject's home is a sealed space is a sealed event.
- **Notes for an occurrence:** a note's front matter `event` (`EventLink`: the event's id and the
  occurrence's original day) links it to one occurrence. The index keeps it (schema 3);
  `Retrieval.notes(linkedTo:from:)` finds them through `Reach`, and `NoteStore.create(…, event:)` makes one
  in the subject's home folder ("Notes for this lecture").

### The sealing exception

The calendar is the one deliberate exception to sealing (CLAUDE.md, "Spaces"):

- **Crosses the seal:** an event's title, time, location and file count, on the calendar, Today, in
  notifications and the menu bar, and opening its folder in Finder ("Open Files").
- **Stays sealed:** the event's notes, its files' names and contents, and the notes linked to it. Outside
  its home space a sealed event is left out of the main search, suggestions, the Sky and anything Nano bot
  is shown. The calendar's own search finds every event by title and location, and a sealed event never by
  its notes or files.
- `CalendarReach` is the calendar's one decision point, beside `Reach`:

```swift
public struct CalendarReach: Hashable, Sendable {
    public init(workplace: Workplace, spaces: [Space], settings: CalendarSettings)
    public func home(of event: Event) -> SubjectHome?
    public func hasMissingHome(_ event: Event) -> Bool
    /// Whether an event's notes, files and linked notes may be read from the workplace.
    public func mayReadContent(of event: Event) -> Bool
    public func notes(of event: Event) -> String?                                  // nil where sealed
    public func files(for occurrence: Occurrence, in folders: EventFolders) async -> [EventFile]?
    public func matches(_ event: Event, query: String) -> Bool
    /// The calendar's own search: title and location for every event; notes only where they may be read.
    public func search(_ document: CalendarDocument, query: String, now: Date,
                       expander: OccurrenceExpander) -> [Occurrence]
    /// Whether deleting the subject would bring its events' content out of a seal.
    public func deletingSubjectWouldUnseal(_ subject: UUID, in document: CalendarDocument) -> Bool
}
```

| The event | Its content is read from |
|---|---|
| no subject, or a subject without a home | where the spaces that mix are read: everywhere, an unsealed space |
| homed in a space | where `Reach` allows that space |
| homed in a space that is gone, or whose entry can't be read | nowhere |

- The app shows an event's notes, file names and linked notes only through `CalendarReach`, and the file
  count and "Open Files" (Finder) for every event.
- **Event files join the main search in 0.3** (phase 5), by name and by text, indexed into the home space
  so `Retrieval` and `Reach` apply to them like any file of that space; files of events without a home go
  nowhere. In 0.2 they are found from the calendar (the event's Files), and the leak tests check that they
  never reach the index.
- The leak tests (`SealingLeakTests`) prove both halves: a marker in a sealed event's notes and in its files'
  names never comes out of any `CalendarReach` query or `Retrieval` query from outside, nothing of other
  events' content comes out inside the sealed space, and every event's title, time, location and file
  count show from every workplace. `scripts/check-rules.sh` (rule 4b) fails when a public query of
  `CalendarReach` isn't asked there.

### Bringing in an Ithil calendar

```swift
public struct CalendarImportReport: Hashable, Sendable {
    public var subjectsInSource, eventsInSource, foldersInSource, filesInSource: Int
    public var subjectsAdded, eventsAdded, filesCopied: Int                 // brought in this time
    public var subjectsAlreadyThere, eventsAlreadyThere, filesAlreadyThere: Int
    public var readFromBackup: Bool
    public var missingFiles: [String]                                       // not there after copying
    public var countsMatch: Bool                                             // everything is there
}
public enum CalendarImport {
    /// Reads an Ithil folder, copies its event folders into the calendar's folder, and returns the
    /// calendar with its subjects and events merged in, for the app to save as one change.
    public static func run(from ithilFolder: URL, into calendar: CalendarDocument, calendarFolder: URL,
                           libraryRoot: URL, eventFolders: EventFolders, fileSystem: any FileSystem,
                           progress: @escaping @Sendable (FileCopyProgress) -> Void) async throws
        -> CalendarImportResult                     // document, source (Ithil's calendar as read), report
    /// Merges what `run` read into the calendar as it is once the files are copied: only Ithil's
    /// subjects and events, so nothing deleted meanwhile comes back.
    public static func merge(_ result: CalendarImportResult, into current: CalendarDocument)
        -> CalendarImportResult
}
public enum CalendarImportError { case notAnIthilFolder, newerSchema(found:supported:), unreadable,
                                  insideLibrary }
```

- **Read-only source:** nothing is written inside the Ithil folder, and links in it are never followed
  (a `.ithil` or `backups` that is a link isn't read); its events.json is read, never recovered or
  migrated in place. A damaged one is read around from its
  newest readable backup. A newer schema is refused. The library itself, a folder inside it or one that
  holds it is refused.
- **Copy, check, never duplicate:** subjects and events are merged by id (an id already in Elenath's
  calendar is left alone; a subject the calendar already had under the same name is used instead of a
  second one). Event folders are copied file by file (`FileCopier`, never moved): into the calendar's
  folder for the same occurrence when there is one (found by its marker, wherever it was renamed), else
  under their own name, or " 2" when that name is another event's. A folder Ithil never marked (one the
  user made in Finder) belongs to the one occurrence whose folder it is, so a second run finds it.
  Markers are read and written anew. Every other file comes along under its own name, hidden ones
  included (a project's `.git`, an `.env`), and is counted; left behind are only the system's
  `.DS_Store`, AppleDouble and custom-icon files and copies that never finished. A file that is already
  there is never overwritten. Nothing is written outside the calendar's folder, even through a link
  planted in it. A file that can't be copied is listed and the rest go on. Afterwards every file is
  looked for and the counts are compared.
- **Merged when the copy ends.** The app merges `result.source` into the calendar as it is then
  (`merge(_:into:)`), as one undo step: something deleted while the files were copied stays deleted.
- **Ithil's alerts:** Ithil scheduled its own notifications. The app tells the user how to stop them (quit
  Ithil and turn off its notifications in System Settings, or delete Ithil), since Elenath can't reach
  another app's alerts.
- **The demo** (`DemoLibrary`) has Ithil's sample week with each subject homed (a sealed Red Cross subject
  among them), event files, a note for one lecture, and `DemoLibrary.writeIthilFolder(to:now:timeZone:)`
  writes a separate Ithil folder to try bringing in.

### In the app (`Elenath/Calendar`)

Ithil's app layer came across the same way, fitted into Elenath's window:

- **`CalendarModel`** (Ithil's `AppModel`): the open calendar and its state (`closed`, `loading`, `ready`,
  `nameTakenBySpace`, `unreadable`), the span, the selected day and event, the calendar's search, and every
  change: events, subjects, Bring In. It saves through `CalendarSaveQueue` (an actor, one save at a time, the
  newest wins) into `CalendarStore`, and tells its observers (`FilesController`, `NotificationsController`)
  what changed. `AppModel+Calendar` opens it with the library and gives it the spaces, the calendar settings
  from library.json and the window's undo manager.
- **A home stays as the user chose it until it is saved.** The one before it may not be sealed. What `CalendarModel`
  shows (`calendarSettings`) is what library.json said last (`savedSettings`), with the changes on top that aren't saved
  yet. A change is unsaved while the two differ.
  - *Whatever is read* goes under those changes (`CalendarSettings.applying(changesFrom:to:)`): a home that another Mac
    gave another subject arrives, and one that was chosen here isn't put back. What is read is never older than
    `savedSettings`, because reading and saving take turns in the catalog, and it answers in that order. Neither is what
    the catalog holds when a reading failed.
  - *During a save* they are two layers: what the save changes, and what was changed here since it began
    (`settingsBeingSaved` tells them apart). So a home that is set back meanwhile counts as a change too, though
    library.json may say the same at that moment. The same holds when the library closes during the save and is opened
    again, because nobody hears then how the save ended.
  - *Saving* is a loop: one save at a time, and round again for what was changed meanwhile. Every change starts it, Try
    Again does, and so does each reading of the library, also one that fails.
  - *A save that is refused* with `changedOnDisk` has the library read again (`CalendarModel.readLibraryAgain`, which
    `AppModel` sets to `reloadSpaces()`) and is made once more. Nobody has to choose again, because it is known what was
    changed. So does one that is refused with `readOnly`: the library is from a newer version and shown as read-only
    from then on, and the user is told that this one can't save the home.
  - *When it fails*, for the second time in a row or for another reason, the loop ends and the change stands. The user is
    told once about each change; what starts the loop again by itself only logs.
  - *Quitting and moving the library* wait for the loop, not for a change that stands. No loop starts while the library
    moves or none is open; one does when the move has failed and when a library opens. A library that is opened again, also
    in another place, still has the change on top; another library never gets it.
- **Any other change that was refused is made again by the user**, in what the file says now. A save throws
  `changedOnDisk` when its file changed and nobody had read it, and so does every later one until the file was read. So
  the app reads it at once, shows what it read, and only then says that the change wasn't saved:
  - *events.json:* `CalendarModel` reads it when the newest save was refused too, and counts that save as finished only
    afterwards. It does the same when a save meets a file from a newer version (`readOnly`).
  - *A change to the library or a space:* `AppModel.changeFailed(_:)` reads the library again before the step ends, so
    the next step starts from what the files say. It does the same for `readOnly`.
- **What was saved shows at once, also when the library can't be read after it.** A space that is sealed while
  library.json can't be read is sealed in its own file, so what may be read of it changes at that moment. When
  `open()` throws, `AppModel.reloadSpaces()` therefore takes in what the catalog holds (`heldSnapshot()`), and the
  sidebar and the calendar follow. It does nothing when another library is open by then, and a library that is gone
  (`missing`) closes instead. A home that isn't saved yet stays on top, as it does whenever something is read.
- **Events.json is read and saved in turns.** The store saves over the version it read last, so that one has to be on the
  screen first. While `CalendarModel.read(from:after:)` is at work, after a refused save or a change the watcher saw, nothing
  is saved, and a change made meanwhile waits. Only one reading is at work at a time. When the file changes again
  meanwhile, it reads once more. What it does then depends on what it found:
  - *What is shown* is in the file, whichever version that is: a save that failed can have got there all the same.
    Nothing is left to save then, and nothing is said.
  - *Another version than the store knew* (`CalendarLoad.isNewVersion`) is shown, by one function, `takeIn(_:)`: undo
    steps of the calendar shown before are dropped, the observers hear `restored`, and a selection that is gone is
    cleared. It takes in another calendar put in the file's place too, and its id goes into library.json as at open. A
    change that isn't saved is gone with it, and the user hears that it has to be made again or, in a calendar from a
    newer version, that it can't be.
  - *The version the store knew* is on the screen already, so it isn't taken in. The change that waited or was refused is
    saved, without a word.
  - *Nothing is there any more,* and the store started an empty calendar (`CalendarLoad.isNew`): the one that is shown
    is all that is left, so it is saved in its place. When the store couldn't write the empty one, the next reading sees
    to it, or this one when it reads once more, and also when the empty one got there all the same.
  - *It can't be read.* The change that waited is still saved, and the store looks at the file once more for it. One
    that was refused already stands, or this could go on forever. When the file is a newer version's that can't even
    be shown, the calendar can't be changed from then on, and the user is told why.
  - *The calendar closes or opens again before it is read:* what waits is saved all the same, as a change is whose
    save has begun by then, but not over another version. One that the same library has saved since it was opened
    again is another version too.
- **Events.json is read again by itself when it couldn't be read** (`CalendarModel.nextReading`), by a reading or by a
  save, which looks at it first: after 2, 5, 15 and 30 seconds, and every 30 from then on (`RetryDelays`), until it
  could. A change that stands is saved then, unless another version took its place, and nobody is told at every try. A
  report of the watcher has it read at once, instead of after the wait. What doesn't change by itself is read again
  only after a report: a damaged file that nothing could be recovered for, and a link or a file in the place of the
  calendar's folder. The log says once that the file can't be read. The wait ends when the calendar closes or opens
  again, one that is read-only isn't read any more, and quitting doesn't wait for it.
- **A calendar that couldn't be opened opens by itself as soon as it can.** Its store is kept for that
  (`CalendarModel.opening`), apart from the one of the calendar on the screen, and has it loaded again
  (`tryToOpen()`): after the same waits while events.json can't be read just now, and at once after a report, whatever
  the reason was. So a good file in a damaged one's place opens the calendar, and so does moving away what stood in the
  place of its folder.
  - *Only the calendar is loaded again.* The spaces, the homes and the workplace can be newer by then than when the
    library opened.
  - *It closed once,* however many tries it takes: the observers hear `closed` when the first one fails and `opened`
    when one works. The state stays `unreadable` during a try, and is replaced, and logged, only when the reason is
    another one than before.
  - *A move of the library* waits for a try, as for a reading (`isUsingDisk`), and nothing is tried while it moves.
- **A report that comes at a bad moment isn't dropped** (`CalendarModel.readsLater`). While a change is being saved,
  the file is read as soon as the newest save has ended, whichever way: it can be another version by then. While the
  calendar is being opened, the file is read once more after that, whether it could be opened or not, and while the
  library moves, when the library has stayed where it was.
- **A calendar change that couldn't be saved stands:** it is on the screen only (`CalendarModel.changeStands`),
  because the disk is full, say, or the file can't be read just now. Try Again saves it, and so do the next change and
  the first reading that works after the file couldn't be read. No other reading does, or the user would be told at
  every report that it failed again. The version the store knew never takes its place: the watcher reports it when
  only the file's date changed, and when it is late with the save before the one that failed.
- **What the calendar tells the user** goes into the main window's queue (`CalendarModel.alerts`), and each message
  goes when its reason is over, whether its alert is open or waits. So no message takes the place of another one, and
  nobody is asked to try again when there is nothing left to save.
  - *A change to events.json isn't saved* (`calendarNotSaved`): over once a save works, because each one holds all of
    the calendar, or when what was read from the file is shown. When the change is gone then, or can't be saved because
    the calendar is from a newer version, `changeGone` says so in an alert of its own.
  - *A home isn't saved* (`homeNotSaved`): over once library.json holds all of the settings that are shown.
  - *Try Again*, which only these two have, takes both away and tries what isn't saved in both files (`retrySave()`).
    What fails again is said again. A calendar without such a change, or whose change is on its way, isn't saved once
    more: when another version has come meanwhile, the user would hear that a change is gone. A `changeGone` that waits
    stays.
  - *The calendar came back from a copy, or an empty one was started* (`calendarRestored`, `calendarStartedOver`). When
    a library opens, everything that was said about the calendar before is over.
  - *An event's files* (`files`): `FilesController` uses the calendar's queue. What went wrong with a file stays true,
    so only the user closes it.
- **Where it shows:** the `calendar` route (`CalendarDetailView`: Ithil's week and day grid, month, details,
  editor, files and search), the mini month and subjects in the sidebar under Calendar, `CalendarToolbar`
  while it's open, Up next on Today, the menu bar extra and Quick Capture's event line.
- **The workplace** is `CalendarModel.workplace`: everywhere, or one space ("Open in Red Cross"). Its `reach`
  is the `CalendarReach` for it, and every view that shows notes, file names or linked notes asks it.
- **`FilesController`** (Ithil's): event folders, files dropped on an event (copied in the background with
  progress), Quick Look, Show in Finder, the folder watcher, and carrying folders along when an event's
  title, date or time changes. A folder an event no longer needs goes to the Trash; Undo puts it back where
  the sandbox allows.
- **`NotificationsController`** (Ithil's, with `AlertSynchronizer`): alerts are scheduled with
  `UNUserNotificationCenter`, so they arrive while Elenath is closed, under identifiers that start
  `elenath.alert.`. A click on one waits until the calendar is open, for 30 seconds at most
  (`NotificationResponse.isStillWanted`): a calendar that couldn't be opened can open by itself hours later.
- **Undo:** each change registers a step that puts the whole calendar back as it was (`restore`), and Redo
  the same way. Edits of one subject within two seconds share a step, as in Ithil.

## Meaning (`ElenathCore/Meaning`, `ElenathCore/Index`): phase 5

Search by meaning, related notes, and the text inside PDFs, pictures and event files (0.3). Everything stays in
the index, a cache rebuilt at will, and every question still goes through `Retrieval` and `Reach`.

### Chunks

```swift
/// A stretch of a note, a PDF page or a picture's text: what one vector stands for.
public struct Chunk: Hashable, Sendable {
    public var headings: [String]       // the heading path above it ("Lecture 7 › Torque"), for notes
    public var text: String             // plain text, Markdown markers left as they are
    public var range: NSRange           // UTF-16 range in the note's body, or in the page's text
    public var page: Int?               // 1-based PDF page; nil for notes and pictures
}
public enum Chunker {
    /// A note by its Markdown structure: each heading starts a chunk, paragraphs gather until about
    /// `targetCharacters` (≈ 250 tokens at 4 characters each), and a paragraph longer than
    /// `maximumCharacters` is cut at sentence ends. Code blocks and tables stay whole up to the maximum.
    public static func chunks(ofNote text: String) -> [Chunk]
    /// Text by pages (PDFs): a chunk never spans pages; long pages are cut as above.
    public static func chunks(ofPages pages: [String]) -> [Chunk]
    public static let targetCharacters: Int      // 1,000
    public static let maximumCharacters: Int     // 1,600, under the embedder's sequence length
}
```

- Linear in the text (`HostileInputTests.expectLinear`), and at most `NoteLimits` of a note is read.
- A chunk's text is what the embedder sees, with its heading path in front ("Torque — …") so a paragraph
  keeps its topic. A heading can be a pasted page after a "#": each title in the path keeps
  `maximumHeadingCharacters` (200) and the path `maximumPathCharacters` (300), the outermost titles going
  first; a heading line and the paragraph after it are cut like a paragraph, so no chunk is ever longer than
  the maximum.

### The embedder

```swift
public struct EmbedderStamp: Hashable, Codable, Sendable {
    public var identifier: String       // the model, e.g. NLContextualEmbedding's modelIdentifier
    public var revision: Int
}
public protocol Embedder: Sendable {
    /// The models this embedder has on this Mac right now, by the script they read. Asked at run time,
    /// never assumed: a script without a model (or whose assets aren't on the Mac yet) is left to keyword
    /// search.
    func models() async -> [EmbeddingModel]
    /// One normalized vector per text, or nil for a text the model can't read.
    func vectors(for texts: [String], with model: EmbeddingModel) async throws -> [[Float]?]
    /// Asks the system for the model of a script that has text but no model yet.
    func requestModel(for script: String) async
    /// Indexing is done: the models may be let go (after a while; see below).
    func rest() async
}
public struct EmbeddingModel: Hashable, Codable, Sendable {
    public var stamp: EmbedderStamp
    public var script: String           // ISO 15924 ("Latn", "Cyrl", "Hani"…)
    public var dimension: Int
}
```

- **The real ones**, both behind `#if canImport(NaturalLanguage)`, and which one the app uses is
  `MeaningEmbedders.inUse()` (chosen by measuring both; see "Hybrid search"):
  - `ContextualEmbedder` uses `NLContextualEmbedding(script:)`: `hasAvailableAssets` and `requestAssets()` (the
    system, not Elenath, downloads a script's model the first time text in it appears, as it does dictionaries;
    nothing of the notes goes with the request), `load()`, `embeddingResult(for:language:)`, then the mean of
    `enumerateTokenVectors` over the text, normalized. A chunk longer than the model's `maximumSequenceLength`
    tokens is truncated by the model; chunks are cut short enough that this is rare. A script without a model
    is asked about again at most once a minute (every search and batch asks for the models), and `rest()` lets
    the loaded models go only after two minutes without use, so a search right after indexing doesn't load
    them again.
  - `SentenceEmbedder` uses `NLEmbedding.sentenceEmbedding(for: .english)` for Latin text, a model trained for
    sentence similarity, built into macOS.
- **Which model reads a text** is decided by its script (`NLLanguageRecognizer`'s dominant language, then its
  script). Vectors of different models are never compared: a chunk stores the stamp of its model, and a
  question is embedded with each model its own text needs.
- **Tests** use `HashingEmbedder` (in the tests): each word that carries meaning (not "the", "of") counts in a
  slot of its own, so texts are close exactly when they share such words, deterministic on every machine; with
  a `bias` every vector also leans one way, as a contextual embedding's do.

### Vectors in the index

- Schema 4 added `chunks(id, note, file, page, location, length, headings, text, script, model, vector)`
  and `meta(key, value)`, which holds each script's model stamp and a `chunks_version` that goes up whenever
  chunks or vectors change (readers cache vectors until it does). A vector is a BLOB of `dimension`
  little-endian Float32s; an empty one marks a chunk the model couldn't read. A chunk's range is in the
  note's body, so the app opens a meaning hit at its chunk.
- **Incremental:** a note's chunks are made again only when its content hash changed; a file's when its size
  or date did (schema 5, below). A chunk whose heading path and text are what they were keeps its vector, so
  saving a long note embeds only the passages that changed (and a note renamed in Finder none). Vectors are made
  afterwards, in the background, a batch of 16 at a time: the batch is read in the container's turn, the model
  reads it outside that turn (a save is never held up behind it), and each vector is stored only where its
  chunk still waits with the text it was made from (the note may have changed meanwhile, and its row number
  been taken). The chunks that wait have an index of their own (`chunks_waiting`, partial on `vector IS
  NULL`). Keyword search works from the first moment, and meaning search uses what is there.
- **Stamped:** when a model's stamp in `meta` differs from the model's now (a macOS update), that model's
  vectors are dropped and made again. Settings › Files › Rebuild Index drops everything.
- **Pausable:** `Indexer.pause()` and `resume()` hold back reading files and making vectors, never the indexing
  of notes, so search by words never falls behind; the app pauses for the user (Settings › Files) and while
  the Mac is in Low Power Mode. A paused pass waits for `resume()` without waking up. `backlog()` counts what is
  still to do (files waiting, passages waiting, passages whose script has no model yet) and what was done
  (files read, unreadable).
- Cosine similarity is a dot product of normalized vectors, with Accelerate (`vDSP_dotpr`) behind
  `#if canImport(Accelerate)` and a plain loop elsewhere.

### Hybrid search

- `Retrieval.search(_:from:)` stays the keyword ranking (FTS5 words in notes and in files' pages, then trigrams,
  then file names). It ranks with `bm25` alone and makes each shown result's snippet itself (`KeywordSnippet`):
  from the first 32 K characters of the text, around the first place the words match as the tokenizer matches
  them (whole words, the last one as a word's start, without case or diacritics), with each match marked.
  SQLite's `snippet()` took time that grew with the square of a row's matches, for every row it sorted (a 1 MB
  note made two typed letters take seconds); substring searches read the same bounded start, never whole bodies.
- `Retrieval.searchByMeaning(_:from:keyword:)` adds a meaning ranking: the question's vector against every chunk
  the workplace may read (through `Reach`; the space, folder, tag, kind and date filters apply before the
  limit), best chunk per note or file, judged by `Retrieval.MeaningSettings`:

  ```swift
  public struct MeaningSettings: Hashable, Sendable {
      public var relevance: Relevance   // .anyAboveMinimum, .standOut(z), .aboveBackground(margin)
      public var isCentered: Bool       // compare what is left once the background sentences' mean is taken away
      public var minimum: Float         // the least closeness that counts
  }
  public static let defaultSettings = MeaningSettings(relevance: .standOut(2), isCentered: true, minimum: 0.35)
  ```

  Contextual embeddings point mostly the same way, so every text looks close to every other (on the runner
  every unrelated note passed a plain 0.35). **Centered** closeness takes away what all texts share (the mean
  of 20 bland background sentences' vectors, public text, so no space's content tilts another's results), and
  **standing out** keeps a chunk at least `z` standard deviations above the mean closeness of every chunk the
  question may read, over all its containers at once (with fewer than 8 chunks, the minimum alone). The keyword
  list and the meaning list are fused by **reciprocal rank fusion**, the meaning list at half weight, so a
  result found by meaning alone comes after every result found by words, and meaning reorders what words found.
  A meaning hit's snippet is its chunk's start without marks, its `range` is the chunk's (the editor opens the
  note there), and its `kind` is the note's. Given `keyword` (what `search` just returned, as the app has it),
  the words aren't looked up twice; only its hits the workplace may read are kept. `Retrieval.setEmbedder(_:)`
  and `Indexer.setEmbedder(_:)` take the same embedder.
- **Keyword first:** questions of one or two characters, and questions no model can read, are keyword only,
  and keyword results never wait for vectors. The app shows keyword results at once and fuses the meaning
  results in when they arrive.
- **Measured, not assumed:** phase 5 chose the settings with 12 demo questions phrased away from the words of
  the notes they should find (two asked inside the sealed space), 5 questions about things no note touches,
  and 240 filler notes about everyday things. It counted the questions whose note was in the first five, and
  the noise: what meaning alone added for the unrelated questions, from everywhere and from small workplaces.
  On the macOS 26 runner:

  | Contextual embedder | Found (of 12) | Noise, everywhere | Noise, small spaces |
  |---|---|---|---|
  | plain, above the background sentences by 0.05 (the default before) | 1 | 16 | 0 |
  | centered, stand-out 1.5, at least 0.15 | 8 | 83 | 17 |
  | **centered, stand-out 2, at least 0.35 (default)** | 5 | 6 | 3 |
  | centered, stand-out 2.5, at least 0.25 | 5 | 1 | 8 |

  The sentence embedder found at most 6, with more noise, so the contextual one is used
  (`MeaningEmbedders.inUse()`). Phase 6 replaced those questions with the benchmark below ("Measuring search
  by meaning"), which also chooses the model.

### Related notes

```swift
// Retrieval
/// Notes and files about the same things as `note`, best first: chunk vectors close to the note's own (the
/// mean of its chunks), judged by the same settings, leaving out the notes it links to or that link to it in
/// any space the workplace reads, and the files it links to. Only from containers the workplace may read.
public func related(to note: NoteRef, from workplace: Workplace, limit: Int) async throws -> [SearchHit]
```

- Shown under the note, after the backlinks ("Related"), and later used by Nano bot's Link job. The app asks
  again when the background pass made vectors (`AppModel.meaningRevision`), not at every save: each would read
  every vector of the space again.
- The leak tests ask `related(to:from:limit:)` from every workplace: a sealed space's marker never appears from
  outside, and nothing from outside appears inside it.

### Measuring search by meaning (phase 6)

Phase 5's twelve questions chose its settings, but they are too few to choose a model: one question is eight
points. Before any candidate is tried (6.4), `RetrievalBenchmark` grows to the brief's size. The same benchmark
then chooses the model (6.5), tunes the chosen one's settings and Related (6.6), runs in the diagnostics on the
user's Mac (6.7), and later in Nano bot's self-test.

- **The library:** the demo library, 45 invented notes added to its spaces for the benchmark
  (`RetrievalBenchmark.notes`: lectures, coursework and ideas, and first aid in the sealed space), and the 240
  filler notes. The added notes are written as plain Markdown files, as notes from elsewhere are. Every title is
  unique, so a question names its answers by title. Nothing in it is the user's.
- **At least 50 questions**, each with the notes or files that answer it (any one of them counts) and a level
  set by the words it shares with them:
  - **easy:** a paraphrase that shares two or more content words with an answer (stems, leaving out words such
    as "the" and "of");
  - **medium:** one shared word;
  - **hard:** none, the same thing in different words.

  A word is a run of letters and digits, two or more long, that isn't a function word or a verb or noun that
  goes with anything ("get", "thing"); its stem drops a plural, "-ing", "-ed", "-ly" and a final "e", and two
  stems count as one word when one starts the other and has four letters or more ("talk" and "talkie"). The
  rule errs towards calling a question easier. A test (`BenchmarkWords` in the tests) works each level out from
  the texts and fails when it differs from the one written down, so the mix stays honest as notes change.

  There are 103: 30 easy, 31 medium and 42 hard, since the hard ones tell models apart. 23 are asked inside the
  sealed space.
- **20 unrelated questions**, about things neither the library nor the fillers touch or come close to
  (volcanoes, the Ming dynasty, caterpillars); a test checks that they share no content word with any note,
  title or folder, by the rule above and by the stand-in embedder's words. Whatever search shows for them is a
  stray.
- **Scores** (`RankingScore`, pure, tested on Linux), each by level and over all questions:
  - for each question, the rank of its first answer;
  - **recall@1** and **recall@5:** the share of questions with an answer first, or among the first five;
  - **MRR:** the mean of 1 / that rank within the first ten, counting 0 below them;
  - **strays per unrelated question:** the mean number of results shown for one.
- **Three rankings are scored**, each read 50 deep (`RetrievalBenchmark.depth`) and keyed by title:
  - **the embedder's own** (`Retrieval.rankByMeaning`): every note and file the workplace may read, by its
    closest chunk, with no threshold, compared as the settings say (centered or not). It shows what a model can
    do, compared fairly, and the table's recall and MRR come from it. Like every query, it is asked from every
    workplace in the leak tests.
  - **as search shows it:** `searchByMeaning` with the settings being tried, words and meaning fused and the
    relevance rule applied. This is what the user gets. The strays come from it, asked from everywhere and from
    inside the sealed space.
  - **words alone:** `search`, the baseline that meaning has to add to.
- **Cost** (`RetrievalBenchmark.Cost`, in every report):
  - **the time to embed 1,000 passages** (`timedPassages`), in the indexer's batches of 16, after one batch to
    load the model. The benchmark's notes have a heading every sentence or two, so their own chunks are short:
    the timed passages are their paragraphs, headings and tags left out, cut by the chunker into passages of
    its usual length (about 1,000 characters), and repeated to make 1,000 (`timingPassages()`). That is what
    indexing a library of real notes costs;
  - **memory** (the process's physical footprint, as Activity Monitor's Memory column shows it): when the
    library's passages start getting their vectors, the most while they get them and the 1,000 are timed, and
    the most while the questions are asked. A background task reads it every 10 ms (`PeakMemory`); nil where it
    can't be read (Linux, the tests);
  - **the size the model adds to the app:** none for Apple's models, which are part of macOS. A bundled model
    adds its files; the candidates' sizes come from their exported files (6.5).
- **Each model's settings:** `sweep` tries `settingsGrid` on one indexed copy: the default; standing out by 1.5,
  2.5 and 3 deviations; at least 0.25, 0.45 and 0.55; and the plain closeness above the background sentences.
  A model is judged at the settings `best(of:)` picks: the best recall@5 as search shows it, keeping at most one
  stray per unrelated question (`strayLimit`) from everywhere and inside the sealed space alike. Equal recall
  goes to the higher MRR as search shows it, then to fewer strays.
- **Choosing** (6.5): a candidate replaces Apple's model only if it clearly beats it:
  - at least 10 points more recall@5 by its own ranking;
  - a higher MRR;
  - as search shows it, at least as much recall@5 at its best settings that show no more strays than Apple's
    model does at its own.

  The third point was first written "no more strays at its settings". Apple's model is judged at settings
  that show 0.1 strays per unrelated question (below), so that would have turned down any candidate whose
  best settings within one stray show more, however much better it ranks. Comparing at equal noise keeps
  what it meant. The table and the pick go to the user either way, before anything switches.

```swift
extension RetrievalBenchmark {
    /// How far a question's words are from its answers' (see above).
    public enum Level: String, CaseIterable, Hashable, Sendable { case easy, medium, hard }
}

/// Where each question's first answer came in a ranking, and how many results each unrelated question got: what
/// recall@k, MRR and strays are computed from. Pure, so the numbers mean the same for every embedder and machine.
public struct RankingScore: Hashable, Sendable {
    public struct Entry: Hashable, Sendable {
        public var level: RetrievalBenchmark.Level
        public var rank: Int?                 // 1-based; nil when no answer came back
    }
    public static let depth: Int              // 10: MRR looks no further
    public private(set) var entries: [Entry]  // one per question, in the order asked
    public private(set) var strays: [Int]     // one per unrelated question: the results shown for it
    public init()
    /// Records the rank of the first of `answers` in `ranking` (best first) and returns it. With no answers the
    /// question counts as not found.
    @discardableResult
    public mutating func add<Item: Hashable>(
        ranking: [Item], answers: Set<Item>, level: RetrievalBenchmark.Level) -> Int?
    public mutating func addUnrelated(shown: Int)
    public mutating func merge(_ other: RankingScore)
    /// The share of questions (of `level`, or all) with an answer among the first `k`; 0 when none were asked.
    public func recall(at k: Int, level: RetrievalBenchmark.Level? = nil) -> Double
    /// The mean of 1 / rank within `depth`, 0 beyond it or when nothing came back; 0 when none were asked.
    public func meanReciprocalRank(level: RetrievalBenchmark.Level? = nil) -> Double
    public var straysPerUnrelatedQuestion: Double      // 0 when none were asked
    public func asked(level: RetrievalBenchmark.Level? = nil) -> Int
}
```

```swift
extension RetrievalBenchmark {
    public struct Question: Hashable, Sendable {
        public var text: String
        public var level: Level
        public var answers: Set<String>       // titles of notes, names of files: any one counts
        public var insideSealed: Bool         // asked inside the sealed space instead of from everywhere
    }

    /// One embedder at one setting.
    public struct Report: Hashable, Sendable {
        public var model: EmbedderStamp?      // nil when the embedder had no model for the questions
        public var settings: Retrieval.MeaningSettings
        public var own: RankingScore          // its own ranking
        public var shown: RankingScore        // as search shows it, with the strays from everywhere
        public var shownInsideSealed: RankingScore   // only the strays, asked inside the sealed space
        public var words: RankingScore        // words alone
        public var cost: Cost?                // nil only in reports made by hand (tests)
    }

    /// What the embedder cost on this Mac while the report was made.
    public struct Cost: Hashable, Sendable {
        public var embeddingTime: Duration    // for `timedPassages` passages, after a batch to load the model
        public var memoryBefore: UInt64?      // bytes when the library's passages started getting vectors
        public var memoryIndexing: UInt64?    // the most while they got them and the timed passages were made
        public var memorySearching: UInt64?   // the most while the questions were asked
    }
    public static let timedPassages: Int      // 1,000
    /// The benchmark's notes' paragraphs cut into passages of the chunker's usual length, repeated to
    /// `timedPassages`.
    static func timingPassages() -> [String]

    public static let questions: [Question]
    public static let unrelatedQuestions: [String]
    public static let depth: Int              // 50
    /// Writes the library into `folder`, indexes it, and reports with the default settings.
    public static func run(
        embedder: any Embedder, extractor: (any TextExtractor)?, in folder: URL, now: Date) async throws -> Report
    /// One indexed copy, a report per setting.
    public static func sweep(
        settings: [Retrieval.MeaningSettings], embedder: any Embedder, extractor: (any TextExtractor)?,
        in folder: URL, now: Date) async throws -> [Report]
    /// What `sweep` tries for each model, the default first.
    public static let settingsGrid: [Retrieval.MeaningSettings]
    public static let strayLimit: Double      // 1: the most strays per unrelated question to be judged at
    /// The best recall@5 as search shows it among `reports` that keep to `strayLimit`; then the higher MRR as
    /// search shows it, fewer strays, the earlier. Nil when none keeps to it.
    public static func best(of reports: [Report]) -> Report?
}

extension RetrievalBenchmark.Report {
    /// The more of `shown`'s and `shownInsideSealed`'s strays per unrelated question.
    public var strays: Double
}

extension Retrieval {
    /// Every note and file the workplace may read, by its closest chunk to `text`, with no threshold.
    public func rankByMeaning(_ text: String, from workplace: Workplace, limit: Int) async throws -> [SearchHit]
}

/// Elenath's own memory as Activity Monitor's Memory column shows it: `task_info`'s `phys_footprint`, behind
/// `#if canImport(Darwin)`; nil elsewhere. The crash check's reading after the files and vectors uses it too.
public enum MemoryFootprint {
    public static func current() -> UInt64?
}

/// The highest of a series of memory readings. Its arithmetic is pure and tested on Linux.
struct PeakMemory: Hashable, Sendable {
    private(set) var highest: UInt64?         // nil until a reading that isn't nil
    mutating func record(_ reading: UInt64?)
    /// Runs `work`, reading `read` before it, every `interval` while it runs (a task beside it), and after it.
    static func measure<T>(
        every interval: Duration, reading read: @escaping @Sendable () -> UInt64?,
        during work: () async throws -> T) async rethrows -> (result: T, highest: UInt64?)
}
```

The diagnostics report prints each system embedder's report with the default settings as lines
(`Report.lines` in the app): recall@1, recall@5 and MRR for each ranking, recall@5 by level, and the strays,
then its cost (`Report.costLine`): the time for the 1,000 passages and the three memory readings. The crash
check runs the diagnostics without the benchmark (`includingBenchmark: false`), since its sweep runs the same one
at every setting: timing each embedder twice took the self-check to its limit. It logs each embedder's cost
once, from the sweep, and checks that the embedder in use keeps Elenath under the quality bar's 400 MB while
indexing and while searching.
The crash check sweeps both embedders over `settingsGrid`, logs every report and the settings each is judged
at, then the questions the embedder in use misses in its own first five with the defaults. Only then does it
check that embedder against a floor just under the runner's first run: at least 50% by its own ranking and 30%
as search shows it in the first five, at most 5 strays per unrelated question. A new model or new settings move
the floor with them.

**The score to beat:** Apple's two embedders on the macOS 27 runner (Xcode 27.2), the first run of this
benchmark (2026-12-21). By each one's own ranking ("plain": not centered):

| Embedder | recall@1 | recall@5 | MRR | recall@5 easy / medium / hard |
|---|---|---|---|---|
| contextual (in use), centered | 29% | 58% | 0.42 | 73% / 42% / 60% |
| contextual, plain | 26% | 49% | 0.36 | 73% / 32% / 43% |
| sentence, centered | 16% | 38% | 0.26 | 40% / 35% / 38% |
| sentence, plain | 13% | 27% | 0.19 | 33% / 32% / 19% |

As search shows it: recall@5, then the strays per unrelated question from everywhere / inside the sealed
space. In bold, the settings each embedder is judged at. Words alone find 4%.

| Settings (centered unless plain) | Contextual | Sentence |
|---|---|---|
| stand-out 2, at least 0.35 (the default) | 34%; 4.0 / 0.1 | 23%; 2.0 / 0.2 |
| stand-out 1.5, at least 0.35 | 49%; 13.8 / 0.2 | 26%; 5.8 / 0.5 |
| stand-out 2.5, at least 0.35 | 24%; 1.1 / 0.1 | 14%; 0.1 / 0.1 |
| stand-out 3, at least 0.35 | 11%; 0.3 / 0.0 | 6%; 0.1 / 0.0 |
| stand-out 2, at least 0.25 | 34%; 4.8 / 0.2 | 24%; 3.5 / 0.5 |
| stand-out 2, at least 0.45 | 32%; 2.5 / 0.0 | **17%; 0.0 / 0.1** |
| stand-out 2, at least 0.55 | **25%; 0.1 / 0.0** | 6%; 0.0 / 0.0 |
| plain, above the background sentences by 0.05 | 23%; 3.5 / 0.1 | 16%; 2.2 / 0.0 |

So a candidate has to beat the contextual embedder: at least 68% in its own first five, an MRR above 0.42,
and at least 25% as search shows it with no more than 0.1 strays. A higher least closeness cuts strays at
less cost than standing out more. The default lets 4 strays through per unrelated question; it is tuned
again with the model that is chosen (6.6).

Their cost on the runner (2026-12-22), from two runs in one crash check (the diagnostics' and the sweep's). The
memory is Elenath's whole footprint, the demo app and its own index included:

| Embedder | 1,000 passages | at most while indexing | at most while searching | app size added |
|---|---|---|---|---|
| contextual (in use) | 73 to 78 s | 305 to 326 MB | 282 to 326 MB | none: part of macOS |
| sentence | 139 to 144 s | 226 to 252 MB | 126 to 220 MB | none: part of macOS |

The runner is a virtual machine, so the user's Mac may well be faster; the diagnostics report measures it there.
With the contextual embedder loaded, Elenath stays 74 MB under the quality bar's 400 MB: a bundled model has to
fit in what Apple's leaves.

### The candidates' tokenizer (phase 6)

A bundled model reads token ids, so Elenath turns text into them itself, in Swift. The four candidates share
one tokenizer: their `tokenizer.json` files have the same normalizer (`BertNormalizer`: clean the text, space
Chinese characters, strip accents, lowercase), pre-tokenizer (`BertPreTokenizer`), WordPiece model (`##` inside
a word, 100 characters at most, `[UNK]`) and template (`[CLS] … [SEP]`), and the same `vocab.txt`: BERT's
uncased vocabulary, 30,522 pieces, SHA-256 `07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3`
(Google's BERT, Apache-2.0). They differ only in prefixes, pooling and length (6.5). So one `WordPieceTokenizer`
serves them all.

The reference is Hugging Face's `tokenizers` 0.23.3, the last 0.x release (1.0 changed its Python API).
Compared with Swift's Unicode data (17.0) over every assigned character, it:

- **reads Unicode as of 8.0:** a character assigned later is never punctuation, an accent, a control or a
  format character, and isn't decomposed. For older characters Swift's categories agree with it, except seven
  that changed since and keep their old category: U+1734 and U+1171E (nonspacing marks then), U+1885, U+1886
  (letters then), U+A9BD (a spacing mark then), U+111C9 and U+166D (punctuation then).
- **removes** U+0000, U+FFFD, and every control, format and private-use character but tab, newline and return,
  before turning whitespace into a space (so U+0085, U+000B and U+000C go, rather than becoming a space).
  Unassigned characters stay.
- **spaces Chinese characters** in U+4E00–9FFF, 3400–4DBF, 20000–2A6DF, 2A700–2B73F, 2B740–2B81F,
  2B920–2CEAF, F900–FAFF and 2F800–2FA1F. The sixth range starts at 2B920 in the reference, not at 2B820 as in
  Google's original.
- **decomposes** (NFD), drops nonspacing marks, then **lowercases one character at a time:** Σ is always σ,
  never ς at the end of a word, and İ is i.
- **splits words** at whitespace, and stands punctuation alone: ASCII's (`$`, `+`, `<`, `=`, `>`, `^`, `|`, `~`
  and the backtick included) and Unicode's. Other symbols (€, °, emoji) stay in their word, so "great🥰" is
  one word that no pieces make up: `[UNK]`.
- **cuts each word** into the longest pieces first, `##` after the first; a word of over 100 characters (Unicode
  scalars, after normalizing), or one with a part no piece matches, is one `[UNK]`. The longest piece is 18
  characters, so no longer match is looked for.
- **cuts a long text** to the model's length by dropping pieces at the end, keeping `[SEP]`.

Text is data: `[SEP]` written in a note is read as its characters, never as the token (the reference is run with
`encode_special_tokens`).

```swift
/// BERT's uncased WordPiece tokenizer, as the reference reads it (internal: the bundled model's embedder uses it).
struct WordPieceTokenizer: Sendable {
    enum LoadError: Error, Equatable {
        case missingPiece(String)           // "[CLS]", "[SEP]", "[UNK]" or "[PAD]" isn't in the vocabulary
    }
    init(vocabulary: String) throws         // one piece a line, its id its line number from 0
    let classID: Int32, separatorID: Int32, unknownID: Int32, paddingID: Int32
    static let maximumWordLength: Int       // 100
    /// `[CLS]`, the text's pieces, `[SEP]`: at most `maximumLength` ids (2 or more).
    func ids(for text: String, maximumLength: Int) -> [Int32]
    /// For the tests: the text as the normalizer leaves it, and its words.
    static func normalized(_ text: String) -> String
    static func words(in normalized: String) -> [String]
}
```

**Checked against the reference:** `ElenathCoreTests/Fixtures/Tokenizer` holds the candidates' `vocab.txt`, with
its license, and `reference.json`: the ids the reference gives for 50 or more texts (accents, punctuation,
symbols, emoji, Chinese, Japanese, Korean, Arabic, Hebrew, Devanagari, Thai, Greek, Turkish, control and format
characters, the characters that changed since Unicode 8.0, words of 100 and 101 characters, a text of over 512
pieces, the candidates' prefixes, a note in Markdown). `scripts/embedding/tokenizer-reference.py` makes it again
from a `tokenizer.json`. The tests read the fixture through `#filePath` (the core's tests have no resources) and
compare every text, whole and cut short. Once, while writing it, 20,000 random texts made of the characters that
matter were compared too.

### The bundled model (phase 6: being built)

A small open-source sentence-embedding model, run with Core AI, takes over search by meaning for English if it
clearly beats Apple's contextual embedder on the benchmark. 6.5 measures the four candidates; the user sees the
table and the pick before anything is switched; 6.6 bundles the one picked. Until then none of this is in the app.
Built so far, in ElenathCore and tested on Linux: a text's role, `SentenceModel` and `SentenceBatches`. Not built:
`CoreAIEmbedder`, the candidates' workflow and their benchmark.

**The candidates**, from Hugging Face, each at a pinned revision whose `model.safetensors` is checked by its
SHA-256 before it is read (HANDOFF.md has the full hashes). All four are BERT encoders with 384-dimensional
vectors and the same vocabulary ("The candidates' tokenizer").

| Model | Revision | License | Layers | Tokens | Pooling | Query prefix | Passage prefix | float32 export |
|---|---|---|---|---|---|---|---|---|
| bge-small-en-v1.5 (BAAI) | `5c38ec7c` | MIT | 12 | 512 | first token | "Represent this sentence for searching relevant passages: " | none | 127 MB |
| snowflake-arctic-embed-s (Snowflake) | `e596f507` | Apache-2.0 | 12 | 512 | first token | the same | none | 127 MB |
| e5-small-v2 (intfloat) | `ffb93f3b` | MIT | 12 | 512 | mean | "query: " | "passage: " | 127 MB |
| all-MiniLM-L6-v2 (sentence-transformers) | `1110a243` | Apache-2.0 | 6 | 256 | mean | none | none | 87 MB |

Float16 weights take about half (bge's: 64 MB).

**The export** (`scripts/embedding/export-candidate.py`; CI runs it, the app never does) wraps the encoder so that
it pools (the first token, or the mean over the mask) and normalizes by itself, and exports it with `torch.export`
and coreai-torch: Python 3.13, torch 2.13.0, transformers 4.57.3, coreai-torch 0.4.4 and coreai-core 1.0.0. It has
one function, `main`:

- inputs `input_ids` and `attention_mask`: int32, shape [batch, length], batch 1 to 64, length 2 to 512. Padding
  is `[PAD]` (id 0) with a mask of 0;
- output `embedding`: float32, shape [batch, 384], each row of length 1.

Checked on Linux with coreai-core's runtime (`scripts/embedding/check-export.py`, 2026-12-23):

- each candidate's float32 export gives sentence-transformers' vectors (cosine 1.000000, to six places) for 40
  short texts and 4 of the model's full length, with its prefixes, one at a time and in a padded batch;
- bge's float16 export, tried on the four shortest texts only, keeps a cosine of at least 0.99997 with them.
  Float16 runs emulated on Linux (7 s for a text of 8 tokens), so it is measured on macOS only.

**An export isn't the same bytes twice.** The weights are, but coreai-core gives functions random suffixes and
names each block of weights with a hash seeded anew at every run (its own comment says so). So a model file is
never rebuilt to be compared. The one picked is committed (6.6), with its license beside it, and the build checks
its SHA-256.

**A text's role** (built). Three of the four read a question differently from a passage, so the embedder is told
which:

```swift
/// What a text is to the model: some read a question and the passages that answer it with different prefixes.
public enum TextRole: Hashable, Sendable {
    case query      // a question: what is searched for
    case passage    // a chunk of a note or file; the background sentences
}
// Embedder: the one requirement that changed. Every caller says which role its texts have.
func vectors(for texts: [String], as role: TextRole, with model: EmbeddingModel) async throws -> [[Float]?]
```

- The indexer embeds passages. `searchByMeaning` and `rankByMeaning` embed the question as a query. The
  background sentences (for centering) and the benchmark's timed passages are passages. `TextRoleTests` holds
  each caller to its role.
- Apple's embedders and `HashingEmbedder` read both roles alike.

**What Elenath knows of a model** (`ElenathCore/Meaning/SentenceModel.swift`, built; pure, tested on Linux):

```swift
public struct SentenceModel: Hashable, Sendable {
    public enum Weights: String, Hashable, Sendable { case float32, float16 }
    public var name: String              // "bge-small-en-v1.5"
    public var source: String            // "BAAI/bge-small-en-v1.5", on Hugging Face
    public var revision: String          // the commit its files come from
    public var license: String           // "MIT" or "Apache-2.0"
    public var queryPrefix: String
    public var passagePrefix: String
    public var maximumTokens: Int        // 512; 256 for all-MiniLM-L6-v2
    public var dimension: Int            // 384
    public static let candidates: [SentenceModel]   // bgeSmall, arcticEmbedSmall, e5Small, miniLM, as in the table
    /// The text as the model reads it in `role`: its prefix, then the text.
    public func text(_ text: String, as role: TextRole) -> String
    /// `<name>-<weights>-<the digest's first 12 hex digits>`, at `stampRevision` (1).
    public func stamp(weights: Weights, digest: String) -> EmbedderStamp
    public static let stampRevision: Int
}
```

The prefixes are the ones each model card asks for: bge's and arctic's instruction before a question (arctic's
sentence-transformers configuration names it; bge's card suggests it for finding passages), e5's "query: " and
"passage: ". A prefix counts towards the model's length: the end of a long text is left out, never the prefix.

**The embedder** (`CoreAIEmbedder`, behind `#if canImport(CoreAI)`):

```swift
public actor CoreAIEmbedder: Embedder {
    /// `file`: the exported .aimodel (in the app, what Xcode makes of it; 6.6). `digest`: its SHA-256, as below.
    /// `vocabulary`: the candidates' vocab.txt.
    public init(model: SentenceModel, weights: SentenceModel.Weights, file: URL, digest: String, vocabulary: URL)
    /// One model, for Latin script; none once loading has failed.
    public func models() async -> [EmbeddingModel]
    public func vectors(for texts: [String], as role: TextRole, with model: EmbeddingModel) async throws -> [[Float]?]
    public func rest() async
    /// For the diagnostics: not loaded yet, loaded (with which options, in how long), or failed (type and code).
    public func loadState() -> LoadState
    public static let idleBeforeUnloading: Duration   // a minute
}
```

- **The stamp** is `<name>-<weights>-<first 12 hex digits of the digest>`, at revision 1. The revision goes up
  when the way Elenath reads the model changes (prefixes, the tokenizer). Either change makes the index rebuild
  the vectors once, as a macOS update does for Apple's models, while keyword search keeps working.
- **The digest** of an `.aimodel` (a folder: `main.hash`, `main.mlirb`, `metadata.json`) is the SHA-256 of what
  `shasum -a 256` prints for its files, sorted by relative path: a build script works it out the same way.
- **Loading** waits for the first texts:
  - `AIModel(contentsOf:options: .default)` specializes the model for the Mac, with all its compute units, and
    the system caches that for Elenath (`AIModelCache.default`, "scoped to your app bundle"; where it keeps it
    on disk is the system's business and is **UNVERIFIED**);
  - `loadFunction(named: "main")`, whose descriptor is checked against the export's (names, int32 in, float32
    out, the dimension);
  - if `.default` fails, `.cpuOnly` is tried once.
  - If that fails too, the failure is kept until Elenath quits. `models()` is then empty, so passages wait
    (counted as "for a model not on this Mac yet"), and search keeps to words and to what was already embedded.
    The diagnostics report names the failure by type, case and code only.
- **Reading** (`SentenceBatches`, built; pure, tested on Linux, plans the batches and checks what comes back;
  `CoreAIEmbedder` runs them):
  - each text gets its role's prefix and becomes ids (`WordPieceTokenizer`, cut to `maximumTokens`); a text that
    is empty or only white space is in no batch and gives nil;
  - texts run in batches of at most 16 (the indexer's batch), sorted by length within a call (texts of one length
    keep the call's order, so the same texts make the same batches), each padded with `[PAD]` and a mask of 0 to
    its longest row; the vectors come back in the caller's order;
  - inputs are made with `NDArray(scalars:shape:)`, and the output is read with `view(as: Float.self)`;
  - a vector with a value that isn't finite, or whose length is outside 0.99 to 1.01, is nil (its chunk is then
    one the model can't read). The others are normalized again;
  - output that doesn't fit its batches (another count of batches or of floats) throws
    `SentenceBatches.Mismatch`: the call fails, and the indexer tries those passages again in a later pass.
- **Unloading:** the model and its function are let go after `idleBeforeUnloading` without use, whoever used it
  last: every call starts the wait again, and so does `rest()`. The next call loads it from the cache, without
  specializing it again.
- **Off the main thread:** an actor, called by the indexer and `Retrieval` only. A batch in flight doesn't hold up
  quitting, which waits for the disk only.
- **No network:** the model is a file in the app, and Core AI needs nothing else.
- **Other scripts:** the candidates read English. Whether Apple's contextual embedder keeps reading text in other
  scripts beside the bundled model is decided with the pick (6.6), since the settings would then serve two models.

**Measuring the candidates (6.5):**

- **A workflow of its own,** `.github/workflows/candidates.yml`, on `xcode-27`. It is read-only (`contents:
  read`), its actions are pinned, and it runs only when the export scripts (`scripts/embedding/**`), the
  embedder's Swift files or the workflow itself change. It isn't a required check. It:
  1. installs the export's packages at pinned versions, with their hashes (`scripts/embedding/requirements.txt`);
  2. takes each candidate's files at its revision and checks `model.safetensors` by its SHA-256;
  3. exports each in float32 and float16;
  4. runs `CandidateBenchmarkTests` with `TEST_RUNNER_ELENATH_CANDIDATES` set to the folder of exports
     (`xcodebuild` hands a `TEST_RUNNER_` variable to the tests without its prefix);
  5. uploads the report as an artifact. Nothing is committed or pushed.
- **`CandidateBenchmarkTests`** (in ElenathCoreTests, macOS only) does nothing unless `ELENATH_CANDIDATES` names a
  folder, so the usual CI never runs it.
  - For each export there, with its `SentenceModel`, it runs `RetrievalBenchmark.sweep` over `settingsGrid` with
    a `CoreAIEmbedder`, and Apple's contextual embedder in the same run as the control.
  - The cost comes with each: the time for 1,000 passages, and the test process's memory. That memory compares
    the models with each other; Elenath's own is measured in 6.6.
  - It prints every report and a table. It fails only when an export loads with neither option: a low score is
    a result, not a failure.
- **The table for the user:** each candidate in float32 and float16, beside Apple's two:
  - recall@1, recall@5 and MRR by its own ranking (centered and plain);
  - recall@5 as search shows it at its best settings, and its strays;
  - the time for 1,000 passages, and memory while indexing and while searching;
  - the app size it adds (the export, plus the vocabulary's 231 KB);
  - which options it loaded with.

  The runner is a virtual machine: its times compare the models with each other, not with the user's Mac, where
  the diagnostics measure them (6.7).
- **The pick** follows the rule in "The score to beat", fixed before any candidate is measured:
  - a candidate needs at least 68% by its own ranking in the first five, an MRR above 0.42, and at least 25% as
    search shows it at its best settings, with no more than 0.1 strays per unrelated question;
  - of those that pass, the most recall@5 as search shows it wins, then the higher MRR, then the less memory;
  - its float16 weights are picked over float32 when, by its own ranking, they miss at most one more question in
    the first five and their MRR is within 0.01;
  - if none passes, Apple's contextual embedder stays.

  The table and the pick go to the user, and nothing is switched before they say yes. If the pick then keeps
  Elenath over 400 MB in the crash check (6.6), the next one is taken, and the user is told.

**Then 6.6, with the model picked:** the `.aimodel` and its license are committed; a build phase checks its
SHA-256 before Xcode compiles it (the Metal Toolchain is downloaded once and cached in CI); the app uses
`CoreAIEmbedder`, and the index rebuilds once by the stamp; the settings and Related are tuned again on the
benchmark; vectors move into one block of memory; the README and the About window carry the model's license.

### PDFs, pictures and event files

```swift
/// What a file's text is read as, by its extension; nil for every other file (found by its name only).
public enum FileTextKind: String, Hashable, Sendable {
    case pdf          // .pdf: PDFKit's text by page, Vision for pages that have none (scans)
    case picture      // .png .jpg .jpeg .heic .heif .tif .tiff .gif .bmp .webp: Vision text recognition
    case plainText    // .txt .text .csv .tsv, and .md/.markdown where they aren't notes: read as UTF-8
    public init?(fileName: String)
}
public enum FileTextLimits {
    public static let maximumPages = 200                    // a PDF's first 200 pages
    public static let maximumTextBytes = 4 * 1024 * 1024    // of text per file, as NoteLimits reads of a note
    public static let maximumScannedPages = 20              // pages without text that are recognized
    public static let maximumPicturePixels = 100_000_000    // larger pictures aren't read
    public static let decodedSide = 3_000                   // pictures and scans are decoded at most this large
    public static let minimumTextHeight: Float = 0.005      // text down to 1/200 of the height is recognized
    public static let timeout: Duration = .seconds(120)     // a reading that takes longer is given up for now
    public static let maximumAttempts = 3                   // readings started and never finished, then no more
}
/// A file's text: one entry per PDF page, one for a picture or a text file.
public struct ExtractedText: Hashable, Sendable {
    public var pages: [String]
    public var isPaged: Bool        // a PDF: chunks and hits carry their page
}
/// Reads PDFs and pictures. The real one is `SystemTextExtractor`; tests use a fake. Plain text is read by
/// the indexer itself, on every platform.
public protocol TextExtractor: Sendable {
    /// Nil when the file can't be read as `kind`: not a PDF it can open, locked, broken, too large.
    func text(of url: URL, kind: FileTextKind) async throws -> ExtractedText?
}
// Indexer
public func setTextExtractor(_ extractor: (any TextExtractor)?)
@discardableResult public func readFiles(_ container: Container) async throws -> Int   // how many were read
@discardableResult public func readAllFiles() async -> Int
```

- **`SystemTextExtractor`** sits behind `#if canImport(PDFKit) && canImport(Vision)`. PDFKit is imported by
  class only (`import class PDFKit.PDFDocument`), because the module brings AppKit along. A page's text is
  `PDFPage.string`; a page without any is drawn with Core Graphics at the size `PageRaster.size` works out (its
  longer side 3,000 pixels, never past `decodedSide`, nothing for a box that isn't a finite size) and recognized
  with Vision's `RecognizeTextRequest` (accurate, language correction, languages detected; when that fails, the
  Mac's own languages, then the fast level), for at most `maximumScannedPages` pages. Every request looks for
  text down to `minimumTextHeight` of the height: Vision's default (1/32) skips body text on a whole page, which
  is about 1/100 of a page's height. A picture's header is read with ImageIO first: over `maximumPicturePixels` it
  isn't decoded; otherwise it is decoded as a thumbnail at most `decodedSide` large, turned upright, and
  recognized. The work runs on a utility queue, never on the caller's thread.
- **Files in a container's folder**, attachments included, are rows of `files` (origin "folder"). The
  walk now goes into each folder's `Attachments` (`FolderListing.attachments`), never into board packages. A
  document package (a folder Finder shows as one document: a Keynote file, an RTFD; `FileInfo.isPackage`, by
  the system or by its extension) is one file, in folders and in attachments. A folder that can't be listed
  (no permission) is skipped, and what the index knew of it stays, while the rest of the space is indexed.
- **Event files** are rows of their home space's `files` (origin "event"): their path is relative to the
  calendar folder, their folder is the home's folder, and they keep their occurrence. So the home space's
  seal applies to them, through `Reach`, like to anything else in it.

  ```swift
  public struct EventFolderHome: Hashable, Sendable {
      public var occurrence: EventLink
      public var folder: ItemPath       // relative to the calendar folder: "2026-11-16/14.00 Physics Lecture"
      public var space: SpaceID
      public var homeFolder: ItemPath   // a search narrowed to this folder finds the event's files
  }
  // CalendarReach
  /// Where each event folder's files are indexed: the space of its event's home. Folders of events without a
  /// home, with a home that can't be used, or that no event claims, are left out: indexed nowhere.
  public func indexedHomes(of folders: [Occurrence.ID: URL], in document: CalendarDocument,
                           calendarFolder: URL) -> [EventFolderHome]
  /// The space each event's files may be found in now, by event: Retrieval asks for it at every query.
  public func eventHomeSpaces(in document: CalendarDocument) -> [UUID: SpaceID]
  // Indexer
  /// Which event folders are indexed, and where. Folders that left a space are removed from it before any
  /// other is added, and each space's event files are listed again (also at every refresh); without
  /// `relisting`, a space whose folders are the same as before isn't listed again.
  public func setEventFolders(_ folders: [EventFolderHome], relisting: Bool = true) async
  // Retrieval
  public init(indexDirectory: URL, spaces: @escaping @Sendable () async -> [Space],
              eventHomes: @escaping @Sendable () async -> [UUID: SpaceID]? = { nil })
  ```

  The app calls `EventFolders.markedFolders()` (or `knownFolders()`, from the kept day-folder scans, after an
  edit that moved no file), then `indexedHomes`, then `setEventFolders`, whenever the calendar, a subject's home
  or an event folder changes. Until it has, a refresh leaves event files as they are. **At every query**,
  `Retrieval` keeps an event file only in the space that is its event's home at that moment (`eventHomes`, which
  the app answers from the open calendar): a file whose home moved into a sealed space is found nowhere outside
  it at once, before the index has moved it, and without a calendar no event file is found anywhere.
- **Reading, a file at a time** (`Indexer.readFiles(_:)`, `readAllFiles()`), after the walk and before the
  vectors, the oldest row first. A file's reading is counted in the database before it starts: a file whose
  reading was started `maximumAttempts` times and never finished (a crash, or the time running out) is not
  tried again until it changes, so a hostile PDF can't crash Elenath at every launch. A reading that takes
  longer than `FileTextLimits.timeout` (two minutes) is given up for now and tried again in a later pass; one
  stopped by cancellation (a quit) gives its attempt back. The wait ends at once when the pass is cancelled
  (`withDeadline`), and a framework call that doesn't notice finishes unwaited for. A file whose contents are in
  iCloud only (`FileInfo.isEvicted`, the "dataless" flag) waits, without an attempt, until it is downloaded:
  reading it would download it, and fail offline. The file must have the size and date its row has, before and
  after its reading, and its row must not have changed meanwhile, else what was read is thrown away and the next
  refresh has it read again. Plain text is read without an extractor; PDFs and pictures wait for one. Pauses
  like every pass, and other passes run between files.
- **Incremental:** a file's text is read again only when its size or date changed; a file that left keeps
  nothing behind.

### File text in the index (schema 5)

```sql
files(id, origin, path, path_key, name_key, folder_key, is_folder, modified, byte_count, event,
      text_state, attempts)          -- UNIQUE(origin, path_key); text_state: NULL to read, 1 read, 2 none, 3 failed
file_pages(id, file, page)           -- one row per page of text (page is NULL for a picture or a text file)
file_text USING fts5(body)           -- rowid = file_pages.id, words
file_trigram USING fts5(body, tokenize = 'trigram', content = '')   -- substrings, as for notes
chunks(..., note, file, page, ...)   -- a chunk is a note's or a file's
```

- **Search** finds a file by the words of one of its pages (FTS5, best page per file), then, when words find
  little, by substrings, then by its name. A hit for a file says its page (`SearchHit.page`); a hit for an
  event file is `.eventFile(container, occurrence, path)` and opens the event's folder. The filters apply: a
  folder to the file's folder (an event file's home folder), dates to its date; a tag or a kind leaves files
  out.
- **Meaning search and related** compare file chunks like note chunks, best chunk per file.
  `related(to:from:limit:)` returns `SearchHit`s, notes and files, leaving out the note, the notes it links to
  or that link to it, and the files it links to or embeds.
- **The leak tests** plant each marker in a PDF's pages, in a picture in `Attachments`, and in an event file
  of an event homed in each space, with the fake extractor; the event of no home has its own word, which no
  query may ever return.

### In the app (`AppModel+Meaning`)

- **Started with the library:** the indexer gets `SystemTextExtractor` and `MeaningEmbedders.inUse()` (the
  contextual embedder), retrieval the same embedder. After the first refresh, and after every save, refresh and
  rebuild, one background pass, at utility priority, reads the files that wait (`readAllFiles`) and makes the
  missing vectors (`embedAll`); asked again while it runs, it runs once more afterwards. A pass that read files
  bumps `contentRevision` (lists ask again); one that read files or made vectors bumps `meaningRevision`
  (Related asks again). While passages wait for a model macOS hasn't delivered yet, it looks again after 30
  seconds, then twice as long each time, at most every ten minutes.
- **Event files:** `CalendarModel.eventFilesMayHaveChanged` is called when the events or the homes are set
  (any path: open, reload, edit, undo) and when `FilesController` sees an event folder change. The app then
  works out `CalendarReach.indexedHomes` from `EventFolders.markedFolders()` and calls `setEventFolders` at once,
  one at a time and once more if asked meanwhile, never after a pause: a file whose event moved into a sealed
  space leaves the open one first.
- **Search** runs `search` and shows it, then `searchByMeaning` with those keyword hits and shows that if it
  differs. **Related** (`related(to:from:limit:)` from the note's own container's workplace) loads after the
  backlinks, and again on `meaningRevision`.
- **Link completion** (`LinkCompletionList`, in the core) sorts the titles once per link context, off the main
  thread; each keystroke after "[[" is one pass that stops when it has enough. The link context itself is built
  again only when notes are added, moved or removed (`SpaceIndex.pathsVersion`), not at every write.
- **Quitting** waits for edits to reach the disk, never for the index.
- **Diagnostics** runs `RetrievalBenchmark` with both system embedders and the real extractor on a copy of the
  demo library in a temporary folder, and reports the models by script and the file counts; errors are named by
  type, case and code only (`ErrorSummary`), never by a message that could hold a path. The crash check runs it
  too, without the benchmark (its sweep runs that), and reports the app's memory footprint after reading files and
  making vectors (failing over 400 MB).

## Later phases

Their contracts are written before each phase starts.

| Phase | Adds |
|---|---|
| 7. Nano bot | `BotModel`, the job pipelines, proposals, the activity log, learning, the self-test, the calendar tools |
| 8. Boards and charts | the board package, canvas geometry, chart blocks |
| 9. Goals | goal pages, the Spark and Review jobs |
| 10. The Sky | the cached layout, the list for VoiceOver |
| 11. Polish | the accessibility pass, 1.0.0 made ready |
| After 1.0 | frames |
