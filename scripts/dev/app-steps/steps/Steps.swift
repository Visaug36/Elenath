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
    Step(name: "a space is sealed while the library can't be read") { try await $0.spaceIsSealedWhileUnreadable() },
    Step(name: "a space's settings are read while its sheet is open") { try await $0.spaceReadWhileSheetIsOpen() },
    Step(name: "a space is gone when its change is saved") { try await $0.spaceIsGone() },
    Step(name: "a space is changed before a newer version's settings are reported") {
        try await $0.spaceMeetsNewer()
    },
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
    Step(name: "each wait before the file is read again") { try await $0.waitsGetLonger() },
    Step(name: "the file is read again by itself") { try await $0.readAgainByItself() },
    Step(name: "a change is saved once the file can be read") { try await $0.savedOnceReadable() },
    Step(name: "another version comes during a save that fails") { try await $0.otherVersionDuringFailedSave() },
    Step(name: "a change is tried again while it is on its way to the file") { try await $0.triedAgainWhileSaving() },
    Step(name: "a change is made before another version is reported") { try await $0.changeBeforeReport() },
    Step(name: "a change is made after another version was reported") { try await $0.changeAfterReport() },
    Step(name: "a save can't look at the file, and a reading can") { try await $0.lookFails() },
    Step(name: "a save failed, and the change got there all the same") { try await $0.failedSaveGotThere() },
    Step(name: "macOS lost count of the changes") { try await $0.countIsLost() },
    Step(name: "a library opens while a report waits") { try await $0.opensWhileReportWaits() },
    Step(name: "a damaged file isn't read again by itself") { try await $0.damagedFileIsLeft() },
    Step(name: "a report comes while the calendar opens") { try await $0.reportWhileOpening() },
    Step(name: "a save is refused while the calendar is opened again") { try await $0.refusedWhileOpening() },
    Step(name: "a calendar that can't be opened is tried again by itself") { try await $0.triedAgainByItself() },
    Step(name: "a calendar that can't be opened is tried again at a report") { try await $0.triedAgainAtReport() },
    Step(name: "a calendar that can't be opened gets another file") { try await $0.damagedFileIsReplaced() },
    Step(name: "a calendar can't be opened while something is in its folder's place") {
        try await $0.folderIsTaken()
    },
    Step(name: "folders called Calendar are moved in as a whole") { try await $0.foldersAreMoved() },
    Step(name: "an alert is clicked before the calendar can be opened") { try await $0.alertIsClicked() },
    Step(name: "the library closes before its calendar can be opened") { try await $0.closesBeforeOpening() },
    Step(name: "the library is to move before its calendar can be opened") { try await $0.movesBeforeOpening() },
    Step(name: "a wait ends while the library moves") { try await $0.waitEndsWhileMoving() },
    Step(name: "the library moves while the file is read") { try await $0.movesWhileRead() },
    Step(name: "a reading or a save hangs when the library is to move") { try await $0.hangsBeforeMove() },
    Step(name: "the library can't be moved") { try await $0.cannotBeMoved() },
    Step(name: "the library closes while a reading waits") { try await $0.closesWhileReadingWaits() },
    Step(name: "the library closes while a change waits for the file") { try await $0.closesWhileChangeWaits() },
    Step(name: "the library closes after a refused save") { try await $0.closesAfterRefusedSave() },
    Step(name: "a reading hangs, and the library closes and opens") { try await $0.closedCalendarIsLate(after: .read) },
    Step(name: "a save hangs, and the library closes and opens") { try await $0.closedCalendarIsLate(after: .write) },
    Step(name: "nothing is left on the disk") { try await $0.nothingLeft() },
    Step(name: "nothing is left on the disk after a refused save") { try await $0.nothingLeftAfterRefusedSave() },
    Step(name: "nothing is left on the disk, and the store can't say what it did") {
        try await $0.nothingLeftAndNoAnswer()
    },
    Step(name: "another calendar's id") { try await $0.anotherCalendar() },
    Step(name: "another calendar's id after a refused save") { try await $0.anotherCalendarAfterRefusedSave() },
    Step(name: "300 random orders") { try await $0.randomOrders(300) },
    Step(name: "300 random orders in which the library closes") {
        try await $0.randomOrders(300, firstSeed: 5_000_001, closes: true)
    },
]

/// What an observer hears of a calendar that opens and closes. The calendar's model holds it weakly.
@MainActor private final class Openings: CalendarChangeObserver {
    var heard: [String] = []
    func calendarDidChange(_ change: CalendarChange, from old: CalendarDocument, to new: CalendarDocument) {
        if case .opened = change { heard.append("opened") }
        if case .closed = change { heard.append("closed") }
    }
}

