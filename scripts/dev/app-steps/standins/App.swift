import ElenathCore
import Foundation
import Observation

// The app's own types that are too much of a Mac, or too large, to be compiled here. extract.py adds the functions it
// takes from the app to `AppModel` and `DemoSelfCheck`.

enum FolderAccess {
    enum SetupError: Error { case noLibraryFound }
    static func displayPath(_ path: String) -> String { path }
    static func resolvedPath(of url: URL) -> String { url.resolvingSymlinksInPath().path }
}

enum Route: Equatable { case today, note(NoteRef) }

struct LaunchOptions: Sendable {
    var isDemo = true
    var timeSource: any TimeSource { SystemTimeSource() }
}

@MainActor final class AppSettings {
    var firstWeekday: Int? { nil }
    var effectiveFirstWeekday: Int { 2 }
    var defaultAlert: AlertOffset? { nil }
}

@MainActor final class ClockMonitor {
    init(model: CalendarModel) {}
    func start() {}
}

enum EventFormatting {
    static func displayDay(of occurrence: Occurrence, timeZone: TimeZone) -> CalendarDate { fatalError("not here") }
}

@MainActor final class EditorSession {
    let ref: NoteRef
    init(ref: NoteRef) { self.ref = ref }
    func beginStep() async {}
    func endStep() async {}
    func follow(to note: NoteRef) async {}
    func fileMayHaveChanged() async {}
}

/// Nothing is indexed here, so no note is found to have moved.
struct NoIndexer: Sendable {
    struct Report { var moved: [NoteMove] = [] }
    func refresh(_ container: Container) async throws -> Report { Report() }
}

/// And no link is found that a space's new name would break.
struct NoRetrieval: Sendable {
    struct Context: Sendable {
        func renaming(_ space: SpaceID, to name: String) -> Context { self }
    }
    func linkContext(for container: Container, from workplace: Workplace) async throws -> Context { Context() }
    func notesLinking(throughFolderNamed name: String, from workplace: Workplace) async throws -> [NoteRef] { [] }
}

struct Services {
    struct Support {
        let safetyCopies: URL
    }

    let catalog: LibraryCatalog
    let root: URL
    let support: Support
    let indexer = NoIndexer()
    let retrieval = NoRetrieval()

    init(catalog: LibraryCatalog, root: URL, safetyDirectory: URL) {
        self.catalog = catalog
        self.root = root
        support = Support(safetyCopies: safetyDirectory)
    }
}

/// macOS tells the real one what changed in the library folder. This one looks at events.json and the spaces' settings
/// five times a second, for the first time when it starts.
@MainActor final class LibraryWatcher {
    private let root: URL
    private let onChange: @MainActor @Sendable (WatchedChange) -> Void
    private var task: Task<Void, Never>?

    init(root: URL, onChange: @escaping @MainActor @Sendable (WatchedChange) -> Void) {
        self.root = root
        self.onChange = onChange
    }

    func start() {
        var seen = dates()
        task = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                let now = dates()
                let changed = Set(seen.keys).union(now.keys).filter { seen[$0] != now[$0] }
                guard !changed.isEmpty, !Task.isCancelled else { continue }
                seen = now
                onChange(WatchedChange(paths: Array(changed), needsRescan: false))
            }
        }
    }

    func stop() { task?.cancel() }

    private func dates() -> [String: Date] {
        let resolved = FolderAccess.resolvedPath(of: root)
        // Not library.json, which the app never looks at (`LibraryPathClassifier`).
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: resolved)) ?? []
        var dates: [String: Date] = [:]
        for path in ["Calendar/.ithil/events.json"] + folders.map({ "\($0)/.space/space.json" }) {
            let attributes = try? FileManager.default.attributesOfItem(atPath: "\(resolved)/\(path)")
            dates["\(resolved)/\(path)"] = attributes?[.modificationDate] as? Date
        }
        return dates
    }
}

/// What a click on an alert comes to. The real one also schedules the alerts.
@MainActor final class NotificationsController: CalendarChangeObserver {
    struct Files {
        func revealInFinder(_ occurrence: Occurrence) {}
    }

    let model: CalendarModel
    let files = Files()
    var pendingResponse: NotificationResponse?
    var needsFreshPipeline = false
    /// What clicks showed in the calendar.
    var shown: [Occurrence.ID] = []

    init(model: CalendarModel) {
        self.model = model
        model.addChangeObserver(self)
    }

    func show(_ occurrence: Occurrence) { shown.append(occurrence.id) }
    func activateApp() {}
    func scheduleSync() {}
}

struct AppLog: Sendable {
    func error(_ message: String, private detail: String = "") {
        FileHandle.standardOutput.write(Data("    error AppModel: \(message) (\(detail))\n".utf8))
    }
}

