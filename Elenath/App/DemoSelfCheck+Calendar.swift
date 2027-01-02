import AppKit
import ElenathCore

/// The crash check's calendar steps: Ithil's views and actions inside Elenath, on the demo library's
/// calendar only.
extension DemoSelfCheck {
    func useCalendar() async throws {
        let calendar = model.calendar
        try await waitFor("the calendar to open", seconds: 30) { calendar.state == .ready }
        try await visit(.calendar)
        for span in [CalendarSpan.day, .week, .month] {
            calendar.span = span
            try await settle(seconds: 0.4)
            calendar.step(1)
            try await settle(seconds: 0.2)
            calendar.step(-2)
            try await settle(seconds: 0.2)
            calendar.goToToday()
            try await settle(seconds: 0.2)
        }
        calendar.span = .week

        // The details of an event of each kind: one homed in Uni, one sealed in Red Cross, one without a home.
        for title in ["Physics Lecture", "Ambulance shift", "Lunch with Mara"] {
            guard
                let occurrence = calendar.occurrences(in: calendar.visibleDays).first(where: { $0.event.title == title }
                )
            else { continue }
            calendar.selectedOccurrenceID = occurrence.id
            calendar.pendingDetailsOccurrenceID = occurrence.id
            try await settle(seconds: 0.5)
        }

        // Add, edit, move and delete an event, then undo and redo all of it.
        var event = calendar.newEvent(on: calendar.today, startMinute: 10 * 60)
        event.title = "Self-check event"
        try await calendarAct("add an event") { calendar.add(event) }
        guard let added = occurrence(of: event.id) else { throw Failure(description: "the new event isn't there") }
        var edited = added.event
        edited.title = "Self-check event, edited"
        edited.location = "Room 1"
        try await calendarAct("edit it") { calendar.update(added, with: edited, scope: .thisEvent) }
        guard let current = occurrence(of: event.id) else { throw Failure(description: "the edited event isn't there") }
        var moved = current.event
        if case .timed(let start, let end, let zone) = moved.timing {
            moved.timing = .timed(
                start: start.addingTimeInterval(3600), end: end.addingTimeInterval(3600), timeZone: zone)
        }
        try await calendarAct("move it") {
            calendar.update(current, with: moved, scope: .thisEvent, undoAction: .moveEvent)
        }

        // Files dropped on it are copied into its folder.
        guard let withFiles = occurrence(of: event.id) else {
            throw Failure(description: "the moved event isn't there")
        }
        let source = FileManager.default.temporaryDirectory.appending(component: "Self-check handout.txt")
        try Data("handout".utf8).write(to: source)
        files.addFiles([source], to: withFiles)
        try await waitFor("the file to be copied", seconds: 30) { self.files.imports.isEmpty }
        try await settle(seconds: 0.5)
        try check(filesError == nil, "copying a file into an event: \(filesError ?? "")")

        try await calendarAct("delete it") { calendar.delete(withFiles, scope: .thisEvent) }

        // Each change is an undo step of its own: take them back one at a time, newest first, checking what
        // each puts back, then redo them all.
        try await undoCalendar("Delete Event")
        try check(occurrence(of: event.id)?.event.location == "Room 1", "undoing the delete didn't bring it back")
        try await undoCalendar("Move Event")
        try check(
            occurrence(of: event.id)?.event.timing == current.event.timing, "undoing the move didn't move it back")
        try await undoCalendar("Edit Event")
        try check(occurrence(of: event.id)?.event.title == "Self-check event", "undoing the edit didn't take it back")
        try await undoCalendar("Add Event")
        try check(calendar.library.event(withID: event.id) == nil, "undoing the add left the event")
        try await redoCalendar("Add Event", "Edit Event", "Move Event", "Delete Event")
        try check(calendar.library.event(withID: event.id) == nil, "redoing the delete left the event")

        // Working inside the sealed space, and everywhere again.
        // The sidebar follows: what it read inside the sealed space (its tags and folders) is gone once the
        // calendar works everywhere again.
        if let sealed = model.spaces.first(where: { $0.isSealed }) {
            calendar.work(in: .space(sealed.id))
            model.contentChanged()  // As a save inside the space would.
            try await waitFor("the sealed space's tags in the sidebar", seconds: 10) {
                self.model.tags.contains { $0.tag == "first-aid" }
            }
            calendar.work(in: .everywhere)
            try await visit(.today)
            try await settle(seconds: 0.5)
            try check(!model.tags.contains { $0.tag == "first-aid" }, "a sealed space's tag stayed in the sidebar")
            try check(model.folders[sealed.id]?.isEmpty ?? true, "a sealed space's folders stayed in the sidebar")
            try await visit(.calendar)
        }

        // Quick Capture's event line.
        let text = "physics quiz thursday 10am"
        guard let draft = calendar.captureEvent(for: text) else {
            throw Failure(description: "Quick Capture found no event in “\(text)”")
        }
        let captured = calendar.makeEvent(from: draft)
        try await calendarAct("add an event from Quick Capture") { calendar.add(captured) }
        try check(calendar.captureEvent(for: "just a thought about tea") == nil, "a plain note became an event")
        // Text for the sealed space becomes an event sealed there, never one without a home, and the space's
        // name isn't part of its title.
        if let sealed = model.spaces.first(where: { $0.isSealed }) {
            let addressed = "\(sealed.name.lowercased()): debrief saturday 9pm"
            guard let sealedDraft = calendar.captureEvent(for: addressed) else {
                throw Failure(description: "Quick Capture found no event in “\(addressed)”")
            }
            let sealedEvent = calendar.makeEvent(from: sealedDraft)
            try check(calendar.reach.home(of: sealedEvent)?.space == sealed.id, "the event wasn't sealed in its space")
            try check(
                !sealedEvent.title.lowercased().contains(sealed.name.lowercased()), "the space's name is in the title")
        }

        // A note for an event, in its subject's home.
        if let lecture = calendar.occurrences(in: calendar.visibleDays).first(where: {
            $0.event.title == "Physics Lecture"
        }) {
            let home = calendar.reach.home(of: lecture.event)
            try await act("a note for an event") { self.model.newNote(for: lecture, home: home) }
            try check(model.route != .calendar, "the note for the event didn't open")
            try await visit(.calendar)
        }

        // Subjects and homes.
        let subject = Subject(name: "Self-check subject", color: .palette(.iris))
        try await calendarAct("add a subject") { calendar.addSubject(subject) }
        if let uni = model.spaces.first(where: { $0.name == "Uni" }) {
            // The library is being read again at that moment, with the homes as they were. The new one stays.
            let home = SubjectHome(space: uni.id)
            var reading: Task<Void, Never>?
            try await calendarAct("choose its home while the library is read") {
                reading = Task { await self.model.reloadSpaces() }
                calendar.setHome(home, forSubject: subject.id)
            }
            await reading?.value
            try check(calendar.calendarSettings.homes[subject.id] == home, "reading the library took the home back")
            try check(try homeInFile(of: subject.id) == home, "the home isn't in library.json")
        }
        var renamed = subject
        renamed.name = "Self-check subject, renamed"
        try await calendarAct("rename it") { calendar.updateSubject(renamed) }
        try await calendarAct("delete it") { calendar.deleteSubject(id: subject.id) }
        try await undoCalendar("Edit Subjects")
        try check(calendar.library.subjects.contains { $0.id == subject.id }, "undoing the delete didn't bring it back")

        // The calendar's search, with and without results.
        calendar.searchText = "lecture"
        try await settle(seconds: 0.4)
        calendar.searchText = "nothing by this name"
        try await settle(seconds: 0.4)
        calendar.searchText = ""
        try await settle()
    }