extension DemoSelfCheck {
    /// On a Mac that never read a space's settings, what stands in for them has an id of its own. The user's changes go
    /// to the space all the same, a new name and Undo too, and change nothing else.
    func spaceReadWhileSheetIsOpen() async throws {
        guard let space = model.spaces.first(where: { $0.name == "Uni" }) else {
            throw Failure(description: "the demo library has no Uni space")
        }
        try await holdWatcher()
        defer { releaseWatcher() }
        let settings = root.appending(path: "Uni/.space/space.json")
        let otherMac = safetyDirectory.deletingLastPathComponent().appending(path: "Another Mac")
        try LocalFileSystem().createDirectory(at: otherMac)
        try setReadable(false, settings)
        let (catalog, snapshot) = try await AppModel.readLibrary(at: root, safetyDirectory: otherMac)
        model.closeLibrary()
        model.didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: otherMac)
        try await calendarOpened()
        guard let shown = model.spaces.first(where: { $0.name == "Uni" }), shown.id != space.id, shown.isSealed else {
            throw Failure(description: "nothing stands in for Uni's settings")
        }
        try setReadable(true, settings)
        await model.reloadSpaces()

        var edited = shown
        edited.symbol = "star"
        model.updateSpace(from: shown, to: edited)
        await model.lastStep?.value
        var changed = space
        changed.symbol = "star"
        try check(reported == nil, "the app said: \(reported ?? "nothing")")
        try check(model.space(space.id) == changed, "the change wasn't made, or more was changed than that")

