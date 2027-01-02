import ElenathCore
import Foundation
import os

/// Main <an empty folder> <a text in the names of the steps to run> <which part of them, from 0> <how many parts>
@main struct Main {
    @MainActor static func main() async {
        let arguments = CommandLine.arguments
        let folder = URL(filePath: arguments[1], directoryHint: .isDirectory)
        let part = Int(arguments[3])!
        let parts = Int(arguments[4])!
        let chosen = (calendarSteps + homeSteps + alertSteps)
            .filter { arguments[2].isEmpty || $0.name.contains(arguments[2]) }
            .enumerated().filter { $0.offset % parts == part }.map(\.element)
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
        exit(failed.isEmpty ? 0 : 1)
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

        let calendar = CalendarModel(options: LaunchOptions(), settings: AppSettings(), defaults: .standard)
        let model = AppModel(calendar: calendar, safetyDirectory: safety)
        let undoManager = UndoManager()
        calendar.undoManager = undoManager
        model.undoManager = undoManager
        model.connectCalendar()
        let check = DemoSelfCheck(model: model)
        try await check.openLibrary(at: root)

        os.onError = nil
        check.mainWindow.open()
        let alerts = Task { await showAlerts(of: calendar) }
        defer {
            // Nothing of this step goes on in the next one.
            model.closeLibrary()
            alerts.cancel()
            check.mainWindow.close()
        }
        try await check.step(step.name) { try await step.body(check) }
        let faults = check.mainWindow.faults
        try check.check(faults.isEmpty, faults.joined(separator: "; "))
    }

    /// The calendar's own alert: a sheet that stays open when its error is cleared, the harder of the two things that
    /// an alert could do on a Mac.
    @MainActor private static func showAlerts(of calendar: CalendarModel) async {
        while !Task.isCancelled {
            if calendar.saveError != nil, NSApp.windows[0].attachedSheet == nil {
                NSApp.windows[0].attachedSheet = NSWindow()
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func write(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