    func bringInIthil() async throws {
        let calendar = model.calendar
        let folder = FileManager.default.temporaryDirectory.appending(
            component: "Self-check Ithil \(UUID().uuidString)", directoryHint: .isDirectory)
        try DemoLibrary.writeIthilFolder(to: folder, now: calendar.now, timeZone: calendar.timeZone)
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = calendar.library
        var broughtIn = before
        for run in 1...2 {
            guard let calendarFolder = calendar.rootURL, let root = model.rootURL, let eventFolders = files.eventFolders
            else { throw Failure(description: "the calendar isn't open") }
            let result = try await CalendarImport.run(
                from: folder, into: calendar.library, calendarFolder: calendarFolder, libraryRoot: root,
                eventFolders: eventFolders, fileSystem: LocalFileSystem())
            try check(result.report.countsMatch, "bringing in, run \(run): the counts don't match")
            if run == 2 {
                try check(
                    result.report.eventsAdded == 0 && result.report.filesCopied == 0,
                    "the second run brought things in twice")
            }
            let merged = CalendarImport.merge(result, into: calendar.library)
            try await calendarAct("bring in an Ithil calendar, run \(run)") { calendar.bringIn(merged.document) }
            if run == 1 {
                broughtIn = calendar.library
                try check(broughtIn.events.count > before.events.count, "bringing in added no events")
            } else {
                try check(calendar.library == broughtIn, "the second run changed the calendar")
            }
        }
        // One step, also after the second run: Undo takes back all of it.
        try await undoCalendar("Bring In Ithil Calendar")
        try check(calendar.library == before, "undoing Bring In didn't take it all back")
        try await redoCalendar("Bring In Ithil Calendar")
        try check(calendar.library == broughtIn, "redoing Bring In didn't bring it all back")
    }

