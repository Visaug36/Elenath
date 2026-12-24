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
    var spaces: [Space] = []
    var operationError: String?
    var session: EditorSession?
    var undoManager: UndoManager?
    var stepsInFlight = 0
    var lastStep: Task<Void, Never>?
    var canEdit: Bool { state == .ready }
    var rootURL: URL? { services?.root }

    init(calendar: CalendarModel) { self.calendar = calendar }

    func closeLibrary() { state = .needsFolder }

    /// The real one also follows spaces that are gone, and says what was restored.
    func apply(_ snapshot: LibrarySnapshot) {
        spaces = snapshot.spaces
        calendar.libraryChanged(spaces: snapshot.spaces, calendarSettings: snapshot.calendarSettings)
    }

    /// `watch()` sees by itself that no step runs any more.
    func stepsFinished() {}

    /// macOS tells the app what changed in the library folder. Here the settings files are looked at five times a
    /// second, for the first time before this returns. As in the app, nothing is read again while a step runs.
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
        let paths =
            ["Calendar/.ithil/events.json", ".elenath/library.json"]
            + spaces.map { "\($0.name)/.space/space.json" }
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
}
