import ElenathCore
import Foundation
import os

struct Step {
    let name: String
    let body: @MainActor (DemoSelfCheck) async throws -> Void
}

/// The crash check's own steps, then what can only be done here, where a step can act between a refused save and what
/// comes after it.
@MainActor let calendarSteps = [
    Step(name: "the calendar changes outside Elenath") { try await $0.calendarChangesOutside() },
    Step(name: "the library changes outside Elenath") { try await $0.libraryChangesOutside() },
    Step(name: "a space changes outside Elenath") { try await $0.spaceChangesOutside() },
    Step(name: "a calendar from a newer version arrives") { try await $0.newerCalendarArrives() },
    Step(name: "three changes in a row are refused") { try await $0.threeChangesRefused() },
    Step(name: "a refused change stays open while the file can't be read") { try await $0.refusedChangeStaysOpen() },
    Step(name: "the file is as it was again after a refused save") { try await $0.fileIsBackAfterRefusedSave() },
    Step(name: "a new date replaces no unsaved change") { try await $0.newDateReplacesNothing() },
    Step(name: "another version replaces an unsaved change") { try await $0.otherVersionReplacesUnsaved() },
    Step(name: "a newer version's calendar replaces an unsaved change") { try await $0.newerReplacesUnsaved() },
    Step(name: "another version replaces a refused change that is open") { try await $0.otherVersionReplacesRefused() },
    Step(name: "the file holds an unsaved change after all") { try await $0.fileHoldsUnsavedChange() },
    Step(name: "a save meets a newer version's calendar") { try await $0.saveMeetsNewer() },
    Step(name: "a newer version's calendar can't be read just now") { try await $0.newerCannotBeRead() },
    Step(name: "a newer version's calendar can't be shown") { try await $0.newerCannotBeShown() },
    Step(name: "the file isn't read while a change is saved") { try await $0.readingWaitsForSave() },
    Step(name: "a change made while the file is read waits for it") { try await $0.changeWaitsForReading() },
    Step(name: "the file changes again while it is read") { try await $0.fileChangesWhileRead() },
    Step(name: "the library closes while a change waits for the file") { try await $0.closesWhileChangeWaits() },
    Step(name: "the library closes after a refused save") { try await $0.closesAfterRefusedSave() },
    Step(name: "nothing is left on the disk") { try await $0.nothingLeft() },
    Step(name: "nothing is left on the disk after a refused save") { try await $0.nothingLeftAfterRefusedSave() },
    Step(name: "another calendar's id") { try await $0.anotherCalendar() },
    Step(name: "another calendar's id after a refused save") { try await $0.anotherCalendarAfterRefusedSave() },
    Step(name: "300 random orders") { try await $0.randomOrders(300) },
    Step(name: "300 random orders in which the library closes") {
        try await $0.randomOrders(300, firstSeed: 5_000_001, closes: true)
    },
]