    /// events.json changes while Elenath can't read it. An event added then isn't saved over it: the calendar shows what
    /// came from outside, and the user is told.
    func calendarChangesOutside() async throws {
        let calendar = model.calendar
        guard let folder = calendar.rootURL else { throw Failure(description: "the calendar isn't open") }
        let file = folder.appending(path: ".ithil/events.json")
        try await holdWatcher()
        defer { releaseWatcher() }
        var object = try jsonObject(in: file)
        guard var events = object["events"] as? [[String: Any]], !events.isEmpty else {
            throw Failure(description: "events.json holds no events")
        }
        let title = "Changed outside Elenath"
        events[0]["title"] = title
        object["events"] = events
        let changed = try JSONSerialization.data(withJSONObject: object)
        var event = calendar.newEvent(on: calendar.today, startMinute: 10 * 60)
        event.title = "Self-check event, refused"

        try setReadable(false, file)
        await calendar.reloadFromDisk()?.value
        // No `await` from here to the change, so that nothing reads the file before it.
        try setReadable(true, file)
        try changed.write(to: file, options: .atomic)
        calendar.add(event)
        try await waitFor("the calendar to be read again", seconds: 30) { !calendar.hasPendingSaves }
        try check(
            calendar.saveError == CalendarMessages.saveFailed(DocumentStoreError.changedOnDisk),
            "after a refused event the calendar said: \(calendar.saveError ?? "nothing")")
        try check(calendar.library.events.contains { $0.title == title }, "the title from outside isn't shown")
        try check(calendar.library.event(withID: event.id) == nil, "the event that wasn't saved is still shown")
        try check(try Data(contentsOf: file) == changed, "the calendar from outside was written over")
        try await closeAlerts()
    }

