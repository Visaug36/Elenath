import ElenathCore
import Foundation
import Observation

/// The main window's alerts: one after another, and each until the user closes it. `MainWindow` stands in for what a
/// Mac does with them, and every step fails when one of them is never seen.
@MainActor let alertSteps = [
    Step(name: "alerts come one after another") { try await $0.alertsComeOneAfterAnother() },
    Step(name: "the same alert comes again") { try await $0.sameAlertAgain() },
    Step(name: "what an alert says is over before its turn") { try await $0.alertIsOverBeforeItsTurn() },
    Step(name: "a click on an alert is heard late") { try await $0.clickIsHeardLate() },
    Step(name: "an alert comes while a sheet is open") { try await $0.alertWaitsForSheet() },
    Step(name: "the window closes under an alert") { try await $0.windowClosesUnderAlert() },
    Step(name: "the library with the kept edits closes") { try await $0.libraryOfKeptEditsCloses() },
    Step(name: "one action fails at many notes") { try await $0.actionFailsAtManyNotes() },
]

extension DemoSelfCheck {
    private var tooLarge: String { LibraryMessages.operationFailed(NoteStoreError.tooLarge) }
    private var isGone: String { LibraryMessages.operationFailed(NoteStoreError.notFound) }
    private var folder: AppAlert { AppAlert(kind: .folder, message: LibraryMessages.demoCannotChangeFolder) }

    /// It is there once, until the user has closed it.
    func sameAlertAgain() async throws {
        for _ in 1...2 {
            model.report(NoteStoreError.tooLarge)
            model.report(NoteStoreError.tooLarge)
            try await alertSays(tooLarge)
            model.report(NoteStoreError.tooLarge)
            try await click("OK")
            try await noAlertComes()
        }
    }

    func alertIsOverBeforeItsTurn() async throws {
        model.alerts.add(folder)
        model.alerts.remove(.folder)
        try await noAlertComes()

        // One goes as it comes, before the window is drawn with it.
        model.alerts.add(folder)
        model.report(NoteStoreError.tooLarge)
        withObservationTracking {
            _ = model.alerts.isOpen
        } onChange: { [alerts = model.alerts] in
            Task { @MainActor in alerts.remove(.folder) }
        }
        try await alertSays(tooLarge)
        model.alerts.add(folder)
        model.report(NoteStoreError.notFound)
        model.alerts.remove(.folder)
        try check(model.alerts.shown?.message == tooLarge, "an alert went with one of another kind")
        try await click("OK")
        try await alertSays(isGone)
        try await click("OK")
        try await noAlertComes()
    }

    /// SwiftUI tells that the first one was closed when the next one is on the screen.
    func clickIsHeardLate() async throws {
        model.report(NoteStoreError.tooLarge)
        model.alerts.add(folder)
        try await alertSays(tooLarge)
        let first = model.alerts.shown
        try await click("OK")
        try await alertSays(folder.message)
        if let first { model.alerts.close(first) }
        try await settle(seconds: 1)
        try await alertSays(folder.message)
        try await click("OK")
        try await noAlertComes()
    }

    func alertWaitsForSheet() async throws {
        NSApp.windows[0].attachedSheet = NSWindow()
        model.report(NoteStoreError.tooLarge)
        try await settle(seconds: 1)
        try check(model.alerts.shown == nil, "an alert came while a sheet was open")
        NSApp.windows[0].attachedSheet = nil
        try await alertSays(tooLarge)
        try await click("OK")

        // One that opens while an alert is about to come gets there first.
        let alerts = AlertQueue()
        alerts.add(folder)
        var looks = 0
        let showing = Task {
            await alerts.showWaiting {
                looks += 1
                return looks == 1
            }
        }
        try await waitFor("another look at the window", seconds: 10) { looks > 2 || alerts.isOpen }
        showing.cancel()
        try check(!alerts.isOpen, "an alert came although a sheet had just opened")
    }

    /// Elenath goes on without its window, and what the user hasn't read comes when there is one again.
    func windowClosesUnderAlert() async throws {
        model.report(NoteStoreError.tooLarge)
        model.alerts.add(folder)
        try await alertSays(tooLarge)
        mainWindow.close()
        model.report(NoteStoreError.notFound)
        try await settle(seconds: 1)
        try check(model.alerts.shown == nil, "an alert came without a window")
        mainWindow.open()
        for message in [tooLarge, folder.message, isGone] {
            try await alertSays(message)
            try await click("OK")
        }
        try await noAlertComes()

        // Without an alert on it, too.
        mainWindow.close()
        mainWindow.open()
        model.alerts.add(folder)
        try await alertSays(folder.message)
        try await click("OK")
        try await noAlertComes()
    }

    /// Another library has none to put back.
    func libraryOfKeptEditsCloses() async throws {
        model.alerts.add(AppAlert(kind: .keptEdits, message: LibraryMessages.keptEdits(1)))
        try await alertSays("1 note couldn't be saved before Elenath closed.")
        model.closeLibrary()
        try await noAlertComes()
    }

    /// The user hears of the first note.
    func actionFailsAtManyNotes() async throws {
        model.report([CancellationError(), NoteStoreError.tooLarge, NoteStoreError.notFound])
        try check(reported == tooLarge, "the crash check doesn't see an error whose alert waits")
        try await alertSays(tooLarge)
        try check(reported == tooLarge, "the crash check doesn't see an error whose alert is open")
        try await click("OK")
        try await noAlertComes()
        model.report([])
        model.report([CancellationError()])
        try await noAlertComes()
    }
}
