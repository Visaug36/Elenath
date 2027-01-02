import AppKit
import ElenathCore

/// The crash check's steps for the main window's alerts: what nobody could see without a Mac.
extension DemoSelfCheck {
    /// Two more things happen while an alert is open. Each gets an alert of its own: one when the user has closed the
    /// alert before it, and one when what that says is over.
    func alertsComeOneAfterAnother() async throws {
        model.report(NoteStoreError.tooLarge)
        let first = LibraryMessages.operationFailed(NoteStoreError.tooLarge)
        try await alertSays("That didn't work", first)
        model.alerts.add(AppAlert(kind: .folder, message: LibraryMessages.demoCannotChangeFolder))
        model.alerts.add(AppAlert(kind: .keptEdits, message: LibraryMessages.keptEdits(2)))
        try await settle(seconds: 1)
        try await alertSays("That didn't work", first)
        try await click("OK")
        try await alertSays("Elenath can't use that folder", LibraryMessages.demoCannotChangeFolder)
        model.alerts.remove(.folder)
        try await alertSays("Elenath kept edits it couldn't save", "2 notes couldn't be saved before Elenath closed.")
        try await click("Later")
        try await noAlertComes()
    }

    /// The event that files were dropped on is gone, and they say so in an alert of their own.
    func filesFailUnderAlert() async throws {
        model.report(NoteStoreError.tooLarge)
        try await alertSays("That didn't work", LibraryMessages.operationFailed(NoteStoreError.tooLarge))
        let today = model.calendar.today
        let gone = Occurrence(
            event: model.calendar.newEvent(on: today, startMinute: 10 * 60), date: today, start: .now, end: .now)
        files.addFiles([FileManager.default.temporaryDirectory.appending(component: "Handout.txt")], to: gone)
        try await click("OK")
        try await alertSays(
            "There was a problem with your files", FileMessages.importFailed(FilesError.eventNotFound, progress: nil))
        try await click("OK")
        try await noAlertComes()
    }

    /// Waits until an alert with these words in it has opened.
    func alertSays(_ words: String...) async throws {
        do {
            try await waitFor("an alert", seconds: 10) {
                words.allSatisfy { part in self.openAlert().contains { $0.contains(part) } }
            }
        } catch {
            throw Failure(description: "no alert says \(words); \(describeAlert())")
        }
        // Nothing closes it while it is still on its way.
        try await settle(seconds: 1)
    }

    /// Clicks a button of the open alert, as a user does, and waits until that alert is gone.
    func click(_ title: String) async throws {
        let sheet = openSheet()
        for case let button as NSButton in alertViews() where button.title == title {
            button.performClick(nil)
        }
        do {
            try await waitFor("the alert to close", seconds: 10) { sheet != nil && self.openSheet() !== sheet }
        } catch {
            throw Failure(description: "“\(title)” doesn't close the alert; \(describeAlert())")
        }
    }

    func noAlertComes() async throws {
        try await settle(seconds: 1)
        try check(openSheet() == nil, "an alert is open; \(describeAlert())")
        try check(!model.alerts.hasAlerts, "an alert waits that never comes")
    }

    private func openSheet() -> NSWindow? {
        NSApp.windows.compactMap(\.attachedSheet).first
    }

    /// The words in the open alert.
    private func openAlert() -> [String] {
        alertViews().compactMap { ($0 as? NSTextField)?.stringValue ?? ($0 as? NSTextView)?.string }
    }

    /// Every view in the open alert.
    private func alertViews() -> [NSView] {
        var views = [openSheet()?.contentView].compactMap { $0 }
        var next = 0
        while next < views.count {
            views += views[next].subviews
            next += 1
        }
        return views
    }

    /// What is on the screen instead, for the log of a Mac that nobody can look at.
    private func describeAlert() -> String {
        let views = alertViews().map { "\(type(of: $0)) \(($0 as? NSButton)?.title ?? "")" }
        let queue = "the queue shows \(model.alerts.shown?.message ?? "nothing")"
        return "\(queue), hasAlerts is \(model.alerts.hasAlerts), and the sheet says \(openAlert()) in \(views)"
    }
}