    /// The calendar's folder can't be written. The alert comes again after a click on Try Again that didn't help, and
    /// the next one saves the change.
    func calendarChangeIsTriedAgain() async throws {
        let calendar = model.calendar
        guard let folder = calendar.rootURL?.appending(path: ".ithil") else {
            throw Failure(description: "the calendar isn't open")
        }
        try await holdWatcher()
        defer { releaseWatcher() }
        var event = calendar.newEvent(on: calendar.today, startMinute: 10 * 60)
        event.title = "Self-check event, tried again"
        let id = event.id.uuidString

        try setWritable(false, folder)
        calendar.add(event)
        for isWritable in [false, true] {
            try await alertSays("Elenath couldn't save your calendar", "Elenath couldn't save your latest changes.")
            try setWritable(isWritable, folder)
            try await click("Try Again")
        }
        try await noAlertComes()
        try await waitFor("the event to be saved", seconds: 30) { !calendar.hasPendingSaves }
        let events = try jsonObject(in: folder.appending(path: "events.json"))["events"] as? [[String: Any]] ?? []
        try check(events.contains { $0["id"] as? String == id }, "the event that was tried again isn't in the file")
    }

    /// library.json changes while Elenath can't read it. A home chosen then goes into what the file says now, and nobody
    /// has to choose it again. One chosen while the file can't be read stays, and is saved once it can.
    func libraryChangesOutside() async throws {
        let calendar = model.calendar
        guard let root = model.rootURL, let subject = calendar.library.subjects.first else {
            throw Failure(description: "the calendar has no subjects")
        }
        let file = root.appending(path: ".elenath/library.json")
        try await holdWatcher()
        defer { releaseWatcher() }
        let home = calendar.calendarSettings.homes[subject.id]
        let spaces = model.spaces.map(\.id)
        var object = try jsonObject(in: file)
        guard let order = object["spaces"] as? [String], let other = spaces.first(where: { $0 != home?.space }) else {
            throw Failure(description: "the library has no spaces to put in another order")
        }
        object["spaces"] = Array(order.reversed())
        let changed = try JSONSerialization.data(withJSONObject: object)

        try setReadable(false, file)
        await model.reloadSpaces()
        // No `await` from here to the change, so that nothing reads the file before it.
        try setReadable(true, file)
        try changed.write(to: file, options: .atomic)
        let otherHome = SubjectHome(space: other)
        calendar.setHome(otherHome, forSubject: subject.id)
        try await waitFor("the home to be saved", seconds: 30) { !calendar.hasPendingSaves }
        try check(
            calendar.saveError == nil,
            "after the library changed outside the calendar said: \(calendar.saveError ?? "nothing")")
        try check(model.spaces.map(\.id) == Array(spaces.reversed()), "the order from outside isn't shown")
        let orderInFile = try jsonObject(in: file)["spaces"] as? [String]
        try check(orderInFile == Array(order.reversed()), "the order from outside was written over")
        try check(calendar.calendarSettings.homes[subject.id] == otherHome, "the home isn't shown any more")
        try check(try homeInFile(of: subject.id) == otherHome, "the home isn't in library.json")

        // Back to the home before.
        try setReadable(false, file)
        await model.reloadSpaces()
        calendar.setHome(home, forSubject: subject.id)
        try await waitFor("the save to fail", seconds: 30) { !calendar.hasPendingSaves }
        try check(
            calendar.saveError == CalendarMessages.settingsSaveFailed(DocumentStoreError.unavailable("")),
            "after a home that can't be saved the calendar said: \(calendar.saveError ?? "nothing")")
        try check(calendar.calendarSettings.homes[subject.id] == home, "the home that isn't saved is gone")
        try await closeAlerts()
        try setReadable(true, file)
        await model.reloadSpaces()
        try await waitFor("the home to be saved after all", seconds: 30) { !calendar.hasPendingSaves }
        try check(
            calendar.saveError == nil,
            "with a library that can be read again the calendar said: \(calendar.saveError ?? "nothing")")
        try check(calendar.calendarSettings.homes[subject.id] == home, "reading the library took the home back")
        try check(try homeInFile(of: subject.id) == home, "the home isn't in library.json after all")
    }

