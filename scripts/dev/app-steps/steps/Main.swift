import ElenathCore
import Foundation
import os

/// Main <an empty folder> [a text in the names of the steps to run]
@main struct Main {
    @MainActor static func main() async {
        let folder = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
        let text = CommandLine.arguments.dropFirst(2).first ?? ""
        let chosen = allSteps.filter { text.isEmpty || $0.name.contains(text) }
        var failed: [String] = []
        for (number, step) in chosen.enumerated() {
            do {
                try await run(step, in: folder.appending(path: "\(number + 1)", directoryHint: .isDirectory))
                write("  passed")
            } catch {
                failed.append(step.name)
                write("  FAILED: \(error)")
            }
        }
        write("\(chosen.count - failed.count) of \(chosen.count) steps passed")
        failed.forEach { write("FAILED: \($0)") }
        exit(failed.isEmpty && !chosen.isEmpty ? 0 : 1)
    }

    /// Every step gets the demo library in a folder of its own, opened as the app opens it.
    @MainActor private static func run(_ step: Step, in folder: URL) async throws {
        let root = folder.appending(path: "Library", directoryHint: .isDirectory)
        let safety = folder.appending(path: "Safety", directoryHint: .isDirectory)
        let files = LocalFileSystem()
        try files.createDirectory(at: root)
        try files.createDirectory(at: safety)
        _ = try await DemoLibrary.write(
            to: root, safetyDirectory: safety, now: Date(), timeZone: .current, fileSystem: files)
        let catalog = LibraryCatalog(
            root: root, safetyDirectory: safety, fileSystem: files, timeSource: SystemTimeSource())
        let snapshot = try await catalog.open()

        let calendar = CalendarModel(options: LaunchOptions(), settings: AppSettings(), defaults: .standard)
        let model = AppModel(calendar: calendar)
        let undoManager = UndoManager()
        calendar.undoManager = undoManager
        model.undoManager = undoManager
        model.services = Services(catalog: catalog, root: root)
        model.connectCalendar()
        model.apply(snapshot)
        calendar.open(libraryRoot: root, libraryID: snapshot.id, safetyDirectory: safety, snapshot: snapshot)
        let check = DemoSelfCheck(model: model, safetyDirectory: safety)
        try await check.waitFor("the calendar to open", seconds: 30) {
            calendar.state == .ready && !calendar.hasPendingSaves
        }

        os.onError = nil
        NSApp.windows[0].attachedSheet = nil
        let watcher = model.watch()
        let alerts = Task { await showAlerts(of: model) }
        defer {
            watcher.cancel()
            alerts.cancel()
        }
        try await check.step(step.name) { try await step.body(check) }
    }

    /// An error opens a sheet, which stays open when the error is cleared: the harder of the two things that an alert
    /// could do on a Mac.
    @MainActor private static func showAlerts(of model: AppModel) async {
        while !Task.isCancelled {
            if model.calendar.saveError != nil || model.operationError != nil, NSApp.windows[0].attachedSheet == nil {
                NSApp.windows[0].attachedSheet = NSWindow()
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func write(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
