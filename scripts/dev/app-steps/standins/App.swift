import ElenathCore
import Foundation

// The app's own types that are too much of a Mac, or too large, to be compiled here. extract.py adds the functions it
// takes from the app to `AppModel` and `DemoSelfCheck`.

enum FolderAccess {
    enum SetupError: Error { case noLibraryFound }
    static func displayPath(_ path: String) -> String { path }
}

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
    func beginStep() async {}
    func endStep() async {}
}

struct Services {
    let catalog: LibraryCatalog
    let root: URL
}

struct AppLog: Sendable {
    func error(_ message: String, private detail: String = "") {
        FileHandle.standardOutput.write(Data("    error AppModel: \(message) (\(detail))\n".utf8))
    }
}

@MainActor final class AppModel {
    enum LibraryState: Equatable { case ready, needsFolder, folderMissing(path: String) }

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
    var operationError: String?
    var session: EditorSession?
    var undoManager: UndoManager?
    var stepsInFlight = 0
    var lastStep: Task<Void, Never>?
    var canEdit: Bool { state == .ready }
    var rootURL: URL? { services?.root }

    init(calendar: CalendarModel) { self.calendar = calendar }

    /// What the real one does for the calendar, in the same order.
    func closeLibrary() {
        services = nil
        calendar.close()
        spaces = []
        librarySession += 1
    }

    /// What the real one does for the calendar, in the same order.
    func didOpen(_ snapshot: LibrarySnapshot, catalog: LibraryCatalog, root: URL, safetyDirectory: URL) {
        librarySession += 1
        services = Services(catalog: catalog, root: root)
        spaces = []
        apply(snapshot)
        state = .ready
        calendar.open(libraryRoot: root, libraryID: snapshot.id, safetyDirectory: safetyDirectory, snapshot: snapshot)
    }

    /// The real one also follows spaces that are gone, and says what was restored.
    func apply(_ snapshot: LibrarySnapshot) {
        spaces = snapshot.spaces
        calendar.libraryChanged(spaces: snapshot.spaces, calendarSettings: snapshot.calendarSettings)
    }

    /// `watch()` sees by itself that no step runs any more.
    func stepsFinished() {}

    /// macOS tells the app what changed in the library folder. Here events.json and the spaces' settings are looked at
    /// five times a second, for the first time before this returns. As in the app, nothing is read again while a step
    /// runs.
    func watch() -> Task<Void, Never> {
        let first = settingsFiles()
        return Task {
            var seen = first
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                let now = settingsFiles()
                guard now != seen, stepsInFlight == 0, !Task.isCancelled else { continue }
                seen = now
                calendar.reloadFromDisk()
                await reloadSpaces()
            }
        }
    }

    private func settingsFiles() -> [String: Date] {
        guard let rootURL else { return [:] }
        // Not library.json, which the app's watcher never looks at (`LibraryPathClassifier`).
        let paths = ["Calendar/.ithil/events.json"] + spaces.map { "\($0.name)/.space/space.json" }
        var dates: [String: Date] = [:]
        for path in paths {
            let attributes = try? FileManager.default.attributesOfItem(atPath: rootURL.appending(path: path).path)
            dates[path] = attributes?[.modificationDate] as? Date
        }
        return dates
    }

    /// Only for the top of a space.
    func url(for path: ItemPath, in container: Container, isDirectory: Bool = false) -> URL? {
        guard let rootURL, case .space(let id) = container, let space = spaces.first(where: { $0.id == id }) else {
            return nil
        }
        return rootURL.appending(path: space.name, directoryHint: .isDirectory)
    }

    /// Without what a new name does to links.
    func updateSpace(from shown: Space, to edited: Space) {
        guard edited != shown else { return }
        run(
            "Edit Space",
            UndoableStep { model in
                guard let services = model.services else { return nil }
                _ = try await services.catalog.update(edited, changedFrom: shown)
                await model.reloadSpaces()
                return nil
            })
    }
}

@MainActor final class DemoSelfCheck {
    struct Failure: Error, CustomStringConvertible { var description: String }

    let model: AppModel
    var currentStep = ""
    /// The safety copies, which the app keeps in its container.
    let safetyDirectory: URL

    init(model: AppModel, safetyDirectory: URL) {
        self.model = model
        self.safetyDirectory = safetyDirectory
    }

    /// Opens a library as the app does, instead of the one that is open.
    func openLibrary(at root: URL) async throws {
        let (catalog, snapshot) = try await readLibrary(at: root)
        model.closeLibrary()
        model.didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: safetyDirectory)
        try await calendarOpened()
    }

    func readLibrary(at root: URL) async throws -> (catalog: LibraryCatalog, snapshot: LibrarySnapshot) {
        let catalog = LibraryCatalog(
            root: root, safetyDirectory: safetyDirectory, fileSystem: LocalFileSystem(), timeSource: SystemTimeSource())
        return (catalog, try await catalog.open())
    }

    func calendarOpened() async throws {
        let calendar = model.calendar
        try await waitFor("the calendar to open", seconds: 30) { calendar.state == .ready && !calendar.hasPendingSaves }
    }
}
