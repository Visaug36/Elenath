import AppKit
import ElenathCore
import Foundation
import Observation

/// Where the app is in opening its library folder. `MainView` shows one screen per state.
enum LibraryState: Equatable {
    /// First launch: no folder chosen yet.
    case needsFolder
    case loading
    case ready
    /// The bookmark is broken or the folder is gone (moved, deleted, drive unplugged): "Locate or choose
    /// folder". Elenath never starts an empty library from here.
    case folderMissing(path: String)
    /// The folder exists but has no library.json and nothing to recover it from.
    case noLibrary(path: String)
    /// library.json is damaged and couldn't be recovered, or it can't be read just now.
    case unreadable(path: String, message: String)
}

/// What the detail area shows.
enum Route: Hashable {
    case today
    case inbox
    /// The calendar (`CalendarModel`), from 0.2.
    case calendar
    /// A space (the root path) or a folder inside a space or the Inbox.
    case folder(Container, ItemPath)
    /// The notes with a tag, as seen from a workplace.
    case tag(String, Workplace)
    case note(NoteRef)
    /// The results for `AppModel.searchText`.
    case search
}

/// Everything that works on the open library. All of them are actors, so the main thread never waits
/// for the disk or the index.
struct LibraryServices: Sendable {
    let catalog: LibraryCatalog
    let notes: NoteStore
    let indexer: Indexer
    let retrieval: Retrieval
    let importer: Importer
    let root: URL
    let support: FolderAccess.SupportFolders
}

/// The app's state: the open library, where the user is in it, and what the sidebar shows. Injected once
/// with `.environment(model)`.
///
/// - Everything that touches the disk or the index runs on the actors in `LibraryServices`. The model
///   only holds what the views draw.
/// - `contentRevision` goes up whenever notes may have changed (a save, an import, a change in Finder),
///   and the views that list notes ask again.
/// - Changes register Undo with the main window's undo manager (see `AppModel+Notes.swift`).
@Observable @MainActor
final class AppModel {
    // MARK: - Library

    private(set) var state: LibraryState = .loading
    private(set) var spaces: [Space] = [] {
        didSet {
            if spaces != oldValue {
                calendar.spacesChanged(spaces)
            }
        }
    }
    /// The calendar, which moved in from Ithil. It opens and closes with the library.
    let calendar: CalendarModel
    /// The library was written by a newer Elenath: shown, never changed.
    private(set) var isReadOnly = false
    /// The library folder, while `.ready`.
    private(set) var rootURL: URL? = nil
    private(set) var libraryID: LibraryID? = nil
    private(set) var services: LibraryServices? = nil
    let isDemo: Bool
    let timeSource: any TimeSource

    /// Set after a settings file was restored, or a space was sealed because its settings couldn't be
    /// read; the UI shows an alert, then sets nil.
    var recoveryNotice: String? = nil
    /// Why the folder the user just chose can't be used; the UI shows an alert, then sets nil.
    var folderError: String? = nil
    /// Why something the user asked for couldn't be done; the UI shows an alert, then sets nil.
    var operationError: String? = nil
    /// How the saved folder's bookmark resolved at launch, for the diagnostics report.
    private(set) var bookmarkStatus: String = "not used"
    /// While the library is being moved to another folder, nothing may change.
    var isMovingLibrary = false {
        didSet { calendar.isMovingLibrary = isMovingLibrary }
    }

    // MARK: - Navigation

    private(set) var route: Route = .today
    private(set) var backStack: [Route] = []
    private(set) var forwardStack: [Route] = []
    /// The workplace a search was started from: what it may read.
    private(set) var searchOrigin: Workplace = .everywhere
    /// The toolbar search field. While it has text, the detail shows results.
    var searchText = "" {
        didSet { searchTextChanged() }
    }
    /// The words to select in the note that opens next: a search result opens at its first match.
    var pendingHighlight: [String] = []
    /// The passage the next note shown opens at (`open(_:atPassage:)`).
    var pendingPassage: NSRange?
    /// ⌘O.
    var isJumpPanelShown = false
    /// The sheet for a new space or for editing one.
    var spaceSheet: SpaceSheetRequest? = nil
    /// A new note whose title should be selected when its editor appears.
    var pendingTitleFocus: NoteRef? = nil
    /// Set by a `-demo` screenshot run: the main window opens the Settings window.
    var demoOpensSettings = false

    // MARK: - What the sidebar shows