@MainActor final class AppModel {
    enum LibraryState: Equatable { case loading, ready, needsFolder, folderMissing(path: String) }

    static let log = AppLog()
    let calendar: CalendarModel
    var state = LibraryState.ready
    var services: Services?
    var spaces: [Space] = [] {
        didSet {
            if spaces != oldValue {
                calendar.spacesChanged(spaces)
            }
        }
    }
    var librarySession = 0
    var alerts: AlertQueue { calendar.alerts }
    var session: EditorSession?
    var undoManager: UndoManager?
    var stepsInFlight = 0
    var lastStep: Task<Void, Never>?
    var watcher: LibraryWatcher?
    var watchedRootPath: String?
    var pendingChange = LibraryChange()
    var changeTask: Task<Void, Never>?
    var isMovingLibrary = false {
        didSet { calendar.isMovingLibrary = isMovingLibrary }
    }
    var isReadOnly = false
    var canEdit: Bool { state == .ready && !isReadOnly && !isMovingLibrary }
    var rootURL: URL?
    var libraryID: LibraryID?
    /// The safety copies, which the app keeps in its container.
    let safetyDirectory: URL

    // Nothing here has a note open or an import running, or shows anything.
    let isDemo = false
    let importTask: Task<Void, Never>? = nil
    let hasPendingSaves = false
    var route = Route.today
    func go(to route: Route) {}
    func finishPendingSaves(timeout: Duration) async {}
    func replaceInNavigation(_ old: Route, with new: Route) {}
    func contentChanged() {}
    func scheduleBackgroundIndexing() {}
    func noteChanged(_ notes: [NoteRef]) async {}
    func notesMovedOutside(_ moves: [NoteMove]) async {}
    func rewriteLinks(
        moves: [NoteRef: NoteRef], linking: [NoteRef], before: NoRetrieval.Context, after: NoRetrieval.Context
    ) async -> [NoteRef] { [] }

    // What else the app lets go of when it closes a library.
    struct IndexBacklog {}
    var indexBacklog = IndexBacklog()
    var backgroundIndexing: Task<Void, Never>?
    var modelRetry: Task<Void, Never>?
    var modelRetryDelay = Duration.zero
    var eventFolderTask: Task<Void, Never>?
    var linkRepairOffers: [Container: String] = [:]
    var ownChanges: [String] = []
    var recoveredEdits: [String] = []
    var folders: [SpaceID: [ItemPath]] = [:]
    var tags: [TagCount] = []
    var sidebarWorkplace = Workplace.everywhere
    var inboxCount = 0
    func closeSession() { session = nil }

    init(calendar: CalendarModel, safetyDirectory: URL) {
        self.calendar = calendar
        self.safetyDirectory = safetyDirectory
    }

    /// The real one also finds the library in the folder, and remembers it.
    func useFolder(_ root: URL) {
        closeLibrary()
        state = .loading
        Task {
            do {
                let (catalog, snapshot) = try await AppModel.readLibrary(at: root, safetyDirectory: safetyDirectory)
                didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: safetyDirectory)
            } catch {
                report(error)
            }
        }
    }

    static func readLibrary(
        at root: URL, safetyDirectory: URL
    ) async throws -> (catalog: LibraryCatalog, snapshot: LibrarySnapshot) {
        let catalog = LibraryCatalog(
            root: root, safetyDirectory: safetyDirectory, fileSystem: LocalFileSystem(), timeSource: SystemTimeSource())
        return (catalog, try await catalog.open())
    }

    /// What the real one does for the calendar, in the same order.
    func didOpen(_ snapshot: LibrarySnapshot, catalog: LibraryCatalog, root: URL, safetyDirectory: URL) {
        librarySession += 1
        services = Services(catalog: catalog, root: root, safetyDirectory: safetyDirectory)
        libraryID = snapshot.id
        rootURL = root
        spaces = []
        apply(snapshot)
        state = .ready
        calendar.open(libraryRoot: root, libraryID: snapshot.id, safetyDirectory: safetyDirectory, snapshot: snapshot)
        startWatching(root)
    }

    /// The real one also follows spaces that are gone, and says what was restored.
    func apply(_ snapshot: LibrarySnapshot) {
        spaces = snapshot.spaces
        isReadOnly = snapshot.isReadOnly
        calendarSnapshotChanged(snapshot)
    }

    /// Only for the top of a space.
    func url(for path: ItemPath, in container: Container, isDirectory: Bool = false) -> URL? {
        guard let rootURL, case .space(let id) = container, let space = spaces.first(where: { $0.id == id }) else {
            return nil
        }
        return rootURL.appending(path: space.name, directoryHint: .isDirectory)
    }
}

