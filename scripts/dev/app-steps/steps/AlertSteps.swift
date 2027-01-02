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
    Step(name: "nobody hears that an alert was closed") { try await $0.closingIsNotHeard() },
    Step(name: "an alert comes while a sheet is open") { try await $0.alertWaitsForSheet() },
    Step(name: "the alerts look at their window") { try await $0.queueLooksAtWindow() },
    Step(name: "the window closes under an alert") { try await $0.windowClosesUnderAlert() },
    Step(name: "the library with the kept edits closes") { try await $0.libraryOfKeptEditsCloses() },
    Step(name: "one action fails at many notes") { try await $0.actionFailsAtManyNotes() },
    Step(name: "another version of the calendar comes under the alert of a failed save") {
        try await $0.changeGoneUnderAlert()
    },
    Step(name: "a change to the calendar is saved under its alert") { try await $0.savedUnderAlert() },
    Step(name: "a change to the calendar is tried again") { try await $0.calendarChangeIsTriedAgain() },
    Step(name: "a calendar comes back from a copy, and an empty one is started") {
        try await $0.calendarRestoredAndStartedOver()
    },
    Step(name: "another library opens while alerts about the calendar wait") { try await $0.libraryOpensUnderAlerts() },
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

    /// The sheet goes, and SwiftUI says nothing. The next alert comes all the same, whether it waited already or not.
    func closingIsNotHeard() async throws {
        model.report(NoteStoreError.tooLarge)
        model.alerts.add(folder)
        try await alertSays(tooLarge)
        mainWindow.closeAlertUnheard()
        try await alertSays(folder.message)
        mainWindow.closeAlertUnheard()
        try await settle(seconds: 1)
        try await noAlertComes()
        model.report(NoteStoreError.notFound)
        try await alertSays(isGone)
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
    }

    /// An alert comes, and one that nobody says was closed goes, only when the window was free at two looks in a row.
    func queueLooksAtWindow() async throws {
        let alerts = AlertQueue()
        alerts.add(folder)
        alerts.add(AppAlert(kind: .operation, message: tooLarge))
        // What it sees at each look, and whether an alert was open until then.
        let looks: [(window: AlertWindow, isOpen: Bool)] = [
            // A sheet that opens while the alert is about to come gets there first.
            (.free, false), (.covered, false), (.free, false), (.away, false), (.free, false), (.free, false),
            // The alert's own sheet was never there.
            (.free, true), (.free, true), (.free, true), (.away, true),
            // It was, and is gone.
            (.covered, true), (.free, true), (.covered, true), (.free, true), (.away, true), (.free, true),
            (.free, true), (.free, false), (.free, false),
            // The next one, without its sheet again.
            (.free, true), (.free, true), (.free, true),
        ]
        var seen: [Bool] = []
        let showing = Task {
            await alerts.showWaiting {
                seen.append(alerts.isOpen)
                return seen.count <= looks.count ? looks[seen.count - 1].window : .away
            }
        }
        try await waitFor("every look at the window", seconds: 30) { seen.count > looks.count }
        showing.cancel()
        let expected = looks.map(\.isOpen)
        try check(Array(seen.prefix(looks.count)) == expected, "an alert was open at \(seen), not at \(expected)")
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

    /// The change is gone then, so nobody is asked to try again any more. That it has to be made again is an alert of
    /// its own.
    func changeGoneUnderAlert() async throws {
        try setReadable(false, eventsFile)
        addEvent("Still open")
        try await alertSays(notSaved, CalendarMessages.changesStillOpen)
        try setReadable(true, eventsFile)
        _ = try changeOutside(keeping(2))
        try await alertSays(notSaved, refused)
        let buttons = alertViews().compactMap { ($0 as? NSButton)?.title }
        try check(buttons == ["OK"], "a change that is gone can be tried again: \(buttons)")
        try check(calendar.library.events.count == 2, "\(calendar.library.events.count) events are shown, not 2")
        try await click("OK")
        try await noAlertComes()
    }

    /// It is saved by itself once the file can be read, and nobody has to click. What waited behind the alert comes
    /// next.
    func savedUnderAlert() async throws {
        // It would report what was saved, and reading that takes the alert away, too.
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(50)]
        try setReadable(false, eventsFile)
        addEvent("Still open")
        try await alertSays(notSaved, CalendarMessages.changesStillOpen)
        model.report(NoteStoreError.tooLarge)
        try setReadable(true, eventsFile)
        try await alertSays(tooLarge)
        try checkFileHoldsWhatIsShown()
        try await click("OK")
        try await noAlertComes()
    }

    /// The library has something to say at the same moment, too, after the calendar or before it. Both are seen.
    func calendarRestoredAndStartedOver() async throws {
        let library = AppAlert(kind: .recovery, message: "The library was looked after.")
        let restored = ["Elenath restored your calendar", "Your calendar file was damaged."]
        try Data("damaged".utf8).write(to: eventsFile)
        try await alertSays(restored[0], restored[1])
        try await click("OK")

        model.closeLibrary()
        try Data("damaged".utf8).write(to: eventsFile)
        try await openLibrary(at: root)
        model.alerts.add(library)
        try await alertSays(restored[0], restored[1])
        try await click("OK")
        try await alertSays("Elenath looked after your library", library.message)
        try await click("OK")

        model.closeLibrary()
        placesOfTheCalendar.forEach { try? FileManager.default.removeItem(at: $0) }
        try LocalFileSystem().createDirectory(at: root.appending(path: "Calendar/2026-11-16"))
        model.alerts.add(library)
        try await openLibrary(at: root)
        try await alertSays("Elenath looked after your library", library.message)
        try await click("OK")
        try await alertSays("Elenath started an empty calendar", CalendarMessages.startedOverLostFile)
        try await click("OK")
        try await noAlertComes()
    }

    /// What was said about the calendar before is over then, open or waiting. What wasn't about the calendar stays.
    func libraryOpensUnderAlerts() async throws {
        let kinds: [AppAlert.Kind] = [
            .calendarRestored, .calendarStartedOver, .calendarNotSaved, .homeNotSaved, .changeGone,
        ]
        for kind in kinds {
            model.alerts.add(AppAlert(kind: kind, message: "About the calendar before."))
        }
        try await alertSays("About the calendar before.")
        model.alerts.add(AppAlert(kind: .files, message: "About a file."))
        try await openLibrary(at: root)
        try await alertSays("There was a problem with your files", "About a file.")
        try await click("OK")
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