    private(set) var inboxCount = 0
    /// The folders of each space, by path. A sealed space's are known only while working inside it.
    private(set) var folders: [SpaceID: [ItemPath]] = [:]
    /// The tags the current workplace may see.
    private(set) var tags: [TagCount] = []
    /// Goes up whenever notes may have changed. Views that list notes ask again.
    private(set) var contentRevision = 0
    /// Goes up when the background pass made vectors: what Related asks again on. Not at every save, since a
    /// save keeps the vectors of what it didn't change and Related would read every vector of the space again.
    var meaningRevision = 0
    private(set) var isIndexing = false

    // MARK: - Meaning (AppModel+Meaning)

    /// What reading files and finding meaning still have to do, as last counted.
    var indexBacklog = IndexBacklog()
    /// The user paused reading files and finding meaning (Settings › Files).
    var isIndexingPausedByUser = false
    /// The Mac is in Low Power Mode, which pauses them too.
    var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The scripts the embedder has a model for on this Mac, once asked; empty when search finds words only.
    var meaningScripts: [String]? = nil
    /// The calendar's event folders, for working out which event files the index holds; set by `ElenathApp`.
    @ObservationIgnored var eventFolders: (@MainActor () -> EventFolders?)? = nil
    @ObservationIgnored var backgroundIndexing: Task<Void, Never>?
    @ObservationIgnored var backgroundIndexingAgain = false
    @ObservationIgnored var eventFolderTask: Task<Void, Never>?
    @ObservationIgnored var eventFoldersAgain = false
    /// Whether an event folder's files may have changed since the event folders were last given to the index.
    @ObservationIgnored var eventFolderContentsChanged = true
    @ObservationIgnored var powerObserver: (any NSObjectProtocol)?
    /// Looks again for an embedding model while passages wait for one, at growing intervals.
    @ObservationIgnored var modelRetry: Task<Void, Never>?
    @ObservationIgnored var modelRetryDelay: Duration = .seconds(30)

    // MARK: - Editing and importing

    /// The note that is open, while `route` is a note.
    private(set) var session: EditorSession? = nil
    var importStatus: ImportStatus? = nil
    @ObservationIgnored var importTask: Task<Void, Never>?
    @ObservationIgnored var importDismissal: Task<Void, Never>?
    /// Notes renamed or moved outside Elenath whose links can be updated, by the container they moved in.
    /// The banner at the foot of the window shows one the current workplace may read about.
    var linkRepairOffers: [Container: LinkRepairOffer] = [:]
    /// Places Elenath's own steps just wrote to: a move the index sees there is Elenath's, not Finder's.
    @ObservationIgnored var ownChanges: [OwnChange] = []
    /// Edits that couldn't be saved before Elenath last closed, kept in its Recovery folder: an alert offers
    /// to put them in the Inbox.
    var recoveredEdits: [RecoveryFolder.Copy] = []
    /// How many of Elenath's own steps are running. The watcher's changes wait for them, so a rename
    /// Elenath made is never taken for one made in Finder.
    @ObservationIgnored var stepsInFlight = 0
    /// The step that was started last. Each step waits for the one before it, so steps never overlap:
    /// not when an undo group holds several, and not when ⌘Z is pressed again before the last undo is done.
    @ObservationIgnored var lastStep: Task<Void, Never>?

    /// The main window's undo manager; `MainView` sets it from `@Environment(\.undoManager)`.
    @ObservationIgnored weak var undoManager: UndoManager?

    // MARK: - Private state

    let settings: AppSettings
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let support: FolderAccess.SupportFolders
    @ObservationIgnored private var hasStarted = false
    /// Bumped by every attempt to open a folder; results of older attempts are dropped.
    @ObservationIgnored private var loadGeneration = 0
    /// Bumped whenever a library opens; work started for an earlier library is dropped.
    @ObservationIgnored private(set) var librarySession = 0
    @ObservationIgnored private var sidebarGeneration = 0
    /// The workplace the sidebar's tags and sealed folders were last read for.
    @ObservationIgnored private var sidebarWorkplace: Workplace = .everywhere
    @ObservationIgnored private var savedFolder: SavedFolder?
    /// The folder of the last open attempt, for "Start a New Library Here".
    @ObservationIgnored private var attemptedRoot: URL?
    @ObservationIgnored private var attemptedSupport: FolderAccess.SupportFolders?
    /// The folder whose security scope was entered from a bookmark.
    @ObservationIgnored private var accessedFolder: URL?
    @ObservationIgnored private var watcher: LibraryWatcher?
    @ObservationIgnored private var watchedRootPath: String?
    @ObservationIgnored private var pendingChange = LibraryChange()
    @ObservationIgnored private var changeTask: Task<Void, Never>?
    /// Notes that were closed and are still being saved.
    @ObservationIgnored private var closingSessions: [EditorSession] = []
    private nonisolated static let log = CoreLog(category: "AppModel")

    /// A `-demo` screenshot of onboarding: no library is opened.
    @ObservationIgnored private let showsOnboardingScene: Bool

