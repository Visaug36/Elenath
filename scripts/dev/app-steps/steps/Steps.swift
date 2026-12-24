import ElenathCore
import Foundation
import os

struct Step {
    let name: String
    let body: @MainActor (DemoSelfCheck) async throws -> Void
}

/// The crash check's own steps, then what can only be done here, where a step can act between a refused save and what
/// comes after it.
@MainActor let allSteps = [
    Step(name: "the calendar changes outside Elenath") { try await $0.calendarChangesOutside() },
    Step(name: "the library changes outside Elenath") { try await $0.libraryChangesOutside() },
    Step(name: "a space changes outside Elenath") { try await $0.spaceChangesOutside() },
    Step(name: "a calendar from a newer version arrives") { try await $0.newerCalendarArrives() },
    Step(name: "three changes in a row are refused") { try await $0.threeChangesRefused() },
    Step(name: "two homes in a row are refused") { try await $0.twoHomesRefused() },
    Step(name: "a refused change stays open while the file can't be read") { try await $0.refusedChangeStaysOpen() },
    Step(name: "nothing is left on the disk") { try await $0.nothingLeft() },
    Step(name: "nothing is left on the disk after a refused save") { try await $0.nothingLeftAfterRefusedSave() },
    Step(name: "another calendar's id") { try await $0.anotherCalendar() },
    Step(name: "another calendar's id after a refused save") { try await $0.anotherCalendarAfterRefusedSave() },
]

extension DemoSelfCheck {
    func threeChangesRefused() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let changed = try await calendarNobodyRead { $0["events"] = Array(($0["events"] as? [Any] ?? []).prefix(2)) }
        for number in 1...3 { addEvent("Refused \(number)") }
        try await calendarSaved()
        try check(calendar.saveError == refused, said)
        try check(calendar.library.events.count == 2, "\(calendar.library.events.count) events are shown, not 2")
        try check(model.undoManager?.canUndo == false, "undo steps of the calendar shown before are left")
        try check(try Data(contentsOf: eventsFile) == changed, "the calendar from outside was written over")
        try await closeAlerts()
        addEvent("Made again")
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try check(calendar.library.events.count == 3, "the change that was made again isn't shown")
        try checkFileHoldsWhatIsShown()
    }

    func twoHomesRefused() async throws {
        guard let subject = calendar.library.subjects.first?.id else { throw Failure(description: "no subjects") }
        try await holdWatcher()
        defer { releaseWatcher() }
        let home = calendar.calendarSettings.homes[subject]
        let others = model.spaces.map(\.id).filter { $0 != home?.space }
        try check(others.count >= 2, "there are too few spaces")
        var object = try jsonObject(in: libraryFile)
        object["spaces"] = Array((object["spaces"] as? [Any] ?? []).reversed())
        let changed = try JSONSerialization.data(withJSONObject: object)
        try setReadable(false, libraryFile)
        await model.reloadSpaces()
        try setReadable(true, libraryFile)
        try changed.write(to: libraryFile, options: .atomic)
        for space in others.prefix(2) { calendar.setHome(SubjectHome(space: space), forSubject: subject) }
        try await calendarSaved()
        try check(calendar.saveError == CalendarMessages.settingsSaveFailed(DocumentStoreError.changedOnDisk), said)
        try check(calendar.calendarSettings.homes[subject] == home, "a home that wasn't saved is still shown")
        try check(try Data(contentsOf: libraryFile) == changed, "the library file from outside was written over")
        try await closeAlerts()
    }

    func refusedChangeStaysOpen() async throws {
        try await holdWatcher()
        defer { releaseWatcher() }
        let changed = try await calendarNobodyRead { $0["events"] = [] as [Any] }
        let file = eventsFile
        afterRefusedSave { try? FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path) }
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

    private var calendar: CalendarModel { model.calendar }
    private var root: URL { safetyDirectory.deletingLastPathComponent().appending(path: "Library") }
    private var eventsFile: URL { root.appending(path: "Calendar/.ithil/events.json") }
    private var libraryFile: URL { root.appending(path: ".elenath/library.json") }
    private var refused: String { CalendarMessages.saveFailed(DocumentStoreError.changedOnDisk) }
    private var said: String { "the calendar said: \(calendar.saveError ?? "nothing")" }
    /// events.json, its backups and every safety copy.
    private var placesOfTheCalendar: [URL] {
        [eventsFile, root.appending(path: "Calendar/.ithil/backups"), safetyDirectory]
    }

    @discardableResult
    private func addEvent(_ title: String) -> UUID {
        var event = calendar.newEvent(on: calendar.today, startMinute: 10 * 60)
        event.title = title
        calendar.add(event)
        return event.id
    }

    /// Waits for the saves of events.json and of the calendar's settings.
    private func calendarSaved() async throws {
        try await waitFor("the calendar to save", seconds: 10) { !self.calendar.hasPendingSaves }
    }

    /// Changes events.json from outside while it can't be read, so that the next save is refused.
    private func calendarNobodyRead(_ change: (inout [String: Any]) -> Void) async throws -> Data {
        var object = try jsonObject(in: eventsFile)
        change(&object)
        let changed = try JSONSerialization.data(withJSONObject: object)
        try setReadable(false, eventsFile)
        await calendar.reloadFromDisk()?.value
        try setReadable(true, eventsFile)
        try changed.write(to: eventsFile, options: .atomic)
        return changed
    }

    /// Does something to the disk right after a save of events.json failed, before the calendar hears of it.
    private func afterRefusedSave(_ body: @escaping @Sendable () -> Void) {
        os.onError = { category in
            if category == "CalendarSaveQueue" { body() }
        }
    }

    private func checkFileHoldsWhatIsShown() throws {
        let object = try jsonObject(in: eventsFile)
        let events = (object["events"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        try check(
            Set(events) == Set(calendar.library.events.map(\.id.uuidString)),
            "the file holds \(events.count) events, and \(calendar.library.events.count) are shown")
        try check(object["id"] as? String == calendar.library.id.uuidString, "the file is another calendar's")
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