    /// A space's settings change while Elenath can't read the library. A change to the space isn't saved over them.
    func spaceChangesOutside() async throws {
        guard let root = model.rootURL, let space = model.spaces.first(where: { $0.name == "Uni" }),
            let folder = model.url(for: .root, in: .space(space.id), isDirectory: true)
        else { throw Failure(description: "the demo library has no Uni space") }
        let library = root.appending(path: ".elenath/library.json")
        let file = folder.appending(path: ".space/space.json")
        try await holdWatcher()
        defer { releaseWatcher() }
        let color = PaletteColor.fern
        try check(space.color != .palette(color), "the space already has the color it gets from outside")
        var object = try jsonObject(in: file)
        object["color"] = color.rawValue
        let changed = try JSONSerialization.data(withJSONObject: object)
        var edited = space
        edited.symbol = "star"

        try setReadable(false, library)
        await model.reloadSpaces()
        // No `await` from here to the change, so that nothing reads the file before it.
        try setReadable(true, library)
        try changed.write(to: file, options: .atomic)
        model.updateSpace(from: space, to: edited)
        await model.lastStep?.value
        try check(
            reported == LibraryMessages.operationFailed(DocumentStoreError.changedOnDisk),
            "after a refused change to a space the app said: \(reported ?? "nothing")")
        let shown = model.spaces.first { $0.id == space.id }
        try check(shown?.color == .palette(color), "the color from outside isn't shown")
        try check(shown?.symbol == space.symbol, "the symbol that wasn't saved is still shown")
        try check(try Data(contentsOf: file) == changed, "the space's settings from outside were written over")
        try await closeAlerts()
    }

    /// A space is sealed while Elenath can't read library.json. The seal is saved in the space's own settings, so the
    /// sidebar and the calendar show it at once, and so they do when it is taken away again.
    func spaceIsSealedWhileUnreadable() async throws {
        let calendar = model.calendar
        guard let root = model.rootURL, let space = model.spaces.first(where: { $0.name == "Uni" }),
            let event = calendar.library.events.first(where: { calendar.reach.home(of: $0)?.space == space.id })
        else { throw Failure(description: "the demo library has no event that belongs to Uni") }
        let library = root.appending(path: ".elenath/library.json")
        try await holdWatcher()
        defer { releaseWatcher() }
        try check(!space.isSealed && calendar.reach.mayReadContent(of: event), "Uni is sealed already")
        var sealed = space
        sealed.isSealed = true

        try setReadable(false, library)
        for (shown, edited) in [(space, sealed), (sealed, space)] {
            model.updateSpace(from: shown, to: edited)
            await model.lastStep?.value
            try check(reported == nil, "the app said: \(reported ?? "nothing")")
            try check(model.space(space.id) == edited, "the sidebar shows the space as it was")
            try check(
                calendar.reach.mayReadContent(of: event) != edited.isSealed, "the calendar has the space as it was")
        }
        try setReadable(true, library)
    }

    /// A newer Elenath's events.json arrives (through a synced folder): the calendar shows it read-only, so no
    /// change is made that couldn't be saved, and nothing is saved over it.
    func newerCalendarArrives() async throws {
        let calendar = model.calendar
        guard let folder = calendar.rootURL else { throw Failure(description: "the calendar isn't open") }
        let file = folder.appending(path: ".ithil/events.json")
        var object = try jsonObject(in: file)
        object["schemaVersion"] = CalendarDocument.currentSchemaVersion + 1
        let newer = try JSONSerialization.data(withJSONObject: object)
        try newer.write(to: file, options: .atomic)
        try await waitFor("the calendar to turn read-only", seconds: 30) { calendar.isReadOnly }
        try check(!calendar.canEdit, "a calendar from a newer version could still be changed")
        try await settle(seconds: 0.5)
        try check(try Data(contentsOf: file) == newer, "the newer calendar was written over")
    }

    // MARK: - Helpers