extension DemoSelfCheck {
    func threeChangesRefused() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let changed = try await calendarNobodyRead(keeping(2))
        for number in 1...3 { addEvent("Refused \(number)") }
        try await calendarSaved()
        try await checkMadeAgain(in: changed)
    }

    func refusedChangeStaysOpen() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let changed = try await calendarNobodyRead { $0["events"] = [] as [Any] }
        let file = eventsFile
        unreadableAfterRefusedSave()
        let event = addEvent("Still open")
        try await calendarSaved()
        try check(calendar.saveError == CalendarMessages.changesStillOpen, said)
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        calendar.retrySave()
        try await calendarSaved()
        try check(calendar.saveError != nil, "nothing was said about a file that still can't be read")
        try check(calendar.library.event(withID: event) != nil, "the change is gone after another try")
        os.onError = nil
        try setReadable(true, file)
        calendar.retrySave()
        try await calendarSaved()
        try check(calendar.saveError == refused, said)
        try check(calendar.library.events.isEmpty, "the calendar from outside isn't shown")
        try check(try Data(contentsOf: file) == changed, "the calendar from outside was written over")
        try await closeAlerts()
    }

    func fileIsBackAfterRefusedSave() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let file = eventsFile
        let known = try Data(contentsOf: file)
        _ = try await calendarNobodyRead(keeping(2))
        afterRefusedSave { try? known.write(to: file, options: .atomic) }
        let event = addEvent("Refused, and then saved")
        try await calendarSaved()
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        try checkFileHoldsWhatIsShown()
        try check(calendar.saveError == nil, said)
    }

    func newDateReplacesNothing() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        // The watcher can report this save after the next one failed.
        addEvent("Saved")
        try await calendarSaved()
        let event = try await addWhileUnwritable()
        await calendar.reloadFromDisk()?.value
        try check(calendar.library.event(withID: event) != nil, "the change went with a late report")
        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: eventsFile.path)
        await calendar.reloadFromDisk()?.value
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        try check(calendar.saveError == nil, said)
        try setWritable(true, hiddenFolder)
        calendar.retrySave()
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try check(calendar.library.event(withID: event) != nil, "the change is gone after another try")
        try checkFileHoldsWhatIsShown()
    }

    func otherVersionReplacesUnsaved() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        _ = try await addWhileUnwritable()
        try setWritable(true, hiddenFolder)
        let changed = try changeOutside(keeping(2))
        await calendar.reloadFromDisk()?.value
        try await checkMadeAgain(in: changed)
    }

    func newerReplacesUnsaved() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let event = try await addWhileUnwritable()
        try setWritable(true, hiddenFolder)
        let newer = try changeOutside { $0["schemaVersion"] = CalendarDocument.currentSchemaVersion + 1 }
        await calendar.reloadFromDisk()?.value
        try check(calendar.library.event(withID: event) == nil, "the change that wasn't saved is still shown")
        try check(calendar.saveError == CalendarMessages.saveFailed(DocumentStoreError.readOnly), said)
        try await closeAlerts()
        let again = addEvent("Made again")
        calendar.retrySave()
        try await calendarSaved()
        try check(calendar.library.event(withID: again) == nil, "a calendar from a newer version could be changed")
        try check(try Data(contentsOf: eventsFile) == newer, "the newer calendar was written over")
    }

    func otherVersionReplacesRefused() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        _ = try await calendarNobodyRead(keeping(3))
        unreadableAfterRefusedSave()
        addEvent("Still open")
        try await calendarSaved()
        os.onError = nil
        try check(calendar.saveError == CalendarMessages.changesStillOpen, said)
        try await closeAlerts()
        try setReadable(true, eventsFile)
        let changed = try changeOutside(keeping(2))
        await calendar.reloadFromDisk()?.value
        try await checkMadeAgain(in: changed)
    }

    func fileHoldsUnsavedChange() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let event = try await addWhileUnwritable()
        try setWritable(true, hiddenFolder)
        try DocumentCodec.encode(calendar.library, savedAt: Date()).write(to: eventsFile, options: .atomic)
        await calendar.reloadFromDisk()?.value
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        try check(calendar.saveError == nil, said)
        // No change stands any more, so nothing has to be made again when the next version comes.
        _ = try changeOutside(keeping(2))
        await calendar.reloadFromDisk()?.value
        try check(calendar.library.events.count == 2, "\(calendar.library.events.count) events are shown, not 2")
        try check(calendar.saveError == nil, said)
        // That version was shown, so it doesn't replace the next change.
        let next = try await addWhileUnwritable()
        await calendar.reloadFromDisk()?.value
        try check(calendar.library.event(withID: next) != nil, "the next change is gone")
        try setWritable(true, hiddenFolder)
    }

    func saveMeetsNewer() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let newer = try await calendarNobodyRead {
            $0["schemaVersion"] = CalendarDocument.currentSchemaVersion + 1
            $0["events"] = Array(($0["events"] as? [Any] ?? []).prefix(2))
        }
        addEvent("Refused")
        try await calendarSaved()
        try check(calendar.library.events.count == 2, "\(calendar.library.events.count) events are shown, not 2")
        try await checkReadOnly(newer)
    }

    func newerCannotBeRead() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let newer = try await calendarNobodyRead { $0["schemaVersion"] = CalendarDocument.currentSchemaVersion + 1 }
        unreadableAfterRefusedSave()
        let event = addEvent("Still open")
        try await calendarSaved()
        os.onError = nil
        try check(calendar.saveError == CalendarMessages.changesStillOpen, said)
        try check(calendar.canEdit && calendar.library.event(withID: event) != nil, "the change is gone")
        try setReadable(true, eventsFile)
        calendar.retrySave()
        try await calendarSaved()
        try await checkReadOnly(newer)
        try check(calendar.library.event(withID: event) == nil, "the newer calendar isn't shown")
    }

    func newerCannotBeShown() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let newer = try await calendarNobodyRead {
            $0["schemaVersion"] = CalendarDocument.currentSchemaVersion + 1
            $0["events"] = "in another form"
        }
        addEvent("Not saved")
        try await calendarSaved()
        try await checkReadOnly(newer)
    }

    func readingWaitsForSave() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        // Read before the change gets there, the file would be shown without it, and the change would go over it then.
        let event = addEvent("On its way")
        try check(calendar.reloadFromDisk() == nil, "the file is read while a change is on its way there")
        try await calendarSaved()
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        try checkFileHoldsWhatIsShown()
    }

    func changeWaitsForReading() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        // Only its date is new, so the change is saved.
        let sameAsBefore = calendar.reloadFromDisk()
        let event = addEvent("Saved after the reading")
        try check(calendar.hasPendingSaves, "nothing says that the change isn't saved yet")
        await sameAsBefore?.value
        try await calendarSaved()
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        try check(calendar.saveError == nil, said)
        try checkFileHoldsWhatIsShown()
        // It can't be read, and then neither can it be compared before the save.
        try setReadable(false, eventsFile)
        let failed = calendar.reloadFromDisk()
        let open = addEvent("Still open")
        await failed?.value
        try await calendarSaved()
        try check(calendar.library.event(withID: open) != nil, "the change is gone, though nothing else was read")
        try check(calendar.saveError == CalendarMessages.changesStillOpen, said)
        try await closeAlerts()
        try setReadable(true, eventsFile)
        // Another version is in it, so the change isn't saved over that one.
        let changed = try changeOutside(keeping(2))
        let another = calendar.reloadFromDisk()
        addEvent("Refused")
        await another?.value
        try await calendarSaved()
        try await checkMadeAgain(in: changed)
    }

    func fileChangesWhileRead() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        // Reading this one takes a while.
        _ = try changeOutside { $0["padding"] = String(repeating: " ", count: 30_000_000) }
        let reading = calendar.reloadFromDisk()
        addEvent("Refused")
        try await Task.sleep(for: .milliseconds(50))
        let changed = try changeOutside(keeping(2))
        try check(calendar.reloadFromDisk() == reading, "the file is read twice at the same time")
        await reading?.value
        try await calendarSaved()
        try await checkMadeAgain(in: changed)
    }

    func closesWhileChangeWaits() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        // Only its date is new, so the change is saved, though its library is closed by then.
        calendar.reloadFromDisk()
        let event = addEvent("Saved after the library closed")
        model.closeLibrary()
        // Quitting waits for it.
        try await calendarSaved()
        try check(try eventsInFile().contains(event.uuidString), "the change isn't in the file")
        try await openLibrary(at: root)
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        // Another version is in it, so the change goes with the calendar that is closed.
        let changed = try changeOutside(keeping(2))
        calendar.reloadFromDisk()
        addEvent("Refused")
        model.closeLibrary()
        try await calendarSaved()
        try await openLibrary(at: root)
        try await settle(seconds: 0.5)
        try check(try Data(contentsOf: eventsFile) == changed, "the calendar from outside was written over")
        try check(calendar.library.events.count == 2, "\(calendar.library.events.count) events are shown, not 2")
        // Nothing waits for that reading any more.
        addEvent("Saved in the library that is open")
        try await calendarSaved()
        try checkFileHoldsWhatIsShown()
        try check(calendar.saveError == nil, said)
    }

    func closesAfterRefusedSave() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let file = eventsFile
        let known = try Data(contentsOf: file)
        _ = try await calendarNobodyRead(keeping(2))
        afterRefusedSave { try? known.write(to: file, options: .atomic) }
        let event = addEvent("Refused, and saved after the library closed")
        // While the change is being saved, there is no reading to wait for. The next one is the one after the refusal.
        let deadline = ContinuousClock.now + .seconds(10)
        while calendar.reloadFromDisk() == nil, ContinuousClock.now < deadline { await Task.yield() }
        model.closeLibrary()
        try await calendarSaved()
        try check(try eventsInFile().contains(event.uuidString), "the change isn't in the file")
    }

    func nothingLeft() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let shown = calendar.library
        placesOfTheCalendar.forEach { try? FileManager.default.removeItem(at: $0) }
        try check(!FileManager.default.fileExists(atPath: eventsFile.path), "events.json is still there")
        await calendar.reloadFromDisk()?.value
        try await calendarSaved()
        try check(calendar.library == shown, "another calendar is shown")
        try checkFileHoldsWhatIsShown()
        try check(calendar.saveError == nil, said)
    }

    func nothingLeftAfterRefusedSave() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        _ = try await calendarNobodyRead { $0["events"] = [] as [Any] }
        let places = placesOfTheCalendar
        afterRefusedSave { places.forEach { try? FileManager.default.removeItem(at: $0) } }
        let event = addEvent("Refused, and then all that is left")
        try await calendarSaved()
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        try checkFileHoldsWhatIsShown()
        try check(calendar.saveError == nil, said)
    }

    func anotherCalendar() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let id = UUID()
        var object = try jsonObject(in: eventsFile)
        object["id"] = id.uuidString
        try JSONSerialization.data(withJSONObject: object).write(to: eventsFile, options: .atomic)
        await calendar.reloadFromDisk()?.value
        try await calendarSaved()
        try checkOther(calendar: id)
        try check(calendar.saveError == nil, said)
    }

    func anotherCalendarAfterRefusedSave() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let id = UUID()
        let changed = try await calendarNobodyRead { $0["id"] = id.uuidString }
        addEvent("Refused by another calendar")
        try await calendarSaved()
        try check(calendar.saveError == refused, said)
        try check(try Data(contentsOf: eventsFile) == changed, "the calendar from outside was written over")
        try checkOther(calendar: id)
        try await closeAlerts()
    }

    // MARK: - Helpers

    var calendar: CalendarModel { model.calendar }
    /// The library that the step began with.
    var root: URL { safetyDirectory.deletingLastPathComponent().appending(path: "Library") }
    private var eventsFile: URL { root.appending(path: "Calendar/.ithil/events.json") }
    /// Every save of events.json writes in it.
    private var hiddenFolder: URL { eventsFile.deletingLastPathComponent() }
    /// The one of the library that is open.
    var libraryFile: URL { (model.rootURL ?? root).appending(path: ".elenath/library.json") }
    private var refused: String { CalendarMessages.saveFailed(DocumentStoreError.changedOnDisk) }
    var said: String { "the calendar said: \(calendar.saveError ?? "nothing")" }
    /// events.json, its backups and every safety copy.
    private var placesOfTheCalendar: [URL] {
        [eventsFile, root.appending(path: "Calendar/.ithil/backups"), safetyDirectory]
    }

    @discardableResult
    func addEvent(_ title: String) -> UUID {
        var event = calendar.newEvent(on: calendar.today, startMinute: 10 * 60)
        event.title = title
        calendar.add(event)
        return event.id
    }

    /// Waits for the saves of events.json and of the calendar's settings.
    func calendarSaved() async throws {
        try await waitFor("the calendar to save", seconds: 10) { !self.calendar.hasPendingSaves }
    }

    /// Changes events.json from outside while it can't be read, so that the next save is refused.
    private func calendarNobodyRead(_ change: (inout [String: Any]) -> Void) async throws -> Data {
        try setReadable(false, eventsFile)
        await calendar.reloadFromDisk()?.value
        try setReadable(true, eventsFile)
        return try changeOutside(change)
    }

    /// Changes events.json from outside.
    private func changeOutside(_ change: (inout [String: Any]) -> Void) throws -> Data {
        var object = try jsonObject(in: eventsFile)
        change(&object)
        let changed = try JSONSerialization.data(withJSONObject: object)
        try changed.write(to: eventsFile, options: .atomic)
        return changed
    }

    /// A change that leaves only the first events.
    private func keeping(_ count: Int) -> (inout [String: Any]) -> Void {
        { $0["events"] = Array(($0["events"] as? [Any] ?? []).prefix(count)) }
    }

    /// Adds an event that can't be saved, because the calendar's hidden folder can't be written, and closes the alert.
    private func addWhileUnwritable() async throws -> UUID {
        try setWritable(false, hiddenFolder)
        let event = addEvent("Not saved")
        try await calendarSaved()
        try check(calendar.saveError != nil, "nothing was said about a change that couldn't be saved")
        try await closeAlerts()
        return event
    }

    /// Does something to the disk right after a save of events.json failed, before the calendar hears of it.
    private func afterRefusedSave(_ body: @escaping @Sendable () -> Void) {
        os.onError = { category in
            if category == "CalendarSaveQueue" { body() }
        }
    }

    /// From the next refused save on, events.json can't be read.
    private func unreadableAfterRefusedSave() {
        let file = eventsFile
        afterRefusedSave { try? FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path) }
    }

    /// The two events of the version from outside are shown, and the user was told. A change made again is saved in it.
    private func checkMadeAgain(in changed: Data) async throws {
        try check(calendar.library.events.count == 2, "\(calendar.library.events.count) events are shown, not 2")
        try check(calendar.saveError == refused, said)
        try check(model.undoManager?.canUndo == false, "undo steps of the calendar shown before are left")
        // This takes half a second, in which a save that shouldn't be made would get to the file.
        try await closeAlerts()
        try check(try Data(contentsOf: eventsFile) == changed, "the calendar from outside was written over")
        addEvent("Made again")
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try check(calendar.library.events.count == 3, "the change that was made again isn't shown")
        try checkFileHoldsWhatIsShown()
    }

    /// The calendar can't be changed, the user was told why, and the newer version's file is as it was.
    private func checkReadOnly(_ newer: Data) async throws {
        try check(calendar.isReadOnly && !calendar.canEdit, "a calendar from a newer version can be changed")
        try check(calendar.saveError == CalendarMessages.saveFailed(DocumentStoreError.readOnly), said)
        try check(model.undoManager?.canUndo == false, "undo steps of the calendar shown before are left")
        try await closeAlerts()
        try check(try Data(contentsOf: eventsFile) == newer, "the newer calendar was written over")
    }

    private func checkFileHoldsWhatIsShown() throws {
        let events = try eventsInFile()
        try check(
            Set(events) == Set(calendar.library.events.map(\.id.uuidString)),
            "the file holds \(events.count) events, and \(calendar.library.events.count) are shown")
        let id = try jsonObject(in: eventsFile)["id"] as? String
        try check(id == calendar.library.id.uuidString, "the file is another calendar's")
    }

    private func eventsInFile() throws -> [String] {
        (try jsonObject(in: eventsFile)["events"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
    }

    /// Another calendar is shown, and library.json knows it.
    private func checkOther(calendar id: UUID) throws {
        try check(calendar.library.id == id, "the other calendar isn't shown")
        try check(calendar.calendarSettings.calendarID == id, "the settings have the id of the calendar before")
        let settings = try jsonObject(in: libraryFile)["settings"] as? [String: Any]
        let inFile = (settings?["calendar"] as? [String: Any])?["id"] as? String
        try check(inFile == id.uuidString, "library.json has the id of the calendar before")
    }
}