        // A new name is the folder's, so the settings aren't written again for it.
        let written = try FileManager.default.attributesOfItem(atPath: settings.path)[.modificationDate] as? Date
        edited = shown
        edited.name = "University"
        changed.name = "University"
        let undo = try await AppModel.updateSpaceStep(from: shown, to: edited).perform(model)
        try check(model.space(space.id) == changed, "Uni didn't get its new name")
        _ = try await undo?.perform(model)
        changed.name = "Uni"
        try check(model.space(space.id) == changed, "Undo didn't bring the old name back")
        let now = try FileManager.default.attributesOfItem(atPath: settings.path)[.modificationDate] as? Date
        try check(now == written, "the settings were written again for a new name")
    }

    /// It was deleted in Finder while its sheet was open, and the user hears of it.
    func spaceIsGone() async throws {
        guard let space = model.spaces.first else { throw Failure(description: "the demo library has no space") }
        try await holdWatcher()
        defer { releaseWatcher() }
        try FileManager.default.removeItem(at: root.appending(path: space.name))
        await model.reloadSpaces()
        var edited = space
        edited.symbol = "star"
        model.updateSpace(from: space, to: edited)
        await model.lastStep?.value
        try check(
            reported == "That space isn't there any more. It may have been moved or deleted in Finder.",
            "the app said: \(reported ?? "nothing")")
        try await closeAlerts()
    }

    /// Nobody hears an error's raw text, and the space is shown as it is.
    func spaceMeetsNewer() async throws {
        guard let root = model.rootURL, let space = model.spaces.first else {
            throw Failure(description: "the demo library has no space")
        }
        try await holdWatcher()
        defer { releaseWatcher() }
        let file = root.appending(path: "\(space.name)/.space/space.json")
        var object = try jsonObject(in: file)
        object["schemaVersion"] = SpaceDocument.currentSchemaVersion + 1
        let newer = try JSONSerialization.data(withJSONObject: object)
        try newer.write(to: file, options: .atomic)
        var edited = space
        edited.symbol = "star"
        model.updateSpace(from: space, to: edited)
        await model.lastStep?.value
        try check(
            reported == LibraryMessages.operationFailed(LibraryCatalogError.readOnly),
            "after a refused change to a space the app said: \(reported ?? "nothing")")
        let shown = model.spaces.first { $0.id == space.id }
        try check(shown?.isReadOnly == true, "the space can still be changed")
        try check(shown?.symbol == space.symbol, "the symbol that wasn't saved is still shown")
        try check(try Data(contentsOf: file) == newer, "the newer settings were written over")
        try await closeAlerts()
    }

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
        // It isn't saved again at every report, or the user would hear each time that this failed.
        try await calendarSaved()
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
        // Nobody can try again with this one any more.
        _ = try await addWhileUnreadable()
        try setReadable(true, eventsFile)
        let newer = try changeOutside {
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

    func waitsGetLonger() async throws {
        var waits = RetryDelays()
        try check((1...6).map { _ in waits.next() } == [2, 5, 15, 30, 30, 30].map { .seconds($0) }, "other waits")
        waits.startOver()
        try check(waits.next() == .seconds(2), "the waits don't start from the beginning")
    }

    /// Nothing changes on the disk any more when the file can be read, and nobody says so.
    func readAgainByItself() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(20), .milliseconds(50)]
        var errors = 0
        os.onError = { errors += $0 == "CalendarModel" ? 1 : 0 }
        _ = try changeOutside(keeping(2))
        try setReadable(false, eventsFile)
        await calendar.reloadFromDisk()?.value
        try await settle(seconds: 0.5)
        try check(errors == 1, "the log says \(errors) times that the file can't be read")
        try setReadable(true, eventsFile)
        try await otherVersionShown()
        try check(calendar.saveError == nil, said)
        var waits = calendar.retryDelays
        try check(waits.next() == .milliseconds(20), "the waits don't start from the beginning")

        // Someone reads it sooner, and then nobody has to wait any more.
        calendar.retryDelays.delays = [.milliseconds(100)]
        try setReadable(false, eventsFile)
        await calendar.reloadFromDisk()?.value
        try setReadable(true, eventsFile)
        try await checkReadings(1, seconds: 0.3) { await calendar.reloadFromDisk()?.value }

        // Changes that are made during a wait can't be saved either. They don't put the reading off.
        calendar.retryDelays.delays = [.seconds(60), .seconds(61), .seconds(62)]
        for _ in 1...3 { _ = try await addWhileUnreadable() }
        waits = calendar.retryDelays
        try check(waits.next() == .seconds(61), "another wait began during the first one")
        try setReadable(true, eventsFile)
        await calendar.reloadFromDisk()?.value
    }

    /// Nobody but the save itself has met the file. First it is the version from before, then another one.
    func savedOnceReadable() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(50)]
        let event = try await addWhileUnreadable()
        // It is read in vain a few times more, and nobody is told again.
        try await closeAlerts()
        try await settle(seconds: 0.2)
        try check(calendar.saveError == nil, said)
        try setReadable(true, eventsFile)
        try await waitFor("the change to be saved", seconds: 10) {
            (try? self.eventsInFile().contains(event.uuidString)) == true
        }
        try await calendarSaved()
        try checkFileHoldsWhatIsShown()
        try check(calendar.saveError == nil, said)

        _ = try await addWhileUnreadable()
        try setReadable(true, eventsFile)
        let changed = try changeOutside(keeping(2))
        try await otherVersionShown()
        try await checkMadeAgain(in: changed)
    }

    /// It comes after the save has looked at the file.
    func otherVersionDuringFailedSave() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        try setWritable(false, hiddenFolder)
        orderDisk.holdNext(.write)
        defer { orderDisk.letGo() }
        addEvent("Not saved")
        try await waitFor("the save", seconds: 5) { orderDisk.isHolding }
        try setWritable(true, hiddenFolder)
        let changed = try changeOutside(keeping(2))
        try check(calendar.reloadFromDisk() == nil, "the file is read while a change is on its way there")
        orderDisk.letGo()
        try await otherVersionShown()
        // Only by the save of the change that is made again, which looks at the file first.
        try await checkReadings(1, seconds: 0.2) { try await self.checkMadeAgain(in: changed) }
    }

    /// The save on its way holds all of the calendar, so there is nothing left to save after it. Another one would
    /// meet the version from outside, and the user would hear that a change is gone, though that version was made with
    /// it.
    func triedAgainWhileSaving() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        _ = try await addWhileUnwritable()
        try setWritable(true, hiddenFolder)
        orderDisk.holdNext(.write)
        defer { orderDisk.letGo() }
        addEvent("On its way")
        try await waitFor("the save", seconds: 5) { orderDisk.isHolding }
        calendar.retrySave()
        _ = try changeOutside(keeping(2))
        orderDisk.letGo()
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        await calendar.reloadFromDisk()?.value
        try await otherVersionShown()
        try check(calendar.saveError == nil, said)
    }

    /// Nothing has said yet that the file changed. The change doesn't go over that version unseen.
    func changeBeforeReport() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let changed = try changeOutside(keeping(2))
        addEvent("Refused")
        try await calendarSaved()
        try await checkMadeAgain(in: changed)
    }

    /// The report comes while a change is being saved. The next change doesn't go over that version unseen either.
    func changeAfterReport() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        orderDisk.holdNext(.write)
        defer { orderDisk.letGo() }
        addEvent("Saved before")
        try await waitFor("the first save", seconds: 5) { orderDisk.isHolding }
        let changed = try changeOutside(keeping(2))
        try check(calendar.reloadFromDisk() == nil, "the file is read while a change is on its way there")
        addEvent("Not saved")
        orderDisk.letGo()
        try await otherVersionShown()
        try await checkMadeAgain(in: changed)
    }

    /// A report waits for that save, so the reading comes right after it.
    func lookFails() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        orderDisk.holdNext(.write)
        defer { orderDisk.letGo() }
        addEvent("Saved before")
        try await waitFor("the first save", seconds: 5) { orderDisk.isHolding }
        calendar.reloadFromDisk()
        let event = addEvent("Saved once the file can be read")
        let file = eventsFile
        try setReadable(false, file)
        afterRefusedSave { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        orderDisk.letGo()
        try await waitFor("the change to be saved", seconds: 5) {
            (try? self.eventsInFile().contains(event.uuidString)) == true
        }
        try await calendarSaved()
        try checkFileHoldsWhatIsShown()
        try check(calendar.saveError == nil && !calendar.changeStands, said)
    }

    /// What is in the file then is no version from outside, neither for the next save nor for a reading.
    func failedSaveGotThere() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        try await addAndGetNoAnswer()
        try check(calendar.changeStands, "a change that couldn't be saved doesn't stand")
        addEvent("Saved over the one before")
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkFileHoldsWhatIsShown()

        try await addAndGetNoAnswer()
        await calendar.reloadFromDisk()?.value
        try check(!calendar.changeStands, "a change that is in the file still has to be saved")
        try check(calendar.saveError == nil, said)
        // So the next version from outside takes no change away.
        _ = try changeOutside(keeping(2))
        await calendar.reloadFromDisk()?.value
        try await otherVersionShown()
        try check(calendar.saveError == nil, said)
    }

    func countIsLost() async throws {
        try await waitFor("the watcher", seconds: 10) { self.model.watcher != nil }
        model.watcher?.stop()
        _ = try changeOutside(keeping(2))
        model.folderChanged(WatchedChange(paths: [], needsRescan: true))
        try await otherVersionShown()
    }

    /// A report is handled a moment after it came. The library was closed in that moment, and the next one has reports too.
    func opensWhileReportWaits() async throws {
        try await waitFor("the watcher", seconds: 10) { self.model.watcher != nil }
        let (catalog, snapshot) = try await readLibrary(at: root)
        model.folderChanged(WatchedChange(paths: [], needsRescan: true))
        model.closeLibrary()
        model.didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: safetyDirectory)
        try await calendarOpened()
        try await waitFor("the watcher", seconds: 10) { self.model.watcher != nil }
        _ = try changeOutside(keeping(2))
        try await otherVersionShown()
    }

    /// Nothing changes by itself there, nor with a file in the place of the calendar's folder.
    func damagedFileIsLeft() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(20), .milliseconds(50)]
        for folder in copiesOfTheCalendar { try FileManager.default.removeItem(at: folder) }
        try Data("damaged".utf8).write(to: eventsFile)
        await calendar.reloadFromDisk()?.value
        var waits = calendar.retryDelays
        try check(waits.next() == .milliseconds(20), "a damaged file is read again by itself")

        let folder = root.appending(path: "Calendar")
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)
        await calendar.reloadFromDisk()?.value
        waits = calendar.retryDelays
        try check(waits.next() == .milliseconds(20), "a file in the folder's place is looked at again by itself")
    }

    func reportWhileOpening() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let (catalog, snapshot) = try await readLibrary(at: root)
        try await checkReadings(2, seconds: 0.2) {
            model.closeLibrary()
            model.didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: safetyDirectory)
            try check(calendar.reloadFromDisk() == nil, "the file is read again before the calendar is open")
            try await calendarOpened()
        }
    }

    /// It is opened without being closed first, before it hears of the refusal. What it shows then is on the disk, so
    /// nobody reads that for the change, which is gone.
    func refusedWhileOpening() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let (_, snapshot) = try await readLibrary(at: root)
        _ = try await calendarNobodyRead(keeping(2))
        let (calendar, root, safetyDirectory) = (calendar, root, safetyDirectory)
        afterRefusedSave {
            Task { @MainActor in
                calendar.open(
                    libraryRoot: root, libraryID: snapshot.id, safetyDirectory: safetyDirectory, snapshot: snapshot)
            }
        }
        addEvent("Refused")
        try await otherVersionShown()
        os.onError = nil
        addEvent("Saved since")
        try await calendarSaved()
        try check(calendar.library.events.count == 3, "\(calendar.library.events.count) events are shown, not 3")
        try checkFileHoldsWhatIsShown()
    }

    /// Nobody says when the file can be read. The user and the rest of Elenath hear once that it can't be.
    func triedAgainByItself() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(20), .milliseconds(50)]
        let shown = calendar.library
        var errors = 0
        os.onError = { errors += $0 == "CalendarModel" ? 1 : 0 }
        try setReadable(false, eventsFile)
        let openings = try await openWithoutCalendar()
        try await settle(seconds: 0.3)
        let words =
            "Elenath couldn't read the calendar file just now. Nothing was changed. Elenath tries again by itself."
        try check(calendar.state == .unreadable(message: words), "the calendar is \(calendar.state)")
        try check(errors == 1, "the log says \(errors) times that the calendar can't be opened")
        try setReadable(true, eventsFile)
        try await openedByItself()
        try check(openings.heard == ["closed", "opened"], "the observers heard \(openings.heard)")
        try check(calendar.library == shown, "another calendar is shown")
        var waits = calendar.retryDelays
        try check(waits.next() == .milliseconds(20), "the waits don't start from the beginning")
        addEvent("Saved again")
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkFileHoldsWhatIsShown()
    }

    /// One report comes during a wait, which nobody needs any more then. The others come during a try that fails, and
    /// are made up for by one more, whether that fails, too, or works.
    func triedAgainAtReport() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(300)]
        try setReadable(false, eventsFile)
        _ = try await openWithoutCalendar()
        try setReadable(true, eventsFile)
        try await checkReadings(1, seconds: 0.5) { await calendar.reloadFromDisk()?.value }
        try check(calendar.state == .ready, "the calendar is \(calendar.state) after a report")

        calendar.retryDelays.delays = [.seconds(60)]
        defer { orderDisk.letGo() }
        for isFirstTry in [true, false] {
            try setReadable(false, eventsFile)
            if isFirstTry {
                orderDisk.holdNext(.read)
                _ = try await openAgain()
            } else {
                _ = try await openWithoutCalendar()
                orderDisk.holdNext(.read)
                calendar.reloadFromDisk()
            }
            try await waitFor("the try", seconds: 5) { orderDisk.isHolding }
            try check(isFirstTry == (calendar.state == .loading), "during a try, the calendar is \(calendar.state)")
            try setReadable(isFirstTry, eventsFile)
            for _ in 1...2 {
                try check(calendar.reloadFromDisk() == nil, "the calendar is opened twice at the same time")
            }
            try await checkReadings(1, seconds: 0.3) { orderDisk.letGo() }
            try check(isFirstTry == (calendar.state == .ready), "the calendar is \(calendar.state) after the reports")
        }
        try setReadable(true, eventsFile)
        await calendar.reloadFromDisk()?.value
        try check(calendar.state == .ready, "the calendar is \(calendar.state) after the last report")
    }

    /// When the file can be read at last, it is damaged, and there is no copy. Nothing changes by itself there.
    func damagedFileIsReplaced() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(20)]
        let shown = calendar.library
        let good = try Data(contentsOf: eventsFile)
        for folder in copiesOfTheCalendar { try FileManager.default.removeItem(at: folder) }
        try setReadable(false, eventsFile)
        let openings = try await openWithoutCalendar()
        try Data("damaged".utf8).write(to: eventsFile, options: .atomic)
        try setReadable(true, eventsFile)
        let damaged = CalendarMessages.couldNotOpen(DocumentStoreError.unreadable(""))
        try await waitFor("the other reason", seconds: 5) { self.calendar.state == .unreadable(message: damaged) }
        try await checkReadings(0, seconds: 0.2) {}
        try good.write(to: eventsFile, options: .atomic)
        await calendar.reloadFromDisk()?.value
        try check(calendar.state == .ready && calendar.library == shown, "the calendar is \(calendar.state)")
        try check(openings.heard == ["closed", "opened"], "the observers heard \(openings.heard)")
    }

    /// By a file, until the user moves that away, as the screen says. Then a space from Elenath 0.1 comes in its place,
    /// and the calendar waits for the space's new name. The calendar sees it before the library does, and Rename Space…
    /// needs the id that the library gives it. At last the library is one that is only read, and nothing is made in it.
    func folderIsTaken() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(20), .milliseconds(50)]
        let folder = root.appending(path: "Calendar")
        let taken = CalendarMessages.couldNotOpen(CalendarStoreError.notAFolder)
        func openAndMoveFileAway() async throws {
            try FileManager.default.removeItem(at: folder)
            try Data().write(to: folder)
            _ = try await openWithoutCalendar()
            try check(calendar.state == .unreadable(message: taken), "the calendar is \(calendar.state)")
            var waits = calendar.retryDelays
            try check(waits.next() == .milliseconds(20), "a file in the folder's place is looked at again by itself")
            try FileManager.default.removeItem(at: folder)
        }

        try await openAndMoveFileAway()
        await calendar.reloadFromDisk()?.value
        try check(calendar.canEdit, "the calendar is \(calendar.state), or it can't be changed")

        try await openAndMoveFileAway()
        try FileManager.default.createDirectory(at: folder.appending(path: ".space"), withIntermediateDirectories: true)
        await calendar.reloadFromDisk()?.value
        guard case .nameTakenBySpace = calendar.state else {
            throw Failure(description: "the calendar is \(calendar.state), though a space has its name")
        }
        try check(calendar.reloadFromDisk() == nil, "the calendar is tried again in a space's folder")
        await model.reloadSpaces()
        guard let space = model.spaces.first(where: { $0.name == "Calendar" }) else {
            throw Failure(description: "the library doesn't show the space")
        }
        try check(calendar.state == .nameTakenBySpace(space.id), "Rename Space… doesn't know the space")
        _ = try await model.services?.catalog.renameSpace(space.id, to: "Timetable")
        await model.reloadSpaces()
        try await openedByItself()
        try check(calendar.canEdit, "the calendar can't be changed after the space's new name")

        var library = try jsonObject(in: libraryFile)
        library["schemaVersion"] = LibraryDocument.currentSchemaVersion + 1
        try JSONSerialization.data(withJSONObject: library).write(to: libraryFile, options: .atomic)
        try await openAndMoveFileAway()
        await calendar.reloadFromDisk()?.value
        try check(calendar.state == .ready && calendar.isReadOnly, "it is \(calendar.state), or not read-only")
        try check(!FileManager.default.fileExists(atPath: folder.path), "a folder was made in a read-only library")
    }

    /// A space's folder first, then the calendar's own again. macOS names only the folder each time, and the library is read
    /// too: only that tells Rename Space… which space it is.
    func foldersAreMoved() async throws {
        let folder = root.appending(path: "Calendar")
        let own = safetyDirectory.deletingLastPathComponent().appending(path: "The calendar's own")
        let space = safetyDirectory.deletingLastPathComponent().appending(path: "A space's")
        try FileManager.default.createDirectory(at: space.appending(path: ".space"), withIntermediateDirectories: true)
        model.closeLibrary()
        try FileManager.default.moveItem(at: folder, to: own)
        try Data().write(to: folder)
        _ = try await openWithoutCalendar()
        try await waitFor("the watcher", seconds: 5) { self.model.watcher != nil }
        // The one here doesn't see folders.
        model.watcher?.stop()
        func reportFolder() throws {
            guard let path = model.watchedRootPath else { throw Failure(description: "nobody watches the library") }
            model.folderChanged(WatchedChange(paths: [path + "/Calendar"], needsRescan: false))
        }

        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: space, to: folder)
        try reportFolder()
        try await waitFor("the calendar to know the space", seconds: 5) {
            guard let space = self.model.spaces.first(where: { $0.name == "Calendar" }) else { return false }
            return self.calendar.state == .nameTakenBySpace(space.id)
        }

        try FileManager.default.moveItem(at: folder, to: space)
        try FileManager.default.moveItem(at: own, to: folder)
        try reportFolder()
        try await openedByItself()
        try check(calendar.canEdit && !calendar.library.events.isEmpty, "the calendar's own folder isn't open")
    }

    /// The click shows the event when the calendar opens in a moment. When that takes longer, the user does something else
    /// by then.
    func alertIsClicked() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let alerts = NotificationsController(model: calendar)
        let event = addEvent("Clicked")
        try await calendarSaved()
        guard let occurrence = calendar.occurrence(id: Occurrence.ID(eventID: event, date: calendar.today)) else {
            throw Failure(description: "the event isn't in the calendar")
        }
        let alert = AlertPlanner(displayTimeZone: calendar.timeZone).identifier(for: occurrence, minutesBefore: 10)
        for (waited, shows) in [(Duration.seconds(1), true), (.seconds(60), false)] {
            alerts.shown = []
            try setReadable(false, eventsFile)
            _ = try await openWithoutCalendar()
            alerts.handleResponse(identifier: alert, actionIdentifier: "")
            try check(alerts.shown.isEmpty, "an event is shown before the calendar is open")
            alerts.pendingResponse?.time -= waited
            try setReadable(true, eventsFile)
            await calendar.reloadFromDisk()?.value
            try await settle(seconds: 0.1)
            try check(alerts.shown == (shows ? [occurrence.id] : []), "after \(waited), it shows \(alerts.shown)")
        }
    }

    /// During a wait, right after a report, and during a try, whether that fails or works. Nothing opens after that.
    func closesBeforeOpening() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(300)]
        try setReadable(false, eventsFile)
        _ = try await openWithoutCalendar()
        try await checkReadings(0, seconds: 0.5) {
            model.closeLibrary()
            try check(calendar.reloadFromDisk() == nil, "the calendar of a closed library is opened")
        }
        _ = try await openWithoutCalendar()
        try await checkReadings(0, seconds: 0.2) {
            calendar.reloadFromDisk()
            model.closeLibrary()
        }
        defer { orderDisk.letGo() }
        for isReadable in [false, true] {
            try setReadable(false, eventsFile)
            _ = try await openWithoutCalendar()
            try setReadable(isReadable, eventsFile)
            orderDisk.holdNext(.read)
            calendar.reloadFromDisk()
            try await waitFor("the try", seconds: 5) { orderDisk.isHolding }
            calendar.reloadFromDisk()
            model.closeLibrary()
            try await checkReadings(0, seconds: 0.5) { orderDisk.letGo() }
            try check(calendar.state == .closed, "the calendar is \(calendar.state) after its library closed")
        }
    }

    /// The move doesn't begin while a try hangs. Then the try fails and the wait after it ends during a move that fails
    /// in the end. At last the library does move, and nothing is made in the folder that it leaves.
    func movesBeforeOpening() async throws {
        calendar.retryDelays.delays = [.milliseconds(50)]
        let place = root.deletingLastPathComponent().appending(path: "Another place", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
        try setReadable(false, eventsFile)
        _ = try await openWithoutCalendar()
        orderDisk.holdNext(.read)
        defer { orderDisk.letGo() }
        try await waitFor("the try", seconds: 5) { orderDisk.isHolding }
        do {
            try await model.moveLibrary(toChosen: place, timeout: .milliseconds(100))
            throw Failure(description: "the library moved while its calendar was being opened")
        } catch LibraryMoveError.stillSaving {}

        calendar.isMovingLibrary = true
        try await checkReadings(0, seconds: 0.3) { orderDisk.letGo() }
        try setReadable(true, eventsFile)
        try check(calendar.reloadFromDisk() == nil, "the calendar is opened while its library moves")
        calendar.isMovingLibrary = false
        try await openedByItself()

        try setReadable(false, eventsFile)
        _ = try await openWithoutCalendar()
        // During the move.
        Task { self.calendar.reloadFromDisk() }
        try await model.moveLibrary(toChosen: place)
        try setReadable(true, place.appending(path: "Calendar/.ithil/events.json"))
        try await openedByItself()
        try check(calendar.library.events.isEmpty == false, "the calendar in the new place is empty")
        try check(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty, "the folder isn't empty")
    }

    /// The move takes a while, and then the library stays where it was.
    func waitEndsWhileMoving() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(50)]
        try setReadable(false, eventsFile)
        await calendar.reloadFromDisk()?.value
        try setReadable(true, eventsFile)
        _ = try changeOutside(keeping(2))
        let folder = root.appending(path: "Calendar")
        let elsewhere = root.deletingLastPathComponent().appending(path: "Calendar")
        calendar.isMovingLibrary = true
        try FileManager.default.moveItem(at: folder, to: elsewhere)
        try check(calendar.reloadFromDisk() == nil, "the file is read while the library moves")
        try await settle(seconds: 0.3)
        try check(!FileManager.default.fileExists(atPath: folder.path), "a calendar was made while the library moves")
        try FileManager.default.moveItem(at: elsewhere, to: folder)
        calendar.isMovingLibrary = false
        try await otherVersionShown()
        try check(calendar.saveError == nil, said)
    }

    /// Twice: first it is read again, then the calendar is being opened in the new place.
    func movesWhileRead() async throws {
        // Reading this one takes a while.
        _ = try changeOutside {
            keeping(2)(&$0)
            $0["padding"] = String(repeating: " ", count: 30_000_000)
        }
        let openings = Openings()
        calendar.addChangeObserver(openings)
        let reading = calendar.reloadFromDisk()
        var isRead = false
        Task {
            await reading?.value
            isRead = true
            // It changes once more. The calendar is about to leave this folder, so nothing is read there again.
            self.calendar.reloadFromDisk()
        }
        let place = root.deletingLastPathComponent().appending(path: "Another place", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
        try await model.moveLibrary(toChosen: place)
        try check(isRead, "the library moved while the calendar's file was read")
        while !model.canEdit { try await Task.sleep(for: .milliseconds(1)) }
        try await model.moveLibrary(toChosen: root)
        try await calendarOpened()
        try check(
            openings.heard == ["closed", "opened", "closed", "opened"],
            "the library moved while the calendar was being opened: \(openings.heard)")
        try check(model.rootURL == root, "the library isn't back in its place, or the folder wasn't empty")
        try check(calendar.library.events.count == 2, "\(calendar.library.events.count) events are shown, not 2")
        try check(try FileManager.default.contentsOfDirectory(atPath: place.path).isEmpty, "the folder isn't empty")
    }

    /// The move waits for them, but not forever.
    func hangsBeforeMove() async throws {
        let place = root.deletingLastPathComponent().appending(path: "Another place", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
        for access in [OrderDisk.Access.read, .write] {
            orderDisk.holdNext(access)
            defer { orderDisk.letGo() }
            if access == .read {
                calendar.reloadFromDisk()
            } else {
                addEvent("On its way")
            }
            try await waitFor("the \(access)", seconds: 5) { orderDisk.isHolding }
            do {
                try await model.moveLibrary(toChosen: place, timeout: .milliseconds(100))
                throw Failure(description: "the library moved during a \(access)")
            } catch LibraryMoveError.stillSaving {}
            try check(model.canEdit && calendar.canEdit, "the library can't be changed after a move that was refused")
        }
        try await model.moveLibrary(toChosen: place)
        try await calendarOpened()
        try check(calendar.library.events.contains { $0.title == "On its way" }, "the change isn't in the new place")
    }

    /// The watcher is stopped for the move, before it could report what had just changed.
    func cannotBeMoved() async throws {
        try await waitFor("the watcher", seconds: 10) { self.model.watcher != nil }
        _ = try changeOutside(keeping(2))
        do {
            try await model.moveLibrary(toChosen: root.deletingLastPathComponent().appending(path: "Nowhere"))
            throw Failure(description: "the library moved to a folder that isn't there")
        } catch LibraryMoveError.folderChanged {}
        try await otherVersionShown()
        try check(model.canEdit && calendar.canEdit, "the library can't be changed after a move that failed")
    }

    func closesWhileReadingWaits() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.seconds(1), .seconds(30)]
        var errors = 0
        os.onError = { errors += $0 == "CalendarModel" ? 1 : 0 }
        try setReadable(false, eventsFile)
        await calendar.reloadFromDisk()?.value
        try setReadable(true, eventsFile)
        // Once by the save, which looks at the file first, and once to open the calendar again.
        try await checkReadings(2, seconds: 1.2) {
            addEvent("Saved after the library closed")
            try check(calendar.reloadFromDisk() == nil, "the file is read while a change is on its way there")
            model.closeLibrary()
            try await openLibrary(at: root)
        }
        var waits = calendar.retryDelays
        try check(waits.next() == .seconds(1), "the waits don't start from the beginning")
        try setReadable(false, eventsFile)
        await calendar.reloadFromDisk()?.value
        try check(errors == 2, "the log doesn't say that this calendar can't be read")
        try setReadable(true, eventsFile)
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

    /// A change waits for a reading or a save that hangs, and is still to be saved when the library is open again. What was
    /// saved since then stays.
    func closedCalendarIsLate(after access: OrderDisk.Access) async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let (catalog, snapshot) = try await readLibrary(at: root)
        orderDisk.holdNext(access)
        defer { orderDisk.letGo() }
        if access == .read {
            calendar.reloadFromDisk()
        } else {
            addEvent("Saved before")
        }
        try await waitFor("the \(access)", seconds: 5) { orderDisk.isHolding }
        addEvent("Waits for the \(access)")
        model.closeLibrary()
        model.didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: safetyDirectory)
        try await calendarOpened()
        addEvent("Saved since")
        try await calendarSaved()
        try checkFileHoldsWhatIsShown()
        orderDisk.letGo()
        try await settle(seconds: 0.3)
        try checkFileHoldsWhatIsShown()
        try check(!calendar.hasPendingSaves, "quitting waits for a save that has ended")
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

    /// The empty calendar got there, but the disk said it didn't. The next reading finds it, or the same one when there
    /// was a report meanwhile, and it takes the place of nothing.
    func nothingLeftAndNoAnswer() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        calendar.retryDelays.delays = [.milliseconds(50)]
        let shown = calendar.library
        for isReported in [false, true] {
            placesOfTheCalendar.forEach { try? FileManager.default.removeItem(at: $0) }
            try await withoutAnswer {
                orderDisk.holdNext(.write)
                let reading = calendar.reloadFromDisk()
                try await waitFor("the store to start an empty calendar", seconds: 5) { orderDisk.isHolding }
                if isReported { calendar.reloadFromDisk() }
                orderDisk.letGo()
                await reading?.value
            }
            try await waitFor("the calendar to be saved", seconds: 5) { (try? self.eventsInFile().isEmpty) == false }
            try await calendarSaved()
            try check(calendar.library == shown, "another calendar is shown")
            try checkFileHoldsWhatIsShown()
            try check(calendar.saveError == nil, said)
        }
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
    var eventsFile: URL { root.appending(path: "Calendar/.ithil/events.json") }
    /// Every save of events.json writes in it.
    private var hiddenFolder: URL { eventsFile.deletingLastPathComponent() }
    /// The one of the library that is open.
    var libraryFile: URL { (model.rootURL ?? root).appending(path: ".elenath/library.json") }
    /// The title of the alert about a change that isn't saved, or is gone.
    var notSaved: String { "Elenath couldn't save your calendar" }
    var refused: String { CalendarMessages.saveFailed(DocumentStoreError.changedOnDisk) }
    var said: String { "the calendar said: \(calendar.saveError ?? "nothing")" }
    /// What the app said it couldn't do.
    var reported: String? { model.alerts.message(of: .operation) }
    /// The backups of events.json, and every safety copy.
    private var copiesOfTheCalendar: [URL] { [hiddenFolder.appending(path: "backups"), safetyDirectory] }
    var placesOfTheCalendar: [URL] { [eventsFile] + copiesOfTheCalendar }

    /// Opens the library again, and waits for nothing. The observer hears what its calendar does from then on.
    private func openAgain() async throws -> Openings {
        let (catalog, snapshot) = try await readLibrary(at: root)
        model.closeLibrary()
        let openings = Openings()
        calendar.addChangeObserver(openings)
        model.didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: safetyDirectory)
        return openings
    }

    /// The same when the calendar can't be opened, until that is known.
    private func openWithoutCalendar() async throws -> Openings {
        let openings = try await openAgain()
        try await waitFor("the first try", seconds: 5) { self.calendar.state != .loading }
        try check(calendar.state != .ready, "the calendar could be opened")
        return openings
    }

    /// Waits for a calendar that couldn't be opened, when nobody asks for it any more.
    private func openedByItself() async throws {
        try await waitFor("the calendar to open by itself", seconds: 5) {
            self.calendar.state == .ready && !self.calendar.hasPendingSaves
        }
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
    func changeOutside(_ change: (inout [String: Any]) -> Void) throws -> Data {
        var object = try jsonObject(in: eventsFile)
        change(&object)
        let changed = try JSONSerialization.data(withJSONObject: object)
        try changed.write(to: eventsFile, options: .atomic)
        return changed
    }

    /// A change that leaves only the first events.
    func keeping(_ count: Int) -> (inout [String: Any]) -> Void {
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

    /// Adds an event that can't be saved, because events.json can't be read.
    private func addWhileUnreadable() async throws -> UUID {
        try setReadable(false, eventsFile)
        let event = addEvent("Still open")
        try await calendarSaved()
        try check(calendar.saveError == CalendarMessages.changesStillOpen, said)
        try check(calendar.library.event(withID: event) != nil, "the change is gone")
        return event
    }

    /// The next time events.json is written, in `body`, the disk says that it failed, though it didn't.
    private func withoutAnswer(_ body: @MainActor () async throws -> Void) async throws {
        orderDisk.log.isOn = true
        orderDisk.set(writesAndFails: true)
        defer {
            orderDisk.set(writesAndFails: false)
            orderDisk.log.isOn = false
            orderDisk.log.clear()
        }
        try await body()
    }

    /// Adds an event that gets to the file, though the disk says that it didn't. Nobody closes the alert.
    private func addAndGetNoAnswer() async throws {
        try await withoutAnswer {
            addEvent("Saved without an answer")
            try await calendarSaved()
        }
        try check(calendar.saveError != nil, "nothing was said about a save that failed")
        try checkFileHoldsWhatIsShown()
    }

    /// Checks how many times events.json is read while `body` runs and in the `seconds` after it.
    private func checkReadings(_ count: Int, seconds: Double, _ body: @MainActor () async throws -> Void) async throws {
        orderDisk.log.isOn = true
        defer {
            orderDisk.log.isOn = false
            orderDisk.log.clear()
        }
        try await body()
        try await settle(seconds: seconds)
        let found = orderDisk.log.entries.count { if case .read = $0 { true } else { false } }
        try check(found == count, "the calendar's file was read \(found) times, not \(count)")
    }

    /// Waits for the version with two events, which nobody but the calendar itself asks for.
    private func otherVersionShown() async throws {
        try await waitFor("the version from outside to be shown", seconds: 5) {
            self.calendar.library.events.count == 2
        }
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
        try check(model.alerts.message(of: .changeGone) != nil, "the user is asked to try again")
        try check(model.undoManager?.canUndo == false, "undo steps of the calendar shown before are left")
        try await closeAlerts()
        try check(try Data(contentsOf: eventsFile) == newer, "the newer calendar was written over")
    }

    func checkFileHoldsWhatIsShown() throws {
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