/// The main window with its alert: what `MainView` asks of the queue, and what SwiftUI and AppKit do with it, as far as
/// Apple's pages tell. Where they don't, it is the harder way round: a sheet goes on closing when its window has let go
/// of it, and an alert that is presented before that is over is never seen.
@MainActor final class MainWindow {
    private let calendar: CalendarModel
    private let window = NSApp.windows[0]
    private var alerts: AlertQueue { calendar.alerts }
    /// The alert on the screen, also while it closes.
    private var presented: AppAlert?
    private var isDrawnOpen = false
    private var isDrawnWithAlerts = false
    private var looking: Task<Void, Never>?
    /// How often it was opened. What changes isn't drawn for a window that was closed since.
    private var opened = 0
    /// What a user would have missed, or wondered at.
    private(set) var faults: [String] = []

    init(calendar: CalendarModel) { self.calendar = calendar }

    func open() {
        opened += 1
        window.attachedSheet = nil
        window.isVisible = true
        (presented, isDrawnOpen, isDrawnWithAlerts) = (nil, false, false)
        draw()
    }

    func close() {
        window.isVisible = false
        window.attachedSheet = nil
        looking?.cancel()
        alerts.windowClosed()
    }

    /// The user closes the alert, and SwiftUI tells nobody.
    func closeAlertUnheard() { dismiss() }

    /// Like a view, it is drawn again when something that it read has changed.
    private func draw() {
        guard window.isVisible else { return }
        let (alert, isOpen, hasAlerts) = withObservationTracking {
            (alerts.latest, alerts.isOpen, alerts.hasAlerts)
        } onChange: { [weak self, opened] in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(10))
                guard let self, self.opened == opened else { return }
                self.draw()
            }
        }
        if let presented, presented != alert { faults.append("the words of an alert changed: \(presented.message)") }
        if isOpen, isDrawnOpen { faults.append("the window was drawn again under an alert") }
        if isOpen != isDrawnOpen {
            isDrawnOpen = isOpen
            if isOpen, let alert { present(alert) } else { dismiss() }
        }
        if hasAlerts != isDrawnWithAlerts {
            isDrawnWithAlerts = hasAlerts
            looking?.cancel()
            guard hasAlerts else { return }
            looking = Task { [alerts, window] in
                await alerts.showWaiting {
                    window.isVisible ? window.attachedSheet == nil ? .free : .covered : .away
                }
            }
        }
    }

    private func present(_ alert: AppAlert) {
        guard presented == nil, window.attachedSheet == nil else {
            faults.append("an alert was never seen: \(alert.message)")
            return
        }
        presented = alert
        let texts = [LibraryMessages.title(of: alert.kind), alert.message]
        let buttons =
            switch alert.kind {
            case .keptEdits: ["Put Them Back", "Later"]
            case .calendarNotSaved, .homeNotSaved: ["Try Again", "OK"]
            default: ["OK"]
            }
        let content = NSView()
        content.subviews += texts.map { NSTextField(labelWithString: $0) }
        content.subviews += buttons.map { title in
            NSButton(title: title) { [calendar] in
                calendar.alerts.close(alert)
                if title == "Try Again" { calendar.retrySave() }
            }
        }
        let sheet = NSWindow()
        sheet.contentView = content
        window.attachedSheet = sheet
    }

    private func dismiss() {
        guard presented != nil, let sheet = window.attachedSheet else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            if window.attachedSheet === sheet { window.attachedSheet = nil }
            try? await Task.sleep(for: .milliseconds(300))
            presented = nil
        }
    }
}

@MainActor final class DemoSelfCheck {
    struct Failure: Error, CustomStringConvertible { var description: String }

    let model: AppModel
    let mainWindow: MainWindow
    var currentStep = ""
    var safetyDirectory: URL { model.safetyDirectory }

    init(model: AppModel) {
        self.model = model
        mainWindow = MainWindow(calendar: model.calendar)
    }

    /// Opens a library as the app does, instead of the one that is open.
    func openLibrary(at root: URL) async throws {
        let (catalog, snapshot) = try await readLibrary(at: root)
        model.closeLibrary()
        model.didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: safetyDirectory)
        try await calendarOpened()
    }

    func readLibrary(at root: URL) async throws -> (catalog: LibraryCatalog, snapshot: LibrarySnapshot) {
        try await AppModel.readLibrary(at: root, safetyDirectory: safetyDirectory)
    }

    func calendarOpened() async throws {
        let calendar = model.calendar
        try await waitFor("the calendar to open", seconds: 30) { calendar.state == .ready && !calendar.hasPendingSaves }
    }
}