    private func jsonObject(in file: URL) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] else {
            throw Failure(description: "\(file.lastPathComponent) isn't an object")
        }
        return object
    }

    /// A subject's home in library.json itself. The calendar also shows one that isn't saved yet.
    private func homeInFile(of subject: UUID) throws -> SubjectHome? {
        guard let root = model.rootURL else { throw Failure(description: "the library isn't open") }
        let data = try Data(contentsOf: root.appending(path: ".elenath/library.json"))
        let library = try DocumentCodec.decode(LibraryDocument.self, from: data).document
        return CalendarSettings(from: library.settings).homes[subject]
    }

    /// Takes away the permission to read a file, for a disk or a sync that can't deliver it, or gives it back.
    private func setReadable(_ isReadable: Bool, _ file: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: isReadable ? 0o644 : 0], ofItemAtPath: file.path)
    }

    /// Takes away the permission to write in a folder, or gives it back.
    private func setWritable(_ isWritable: Bool, _ folder: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: isWritable ? 0o755 : 0o555], ofItemAtPath: folder.path)
    }

    /// What the watcher sees waits until `releaseWatcher()`, as it does for one of Elenath's own steps: a change made
    /// outside is then found by the save it stops, and never by the watcher first.
    private func holdWatcher() async throws {
        // For what the watcher saw of the steps before.
        try await settle(seconds: 1)
        model.stepsInFlight += 1
    }

    private func releaseWatcher() {
        model.stepsInFlight -= 1
        model.stepsFinished()
    }

    /// Clears the errors, once they were checked, and waits for their alert to close: Elenath doesn't quit under one.
    private func closeAlerts() async throws {
        // An alert that is still opening gets there first.
        try await settle(seconds: 1)
        model.alerts.remove(.operation, .calendarNotSaved, .homeNotSaved, .changeGone)
        try await settle(seconds: 1)
        for window in NSApp.windows {
            guard let sheet = window.attachedSheet else { continue }
            say("SELF-CHECK note: an alert stayed open after its error was cleared; closing it")
            window.endSheet(sheet, returnCode: .cancel)
        }
        try await waitFor("the alert to close", seconds: 10) {
            NSApp.windows.allSatisfy { $0.attachedSheet == nil }
        }
    }

    /// Runs a calendar change and fails when the calendar or its files report an error.
    private func calendarAct(_ name: String, _ body: () -> Void) async throws {
        say("SELF-CHECK   \(name)")
        body()
        try await settle(seconds: 0.3)
        try await waitFor("the calendar to save", seconds: 30) { !self.model.calendar.hasPendingSaves }
        if let error = model.calendar.saveError {
            throw Failure(description: "\(name): the calendar reported: \(error)")
        }
        if let error = filesError {
            throw Failure(description: "\(name): the files reported: \(error)")
        }
    }

    /// Undoes the calendar changes named, newest first, failing if the next Undo is anything else.
    private func undoCalendar(_ names: String...) async throws {
        for name in names {
            let undoManager = try nextUndo(is: name)
            try await calendarAct("undo \(name)") { undoManager.undo() }
            try await stepsDone()
        }
    }

    /// Redoes the calendar changes named, oldest first.
    private func redoCalendar(_ names: String...) async throws {
        for name in names {
            let undoManager = try nextRedo(is: name)
            try await calendarAct("redo \(name)") { undoManager.redo() }
            try await stepsDone()
        }
    }

    /// What the files of events told the user.
    private var filesError: String? { model.alerts.message(of: .files) }

    private func occurrence(of eventID: UUID) -> Occurrence? {
        guard let event = model.calendar.library.event(withID: eventID) else { return nil }
        return model.calendar.occurrence(id: Occurrence.ID(eventID: eventID, date: event.timing.startDate))
    }
}

extension CalendarModel {
    /// What the alerts say about a change that isn't saved or is gone, in the order of their kinds.
    var saveError: String? {
        let kinds: [AppAlert.Kind] = [.calendarNotSaved, .homeNotSaved, .changeGone]
        let messages = kinds.compactMap { alerts.message(of: $0) }
        return messages.isEmpty ? nil : messages.joined(separator: "\n\n")
    }
}