    init(options: LaunchOptions, settings: AppSettings, defaults: UserDefaults) {
        isDemo = options.isDemo
        showsOnboardingScene = options.demoScene.screen == .onboarding
        timeSource = options.timeSource
        self.settings = settings
        self.defaults = defaults
        support = .standard
        calendar = CalendarModel(options: options, settings: settings, defaults: defaults)
    }

    /// Opens the library: the demo folder, the saved folder, or `.needsFolder`. Call once at launch;
    /// later calls do nothing.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        connectCalendar()
        if isDemo, showsOnboardingScene {
            state = .needsFolder
        } else if isDemo {
            openDemoLibrary()
        } else if let saved = SavedFolder.load(from: defaults) {
            savedFolder = saved
            openSavedFolder(saved)
        } else {
            state = .needsFolder
        }
    }

    /// Whether the library can be changed right now.
    var canEdit: Bool { state == .ready && !isReadOnly && !isMovingLibrary }

    /// Whether things can be changed in a container: not in a read-only library or space.
    func canEdit(_ container: Container) -> Bool {
        guard canEdit else { return false }
        if case .space(let id) = container {
            return space(id).map { !$0.isReadOnly } ?? false
        }
        return true
    }

    func space(_ id: SpaceID) -> Space? {
        spaces.first { $0.id == id }
    }

    /// The space a container is, when it is one.
    func space(of container: Container) -> Space? {
        if case .space(let id) = container {
            return space(id)
        }
        return nil
    }

    // MARK: - Navigation

    /// Where the user is working: what search, links and suggestions may read.
    var workplace: Workplace {
        switch route {
        case .today: .everywhere
        case .inbox: .inbox
        case .calendar: calendar.workplace
        case .folder(let container, _): Reach.workplace(of: container)
        case .tag(_, let workplace): workplace
        case .note(let note): Reach.workplace(of: note.container)
        case .search: searchOrigin
        }
    }

    /// Where new things go, from what is open: the folder shown, the folder of the note shown, or the
    /// Inbox.
    var currentPlace: (container: Container, folder: ItemPath) {
        switch route {
        case .folder(let container, let folder): (container, folder)
        case .note(let note): (note.container, note.path.folder)
        case .today, .inbox, .calendar, .tag, .search: (.inbox, .root)
        }
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    /// Shows something, remembering where the user came from.
    func go(to destination: Route) {
        guard destination != route else { return }
        backStack.append(route)
        if backStack.count > 200 {
            backStack.removeFirst(backStack.count - 200)
        }
        forwardStack.removeAll()
        setRoute(destination)
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(route)
        setRoute(previous)
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(route)
        setRoute(next)
    }

    /// Opens a note. `highlighting` selects the first of those words in it.
    func open(_ note: NoteRef, highlighting terms: [String] = []) {
        pendingHighlight = terms
        pendingPassage = nil
        go(to: .note(note))
    }

    /// Opens a note at a passage (a range of its body, as the index chunked it): its first line is selected and
    /// the passage shown. What a result found by meaning alone opens at, since no word of it matched.
    func open(_ note: NoteRef, atPassage range: NSRange) {
        pendingHighlight = []
        pendingPassage = range
        go(to: .note(note))
    }

    /// Every place that named `old` now names `new`: after a rename or a move.
    func replaceInNavigation(_ old: Route, with new: Route) {
        backStack = backStack.map { $0 == old ? new : $0 }
        forwardStack = forwardStack.map { $0 == old ? new : $0 }
        if route == old {
            route = new
        }
    }

    /// Takes a place that no longer exists out of the history, and leaves it if it is showing.
    func removeFromNavigation(where isGone: (Route) -> Bool) {
        backStack.removeAll(where: isGone)
        forwardStack.removeAll(where: isGone)
        if isGone(route) {
            setRoute(backStack.popLast() ?? .today)
        }
    }

    func requestTitleFocus(for note: NoteRef) {
        pendingTitleFocus = note
    }

    private func setRoute(_ destination: Route) {
        route = destination
        if case .note(let note) = destination {
            if session?.ref != note {
                closeSession()
                let session = EditorSession(ref: note, model: self)
                self.session = session
                session.load()
            }
        } else {
            closeSession()
        }
        if route != .search, !searchText.isEmpty, backStack.last != .search {
            // Leaving the results by other means than opening one ends the search.
            searchText = ""
        }
        workplaceMayHaveChanged()
    }

    /// The sidebar's tags and folders follow the workplace: after a new route, and when the calendar starts
    /// working inside a space or everywhere again (its workplace is the window's while it is shown).
    func workplaceMayHaveChanged() {
        if workplace != sidebarWorkplace {
            refreshSidebar()
        }
    }

    private func searchTextChanged() {
        let isSearching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isSearching, route != .search {
            searchOrigin = workplace
            go(to: .search)
        } else if !isSearching, route == .search {
            goBack()
        }
    }

    // MARK: - The open note

    private func closeSession() {
        guard let closing = session else { return }
        // Now, while its text view is still there: SwiftUI takes the view down before the save below runs.
        closing.captureText()
        session = nil
        closingSessions.append(closing)
        Task {
            await closing.close()
            closingSessions.removeAll { $0 === closing }
        }
    }

    /// The session follows its note to a new place: after a rename, a move, or a conflict copy.
    func sessionMoved(from old: NoteRef, to new: NoteRef) {
        replaceInNavigation(.note(old), with: .note(new))
    }

    /// Whether an edit hasn't reached the disk yet: the open note's, or one of a note being closed. A closed
    /// note whose edits are on disk doesn't count while it is indexed, so quitting never waits for the index.
    var hasPendingSaves: Bool {
        (session?.hasUnsavedChanges ?? false) || closingSessions.contains { $0.hasUnsavedChanges }
    }

    /// Saves what is open and waits until every edit is on disk, or until `timeout` passes. Indexing
    /// isn't waited for: the index catches up at the next launch.
    func finishPendingSaves(timeout: Duration) async {
        let deadline = ContinuousClock.now + timeout
        if let session {
            Task {
                await session.saveEverything(tellsUser: false)
            }
        }
        while hasPendingSaves, ContinuousClock.now < deadline {
            do {
                try await Task.sleep(for: .milliseconds(20))
            } catch {
                return
            }
        }
    }

    // MARK: - Content

    /// Notes may have changed: lists ask again and the sidebar's numbers are refreshed.
    func contentChanged() {
        contentRevision += 1
        refreshSidebar()
    }

    /// Indexes the given notes again after Elenath changed them, then lets the views know.
    func noteChanged(_ notes: [NoteRef]) async {
        guard let services else { return }
        var byContainer: [Container: [ItemPath]] = [:]
        for note in notes {
            byContainer[note.container, default: []].append(note.path)
        }
        for (container, paths) in byContainer {
            do {
                try await services.indexer.update(paths, in: container)
            } catch {
                AppModel.log.error("Could not index a saved note", private: String(describing: error))
            }
        }
        contentChanged()
        scheduleBackgroundIndexing()
    }

    /// Looks at a container's folder again after files or folders came or went.
    func containerChanged(_ containers: Set<Container>) async {
        guard let services else { return }
        for container in containers {
            do {
                try await services.indexer.refresh(container)
            } catch {
                AppModel.log.error("Could not refresh a container's index", private: String(describing: error))
            }
        }
        contentChanged()
        scheduleBackgroundIndexing()
    }

    func refreshSidebar() {
        guard let services, state == .ready else { return }
        sidebarGeneration += 1
        let generation = sidebarGeneration
        let workplace = workplace
        if workplace != sidebarWorkplace {
            // What was read for another workplace may be a sealed space's: it goes at once, before the lists
            // for this one arrive.
            tags = []
            folders = folders.filter { id, _ in self.space(id)?.isSealed != true }
            sidebarWorkplace = workplace
        }
        Task {
            let count = (try? await services.retrieval.inboxCount()) ?? 0
            var folders: [SpaceID: [ItemPath]] = [:]
            for destination in await services.retrieval.filingDestinations() {
                folders[destination.space] = destination.folders
            }
            // A sealed space's folders are known only from inside it.
            if case .space(let id) = workplace, self.space(id)?.isSealed == true {
                folders[id] = (try? await services.retrieval.folders(of: .space(id), from: workplace)) ?? []
            }
            let tags = (try? await services.retrieval.tags(from: workplace)) ?? []
            guard generation == sidebarGeneration else { return }
            self.inboxCount = count
            self.folders = folders
            self.tags = tags
        }
    }

    /// Shows a failure to the user.
    func report(_ error: any Error) {
        if error is CancellationError {
            return
        }
        AppModel.log.error("An operation failed", private: String(describing: error))
        operationError = LibraryMessages.operationFailed(error)
    }

    /// Shows the user why a change to the library failed. When a settings file was changed outside Elenath, the library
    /// is read again first: until then no change to it is saved, and the user makes theirs again in what it says now.
    /// One from a newer version takes no change, and is shown as it is, too.
    func changeFailed(_ error: any Error) async {
        let refusal = error as? DocumentStoreError
        if refusal == .changedOnDisk || refusal == .readOnly {
            await reloadSpaces()
        }
        report(error)
    }

    var showsRecoveryNotice: Bool {
        get { recoveryNotice != nil }
        set {
            if !newValue {
                recoveryNotice = nil
            }
        }
    }

    var showsFolderError: Bool {
        get { folderError != nil }
        set {
            if !newValue {
                folderError = nil
            }
        }
    }

    var showsOperationError: Bool {
        get { operationError != nil }
        set {
            if !newValue {
                operationError = nil
            }
        }
    }

    // MARK: - Spaces

    /// Reads the spaces again after one was added, changed or removed, in Elenath or in Finder. What Elenath changed
    /// shows also when library.json can't be read: a seal counts from the moment it is saved.
    func reloadSpaces() async {
        guard let services, state == .ready else { return }
        let session = librarySession
        do {
            let snapshot = try await services.catalog.open()
            // Another library can be open by now, and nothing of this one belongs to it.
            guard session == librarySession else { return }
            apply(snapshot)
        } catch DocumentStoreError.missing {
            guard session == librarySession else { return }
            // The library folder itself is gone.
            let path = services.root.path
            closeLibrary()
            state = .folderMissing(path: path)
        } catch {
            AppModel.log.error("Could not read the spaces again", private: String(describing: error))
            let held = await services.catalog.heldSnapshot()
            guard session == librarySession else { return }
            apply(held)
        }
    }

    private func apply(_ snapshot: LibrarySnapshot) {
        let before = Set(spaces.map(\.id))
        spaces = snapshot.spaces
        isReadOnly = snapshot.isReadOnly
        let now = Set(spaces.map(\.id))
        let gone = before.subtracting(now)
        if !gone.isEmpty {
            removeFromNavigation { route in
                switch route {
                case .folder(.space(let id), _): gone.contains(id)
                case .note(let note):
                    if case .space(let id) = note.container {
                        gone.contains(id)
                    } else {
                        false
                    }
                case .tag(_, .space(let id)): gone.contains(id)
                default: false
                }
            }
            if let services {
                Task {
                    for id in gone {
                        await services.indexer.removeIndex(of: .space(id))
                    }
                }
            }
        }
        calendarSnapshotChanged(snapshot)
        if let notice = LibraryMessages.recovery(
            snapshot.recoveries,
            sealedByDefault: snapshot.sealedByDefault.compactMap { id in snapshot.spaces.first { $0.id == id }?.name })
        {
            recoveryNotice = notice
        }
    }

    // MARK: - Folders

    /// Uses the folder the user chose: `LibraryFolderPolicy` picks the folder itself (empty or already a
    /// library) or an `Elenath` subfolder; it is bookmarked, then opened or, if new, given an empty
    /// library.
    func useFolder(_ chosen: URL) {
        openChosenFolder(chosen, relocating: false)
    }

    /// "Locate Folder…": the same library in a new place. Only a library (or a folder that contains one
    /// named `Elenath`) is accepted, so a lost library is never quietly replaced by an empty one.
    func relocateFolder(_ chosen: URL) {
        openChosenFolder(chosen, relocating: true)
    }

    /// From `.noLibrary`: creates an empty library in that folder.
    func startFresh() {
        guard case .noLibrary = state, let root = attemptedRoot else { return }
        let support = attemptedSupport ?? support
        let generation = beginOpening()
        Task {
            await openLibrary(
                at: root, support: support, knownLibraryID: nil, createsLibrary: true, generation: generation)
        }
    }

    /// Tries the last folder again, e.g. after reconnecting a drive.
    func retryLoad() {
        switch state {
        case .ready, .loading:
            return
        case .needsFolder, .folderMissing, .noLibrary, .unreadable:
            break
        }
        if isDemo {
            openDemoLibrary()
        } else if let saved = savedFolder ?? SavedFolder.load(from: defaults) {
            savedFolder = saved
            openSavedFolder(saved)
        } else {
            state = .needsFolder
        }
    }

    private func beginOpening() -> Int {
        loadGeneration += 1
        closeLibrary()
        state = .loading
        return loadGeneration
    }

    /// Lets go of the open library: its watcher, its services and what was shown from it.
    private func closeLibrary() {
        pauseWatching()
        watchedRootPath = nil
        linkRepairOffers = [:]
        ownChanges = []
        recoveredEdits = []
        closeSession()
        backgroundIndexing?.cancel()
        backgroundIndexing = nil
        modelRetry?.cancel()
        modelRetry = nil
        modelRetryDelay = .seconds(30)
        eventFolderTask?.cancel()
        eventFolderTask = nil
        indexBacklog = IndexBacklog()
        services = nil
        calendar.close()
        spaces = []
        folders = [:]
        tags = []
        sidebarWorkplace = .everywhere
        inboxCount = 0
        rootURL = nil
        librarySession += 1
    }

    private func openSavedFolder(_ saved: SavedFolder) {
        let generation = beginOpening()
        let bookmark = saved.bookmark
        Task {
            let resolution = await Task.detached(priority: .userInitiated) {
                FolderAccess.resolve(bookmark)
            }.value
            guard generation == loadGeneration else {
                // A newer attempt took over: leave the scope this one entered, so starts and stops balance.
                if case .available(let url, _, let isAccessing) = resolution, isAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
                return
            }
            let madeBy = saved.madeByVersion ?? "an earlier version"
            switch resolution {
            case .unresolvable:
                bookmarkStatus = "did not resolve (made by \(madeBy))"
                state = .folderMissing(path: saved.path)
            case .missing:
                bookmarkStatus = "resolved to a folder that is gone (made by \(madeBy))"
                state = .folderMissing(path: saved.path)
            case .available(let url, let refreshedBookmark, let isAccessing):
                bookmarkStatus =
                    "resolved\(refreshedBookmark == nil ? "" : ", was stale and was renewed")"
                    + "\(isAccessing ? "" : ", without a security scope") (made by \(madeBy))"
                var updated = saved
                updated.bookmark = refreshedBookmark ?? saved.bookmark
                updated.path = url.path
                if refreshedBookmark != nil {
                    updated.madeByVersion = SavedFolder.currentVersion
                }
                if updated != saved {
                    rememberFolder(updated)
                }
                if isAccessing {
                    enterAccessedFolder(url)
                }
                await openLibrary(
                    at: url, support: support, knownLibraryID: saved.libraryID, createsLibrary: false,
                    generation: generation)
            }
        }
    }

    private func openChosenFolder(_ chosen: URL, relocating: Bool) {
        guard !isDemo else {
            folderError = LibraryMessages.demoCannotChangeFolder
            return
        }
        let previousState = state
        let generation = beginOpening()
        Task {
            let prepared: FolderAccess.PreparedFolder
            do {
                prepared = try await Task.detached(priority: .userInitiated) {
                    try FolderAccess.prepare(chosen, relocating: relocating)
                }.value
            } catch {
                guard generation == loadGeneration else { return }
                AppModel.log.error("Could not use the chosen folder", private: String(describing: error))
                folderError = LibraryMessages.cannotUseFolder(error)
                if previousState == .ready || previousState == .loading {
                    retryLoadAfterFailedChoice()
                } else {
                    state = previousState
                }
                return
            }
            guard generation == loadGeneration else { return }
            let libraryID = relocating ? savedFolder?.libraryID : nil
            rememberFolder(
                SavedFolder(
                    bookmark: prepared.bookmark, path: prepared.root.path, libraryID: libraryID,
                    madeByVersion: SavedFolder.currentVersion))
            bookmarkStatus = "made just now"
            leaveAccessedFolder()
            await openLibrary(
                at: prepared.root, support: support, knownLibraryID: libraryID, createsLibrary: !prepared.hasLibrary,
                generation: generation)
        }
    }

    /// The folder that was open before a choice that didn't work out is opened again.
    private func retryLoadAfterFailedChoice() {
        if let saved = savedFolder {
            openSavedFolder(saved)
        } else {
            state = .needsFolder
        }
    }

    private func openDemoLibrary() {
        let generation = beginOpening()
        let now = timeSource.now
        Task {
            let folders: FolderAccess.DemoFolders
            do {
                folders = try await Task.detached(priority: .userInitiated) {
                    try FolderAccess.makeDemoFolders()
                }.value
                _ = try await DemoLibrary.write(
                    to: folders.root, safetyDirectory: folders.support.safetyCopies, now: now, timeZone: .current,
                    fileSystem: LocalFileSystem())
            } catch {
                guard generation == loadGeneration else { return }
                state = .unreadable(path: "", message: LibraryMessages.couldNotSetUpDemo(error))
                return
            }
            guard generation == loadGeneration else { return }
            await openLibrary(
                at: folders.root, support: folders.support, knownLibraryID: nil, createsLibrary: false,
                generation: generation)
        }
    }

    /// Opens the library in `root`, or creates an empty one there, and moves to the matching state.
    private func openLibrary(
        at root: URL, support: FolderAccess.SupportFolders, knownLibraryID: UUID?, createsLibrary: Bool,
        generation: Int
    ) async {
        attemptedRoot = root
        attemptedSupport = support
        await Task.detached(priority: .userInitiated) {
            FolderAccess.prepareDirectory(support.safetyCopies)
        }.value
        guard generation == loadGeneration else { return }
        let catalog = LibraryCatalog(
            root: root, safetyDirectory: support.safetyCopies, knownLibraryID: knownLibraryID.map { LibraryID($0) },
            fileSystem: LocalFileSystem(), timeSource: timeSource)
        do {
            let snapshot = createsLibrary ? try await catalog.create() : try await catalog.open()
            guard generation == loadGeneration else { return }
            didOpen(snapshot, catalog: catalog, root: root, support: support)
        } catch DocumentStoreError.missing {
            let exists = await Task.detached(priority: .userInitiated) {
                FolderAccess.folderExists(at: root)
            }.value
            guard generation == loadGeneration else { return }
            state = exists ? .noLibrary(path: root.path) : .folderMissing(path: root.path)
        } catch DocumentStoreError.unavailable(let detail) {
            guard generation == loadGeneration else { return }
            AppModel.log.error("The library file can't be read just now", private: detail)
            state = .unreadable(path: root.path, message: LibraryMessages.unavailable)
        } catch let error as DocumentStoreError {
            guard generation == loadGeneration else { return }
            AppModel.log.error("The library can't be opened", private: String(describing: error))
            state = .unreadable(path: root.path, message: LibraryMessages.damaged)
        } catch {
            guard generation == loadGeneration else { return }
            AppModel.log.error("Could not open the library", private: String(describing: error))
            let message = createsLibrary ? LibraryMessages.couldNotCreate(error) : LibraryMessages.couldNotOpen(error)
            state = .unreadable(path: root.path, message: message)
        }
    }

    private func didOpen(
        _ snapshot: LibrarySnapshot, catalog: LibraryCatalog, root: URL, support: FolderAccess.SupportFolders
    ) {
        librarySession += 1
        let fileSystem = LocalFileSystem()
        let indexDirectory = support.index.appending(
            component: snapshot.id.rawValue.uuidString, directoryHint: .isDirectory)
        let notes = NoteStore(catalog: catalog, fileSystem: fileSystem, timeSource: timeSource)
        let indexer = Indexer(catalog: catalog, indexDirectory: indexDirectory, fileSystem: fileSystem)
        // Event files are found only where their event's home is at the moment of the query.
        let retrieval = Retrieval(
            indexDirectory: indexDirectory, spaces: { await catalog.spaces() },
            eventHomes: { [weak self] in await self?.eventHomeSpaces() })
        let importer = Importer(
            noteStore: notes, converter: DocumentConverter(), fileSystem: fileSystem, timeSource: timeSource)
        services = LibraryServices(
            catalog: catalog, notes: notes, indexer: indexer, retrieval: retrieval, importer: importer, root: root,
            support: support)
        libraryID = snapshot.id
        rootURL = root
        spaces = []
        apply(snapshot)
        backStack = []
        forwardStack = []
        route = .today
        searchText = ""
        // Undo steps belong to the library that was open before.
        undoManager?.removeAllActions(withTarget: self)
        if !isDemo, var saved = savedFolder, saved.libraryID != snapshot.id.rawValue {
            saved.libraryID = snapshot.id.rawValue
            rememberFolder(saved)
        }
        state = .ready
        calendar.open(
            libraryRoot: root, libraryID: snapshot.id, safetyDirectory: support.safetyCopies, snapshot: snapshot)
        startWatching(root)
        startIndexing()
        findRecoveredEdits()
    }

    func rememberFolder(_ folder: SavedFolder) {
        savedFolder = folder
        guard !isDemo else { return }
        folder.save(to: defaults)
    }

    /// Records a folder whose security scope `FolderAccess.resolve` just entered. Entering the same folder
    /// again (a retry) leaves the extra scope at once, so every start is balanced by a stop.
    private func enterAccessedFolder(_ url: URL) {
        if accessedFolder == url {
            url.stopAccessingSecurityScopedResource()
            return
        }
        leaveAccessedFolder()
        accessedFolder = url
    }

    /// Leaves the current folder's security scope once the notes that were open are saved.
    private func leaveAccessedFolder() {
        guard let previous = accessedFolder else { return }
        accessedFolder = nil
        Task {
            await finishPendingSaves(timeout: .seconds(5))
            previous.stopAccessingSecurityScopedResource()
        }
    }

    // MARK: - Indexing and watching

    private func startIndexing() {
        guard let services else { return }
        let session = librarySession
        isIndexing = true
        refreshSidebar()
        Task {
            await startMeaning(services)
            let reports = await services.indexer.refreshAll()
            guard session == librarySession else { return }
            isIndexing = false
            contentChanged()
            // The event files the index holds, then what is still to read and to find meaning in.
            eventFoldersMayHaveChanged()
            scheduleBackgroundIndexing()
            // Notes renamed in Finder while Elenath was closed.
            await notesMovedOutside(reports.values.flatMap(\.moved))
        }
    }

    /// Fills every index again from the folder: Settings › Files › Rebuild Index.
    func rebuildIndex() async {
        guard let services else { return }
        isIndexing = true
        for container in [Container.inbox] + spaces.map({ Container.space($0.id) }) {
            do {
                try await services.indexer.rebuild(container)
            } catch {
                AppModel.log.error("Could not rebuild an index", private: String(describing: error))
            }
        }
        isIndexing = false
        contentChanged()
        scheduleBackgroundIndexing()
    }

    private func startWatching(_ root: URL) {
        let session = librarySession
        Task { [weak self] in
            let resolved = await Task.detached(priority: .utility) {
                FolderAccess.resolvedPath(of: root)
            }.value
            guard let self, session == librarySession else { return }
            watchedRootPath = resolved
            let watcher = LibraryWatcher(root: root) { [weak self] change in
                self?.folderChanged(change)
            }
            watcher.start()
            self.watcher = watcher
        }
    }

    /// The watcher saw something.
    private func folderChanged(_ change: WatchedChange) {
        guard state == .ready, let rootPath = watchedRootPath else { return }
        if change.needsRescan {
            pendingChange.merge(.everything)
        } else {
            pendingChange.merge(
                LibraryPathClassifier.classify(paths: change.paths, rootPath: rootPath, spaces: spaces))
        }
        handlePendingChangeSoon()
    }

    /// Changes are gathered for a moment, so a burst is handled once.
    private func handlePendingChangeSoon() {
        guard !pendingChange.isEmpty, changeTask == nil else { return }
        let session = librarySession
        changeTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return
            }
            guard session == librarySession else { return }
            changeTask = nil
            await processPendingChange()
        }
    }

    /// Stops looking at the folder, and forgets what was seen and not handled yet: while the library is
    /// being moved, files leaving must not look like changes to react to.
    func pauseWatching() {
        watcher?.stop()
        watcher = nil
        changeTask?.cancel()
        changeTask = nil
        pendingChange = LibraryChange()
    }

    /// Looks at the folder again after `pauseWatching`, when the library stays where it is. Everything is read again: nobody
    /// looked meanwhile, and what was seen right before is forgotten.
    func resumeWatching() {
        guard watcher == nil, state == .ready, let rootURL else { return }
        startWatching(rootURL)
        pendingChange.merge(.everything)
        handlePendingChangeSoon()
    }

    /// Called when the last running step is done: handles what the watcher saw meanwhile.
    func stepsFinished() {
        guard stepsInFlight == 0, !pendingChange.isEmpty, changeTask == nil else { return }
        let session = librarySession
        changeTask = Task {
            guard session == librarySession else { return }
            changeTask = nil
            await processPendingChange()
        }
    }

    private func processPendingChange() async {
        // Elenath's own steps index what they change; what the watcher saw of them waits until they're done.
        guard let services, state == .ready, stepsInFlight == 0 else { return }
        let change = pendingChange
        pendingChange = LibraryChange()
        if change.reloadsCalendar {
            calendar.reloadFromDisk()
        }
        var containers = change.containers
        if change.reloadsCatalog {
            await reloadSpaces()
            guard state == .ready else { return }
            containers = Set([Container.inbox] + spaces.map { Container.space($0.id) })
        }
        var moves: [NoteMove] = []
        for container in containers {
            do {
                moves += try await services.indexer.refresh(container).moved
            } catch {
                AppModel.log.error("Could not refresh an index after a change", private: String(describing: error))
            }
        }
        // A note that was renamed or moved in Finder while it is open is followed to its new place.
        for move in moves {
            if session?.ref == move.from {
                await session?.follow(to: move.to)
            } else {
                replaceInNavigation(.note(move.from), with: .note(move.to))
            }
        }
        if let session, change.notes.contains(session.ref) || change.reloadsCatalog {
            await session.fileMayHaveChanged()
        }
        contentChanged()
        scheduleBackgroundIndexing()
        await notesMovedOutside(moves)
    }
}

/// What the space sheet is for.
enum SpaceSheetRequest: Identifiable, Hashable {
    case new
    case edit(SpaceID)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let id): id.rawValue.uuidString
        }
    }
}

/// How an import is going, for the card at the foot of the sidebar.
struct ImportStatus: Equatable {
    enum Phase: Equatable {
        case running(completed: Int, total: Int, currentName: String?)
        /// `archives` counts the .zip files that were copied as they are: an exported chat has to be
        /// unpacked first, and the card says so.
        case finished(notes: Int, files: Int, skipped: Int, failed: Int, archives: Int)
    }

    var phase: Phase
    /// Where the import went, to show it afterwards.
    var destination: Route
    var destinationName: String
}
