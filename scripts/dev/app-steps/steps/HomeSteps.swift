import ElenathCore
import Foundation

/// A subject's home, from the moment it is chosen until library.json holds it.
@MainActor let homeSteps = [
    Step(name: "homes are chosen after the library changed outside") { try await $0.homesAfterChangeOutside() },
    Step(name: "a home is chosen before another Mac's is reported") { try await $0.homeBeforeReport() },
    Step(name: "a home is chosen before a newer version's library is reported") {
        try await $0.homeMeetsNewerLibrary()
    },
    Step(name: "a home that can't be saved stays, and Try Again saves it") { try await $0.homeSavedByTryAgain() },
    Step(name: "a home that can't be saved is saved when the library is read") { try await $0.homeSavedByReading() },
    Step(name: "another Mac chooses homes while one isn't saved") { try await $0.homesFromAnotherMac() },
    Step(name: "damaged homes arrive while one isn't saved") { try await $0.damagedHomesArrive() },
    Step(name: "a home is chosen while the library is read") { try await $0.homeWhileReading() },
    Step(name: "homes are chosen while one is being saved") { try await $0.homesWhileSaving() },
    Step(name: "another Mac's homes are set back while one is being saved") {
        try await $0.homesSetBackWhileSaving()
    },
    Step(name: "a home is set back while it is being saved, and its library is opened again") {
        try await $0.homeSetBackAndOpenedAgain()
    },
    Step(name: "a home is chosen while an older one can't be saved") { try await $0.homeWhileOlderOneFails() },
    Step(name: "a home is taken back while it can't be saved") { try await $0.homeTakenBack() },
    Step(name: "a home is refused again and again") { try await $0.homeAlwaysRefused() },
    Step(name: "an event and a home can't be saved") { try await $0.eventAndHomeNotSaved() },
    Step(name: "a home is saved under its alert") { try await $0.homeSavedUnderAlert() },
    Step(name: "the calendar changes outside Elenath behind the alert about a home") {
        try await $0.calendarChangesBehindHome()
    },
    Step(name: "a home waits while the library moves") { try await $0.homeWhileMoving() },
    Step(name: "a home isn't saved, and its library is opened again") { try await $0.homeInLibraryOpenedAgain() },
    Step(name: "a home isn't saved, and another library is opened") { try await $0.homeAndAnotherLibrary() },
    Step(name: "homes change before the calendar can be opened") { try await $0.homesBeforeOpening() },
    Step(name: "another library opens while a home is being saved") { try await $0.otherLibraryWhileSaving() },
    Step(name: "another library opens while the one before is read") { try await $0.otherLibraryWhileReading() },
    Step(name: "another library opens while a change waits") { try await $0.otherLibraryWhileWaiting() },
    Step(name: "a home is chosen when no library is open any more") { try await $0.homeWithoutLibrary() },
]

/// A number that closures count up.
@MainActor private final class Count {
    var value = 0
}

extension DemoSelfCheck {
    // MARK: - Another Mac, and files that can't be read or written

    func homesAfterChangeOutside() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let order = Array(model.spaces.map(\.id).reversed())
        try setReadable(false, libraryFile)
        await model.reloadSpaces()
        // No `await` from here to the homes, so that nothing reads the file before them.
        try setReadable(true, libraryFile)
        try changeLibrary { $0.spaces.reverse() }
        calendar.setHome(open, forSubject: subject)
        calendar.setHome(sealed, forSubject: subject)
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try check(model.spaces.map(\.id) == order, "the order from outside isn't shown")
        try check(try libraryInFile().spaces == order, "the order from outside was written over")
        try checkSaved(sealed, of: subject)
    }

    /// Nothing has said yet that library.json changed. Both homes are in it afterwards, and nobody chooses again.
    func homeBeforeReport() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let other = try otherSubjects(than: subject)[0]
        try chooseOutside([other: open])
        let readings = countReadings()
        calendar.setHome(sealed, forSubject: subject)
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkShown(open, of: other)
        try checkSaved(sealed, of: subject)
        try check(readings.value == 1, "the library was read again \(readings.value) times, not once")
    }

    /// The user hears why it can't be saved, at every try. First this version can't even show the library, then it can.
    func homeMeetsNewerLibrary() async throws {
        watchNothing()
        let (subject, sealed, _) = try newHomes()
        let words =
            "Elenath couldn't save the calendar's settings. "
            + "This library was saved by a newer version of Elenath. This version won't change it."
        var object = try jsonObject(in: libraryFile)
        object["schemaVersion"] = LibraryDocument.currentSchemaVersion + 1
        let showable = try JSONSerialization.data(withJSONObject: object)
        object["spaces"] = "changed in the newer version"
        for newer in [try JSONSerialization.data(withJSONObject: object), showable] {
            try newer.write(to: libraryFile, options: .atomic)
            calendar.setHome(sealed, forSubject: subject)
            for _ in 1...2 {
                try await calendarSaved()
                try check(calendar.saveError == words, said)
                closeAlert()
                calendar.retrySave()
            }
            try await calendarSaved()
            try check(try Data(contentsOf: libraryFile) == newer, "the newer library.json was written over")
            closeAlert()
        }
        try check(model.isReadOnly, "the library can still be changed")
    }

    func homeSavedByTryAgain() async throws {
        watchNothing()
        let (subject, sealed, _) = try newHomes()
        try await chooseWhileUnreadable(sealed, for: subject)
        await model.reloadSpaces()
        try checkShown(sealed, of: subject)
        calendar.retrySave()
        try await calendarSaved()
        try check(calendar.saveError == homeNotSaved, "after another try, \(said)")
        try checkShown(sealed, of: subject)
        closeAlert()
        try setReadable(true, libraryFile)
        calendar.retrySave()
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkSaved(sealed, of: subject)
    }

    /// Each reading tries again and says nothing.
    func homeSavedByReading() async throws {
        watchNothing()
        let (subject, sealed, _) = try newHomes()
        try await chooseWhileUnwritable(sealed, for: subject)
        for _ in 1...2 {
            await model.reloadSpaces()
            try checkShown(sealed, of: subject)
            try await calendarSaved()
            try check(calendar.saveError == nil, "the user was told again: \(said)")
        }
        try setWritable(true, libraryFolder)
        await model.reloadSpaces()
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkSaved(sealed, of: subject)
    }

    /// The other Mac gives one subject another home and takes a second one's away.
    func homesFromAnotherMac() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let others = try otherSubjects(than: subject)
        try await chooseWhileUnreadable(sealed, for: subject)
        try setReadable(true, libraryFile)
        try changeLibrary { $0.spaces.reverse() }
        try chooseOutside([others[0]: open, others[1]: nil])
        await model.reloadSpaces()
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkShown(open, of: others[0])
        try checkShown(nil, of: others[1])
        try checkSaved(sealed, of: subject)
    }

    func damagedHomesArrive() async throws {
        watchNothing()
        let (subject, sealed, _) = try newHomes()
        try await chooseWhileUnreadable(sealed, for: subject)
        try setReadable(true, libraryFile)
        try changeLibrary { $0.settings["calendar"] = .object(["homes": .array([])]) }
        await model.reloadSpaces()
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        for other in calendar.library.subjects.map(\.id) where other != subject {
            let entry = calendar.calendarSettings.entry(forSubject: other)
            try check(entry == .unreadable, "a subject isn't sealed after its home was damaged")
        }
        try checkSaved(sealed, of: subject)
    }

    // MARK: - While something is under way

    /// What is read is older than the home, whose save waits behind the reading.
    func homeWhileReading() async throws {
        watchNothing()
        let (subject, sealed, _) = try newHomes()
        let changes = countChangesOfHomes()
        let reading = Task { await model.reloadSpaces() }
        calendar.setHome(sealed, forSubject: subject)
        await reading.value
        try checkShown(sealed, of: subject)
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkSaved(sealed, of: subject)
        try check(changes.value == 1, "one home counted as \(changes.value) changes")
    }

    /// They go into library.json after it, together.
    func homesWhileSaving() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let other = try otherSubjects(than: subject)[0]
        let saves = Count()
        let running = Count()
        aroundSaves { number, save in
            saves.value = number
            running.value += 1
            defer { running.value -= 1 }
            guard running.value == 1 else { throw Failure(description: "two saves ran at once") }
            let saved = try await save()
            if number == 1 {
                self.calendar.setHome(open, forSubject: subject)
                self.calendar.setHome(sealed, forSubject: other)
            }
            return saved
        }
        calendar.setHome(sealed, forSubject: subject)
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try check(saves.value == 2, "there were \(saves.value) saves instead of two")
        try checkShown(sealed, of: other)
        try checkSaved(open, of: subject)
    }

    /// They arrive during the save, twice. The user sets two of them back before the save is answered: the one of the
    /// subject that is being saved before the other Mac's arrives, a second one after it. The third one stays.
    func homesSetBackWhileSaving() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let others = try otherSubjects(than: subject)
        let before = calendar.calendarSettings.homes
        let fromOutside = before[others[0]] == open ? sealed : open
        aroundSaves { number, save in
            guard number == 1 else { return try await save() }
            self.calendar.setHome(before[subject], forSubject: subject)
            for third in [nil, fromOutside] {
                try self.chooseOutside([subject: open, others[0]: fromOutside, others[1]: third])
                await self.model.reloadSpaces()
                try self.checkShown(before[subject], of: subject)
                try self.checkShown(fromOutside, of: others[0])
                try self.checkShown(third, of: others[1])
            }
            let saved = try await save()
            self.calendar.setHome(before[others[0]], forSubject: others[0])
            return saved
        }
        calendar.setHome(sealed, forSubject: subject)
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkShown(before[others[0]], of: others[0])
        try checkShown(fromOutside, of: others[1])
        try checkSaved(before[subject], of: subject)
    }

    /// The answer comes when the library was closed and is open again. Nobody knows by then whether the save got through.
    /// Try Again was clicked in between, for a second home that wasn't saved yet. A home that another Mac chooses later is
    /// shown.
    func homeSetBackAndOpenedAgain() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let other = try otherSubjects(than: subject)[0]
        let before = calendar.calendarSettings.homes[subject]
        let save = calendar.saveSettings
        for getsThrough in [true, false] {
            let openings = Count()
            aroundSaves { number, save in
                guard number == 1 else { return try await save() }
                if getsThrough { _ = try await save() }
                self.calendar.setHome(before, forSubject: subject)
                self.calendar.setHome(getsThrough ? open : nil, forSubject: other)
                self.model.closeLibrary()
                self.calendar.retrySave()
                try await self.settle(seconds: 0.1)
                try await self.openLibrary(at: self.root)
                openings.value += 1
                throw DocumentStoreError.unavailable("")
            }
            calendar.setHome(sealed, forSubject: subject)
            try await waitFor("the library to be opened again", seconds: 30) { openings.value == 1 }
            try check(calendar.saveError == nil, said)
            try checkShown(getsThrough ? open : nil, of: other)
            try checkSaved(before, of: subject)
            try chooseOutside([subject: open])
            await model.reloadSpaces()
            try await calendarSaved()
            try checkSaved(open, of: subject)

            calendar.saveSettings = save
            calendar.setHome(before, forSubject: subject)
            try await calendarSaved()
        }
    }

    /// The user knows about the older one. Choosing the newer one again then saves it.
    func homeWhileOlderOneFails() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        try await chooseWhileUnwritable(open, for: subject)
        aroundSaves { number, save in
            if number == 1 {
                self.calendar.setHome(sealed, forSubject: subject)
            }
            return try await save()
        }
        await model.reloadSpaces()
        try await calendarSaved()
        try check(calendar.saveError != nil, "nobody said that the newer home isn't saved")
        try checkShown(sealed, of: subject)
        closeAlert()
        try setWritable(true, libraryFolder)
        let changes = countChangesOfHomes()
        calendar.setHome(sealed, forSubject: subject)
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkSaved(sealed, of: subject)
        try check(changes.value == 0, "the home that was shown already counted as a change")
    }

    /// Nothing is left to save then, so a home that another Mac chooses later is shown.
    func homeTakenBack() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let old = calendar.calendarSettings.homes[subject]
        try setWritable(false, libraryFolder)
        aroundSaves { _, save in
            self.calendar.setHome(old, forSubject: subject)
            return try await save()
        }
        calendar.setHome(sealed, forSubject: subject)
        try await calendarSaved()
        try setWritable(true, libraryFolder)
        try check(calendar.saveError == nil, said)
        try checkSaved(old, of: subject)
        try chooseOutside([subject: open])
        await model.reloadSpaces()
        try await calendarSaved()
        try checkSaved(open, of: subject)
    }

    /// The file is another one whenever Elenath wants to save, also right after it was read.
    func homeAlwaysRefused() async throws {
        watchNothing()
        let (subject, sealed, _) = try newHomes()
        let saves = Count()
        aroundSaves { number, _ in
            saves.value = number
            throw DocumentStoreError.changedOnDisk
        }
        let readings = countReadings()
        calendar.setHome(sealed, forSubject: subject)
        try await calendarSaved()
        try check(saves.value == 2, "there were \(saves.value) saves instead of two")
        try check(readings.value == 1, "the library was read \(readings.value) times instead of once")
        try check(calendar.saveError == homeNotSaved, said)
        try checkShown(sealed, of: subject)
    }

    /// They are in two files, and each has an alert of its own, in the order they failed. Try Again tries both, and
    /// what the other one would have said is over.
    func eventAndHomeNotSaved() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let folders = [libraryFolder, root.appending(path: "Calendar/.ithil")]
        let words = ["couldn't save your latest changes", "couldn't save the calendar's settings"]
        for (home, eventFirst) in [(sealed, true), (open, false)] {
            for folder in folders { try setWritable(false, folder) }
            if eventFirst { addEvent("Not saved") }
            try await calendarSaved()
            calendar.setHome(home, forSubject: subject)
            try await calendarSaved()
            if !eventFirst { addEvent("Not saved either") }
            try await calendarSaved()
            try await alertSays(notSaved, words[eventFirst ? 0 : 1])

            // Both fail again, and the other one for another reason.
            let other = eventFirst ? libraryFile : eventsFile
            try setReadable(false, other)
            try await click("Try Again")
            try await calendarSaved()
            let messages = (calendar.saveError ?? "").components(separatedBy: "\n\n")
            let expected = eventFirst ? [words[0], homeNotSaved] : [CalendarMessages.changesStillOpen, words[1]]
            try check(messages.count == 2 && zip(messages, expected).allSatisfy { $0.contains($1) }, said)

            try await alertSays(notSaved)
            try setReadable(true, other)
            for folder in folders { try setWritable(true, folder) }
            try await click("Try Again")
            try await calendarSaved()
            try await noAlertComes()
            try checkFileHoldsWhatIsShown()
            try checkSaved(home, of: subject)
        }
    }

    /// First by a reading, then because the user takes it back.
    func homeSavedUnderAlert() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        for home in [sealed, open] {
            try setReadable(false, libraryFile)
            await model.reloadSpaces()
            calendar.setHome(home, forSubject: subject)
            try await alertSays(notSaved, homeNotSaved)
            if home == sealed {
                try setReadable(true, libraryFile)
                await model.reloadSpaces()
            } else {
                calendar.setHome(sealed, forSubject: subject)
            }
            try await noAlertComes()
        }
        try setReadable(true, libraryFile)
        try checkSaved(sealed, of: subject)
    }

    /// The user hears that a change is gone when one is, and Try Again for the home doesn't take that away. It doesn't
    /// say so either when there was no change.
    func calendarChangesBehindHome() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        for (home, isChanged) in [(sealed, false), (open, true)] {
            try setReadable(false, libraryFile)
            await model.reloadSpaces()
            calendar.setHome(home, forSubject: subject)
            try await alertSays(notSaved, homeNotSaved)
            _ = try changeOutside(keeping(2))
            if isChanged { addEvent("Refused") }
            try await calendarSaved()
            try setReadable(true, libraryFile)
            try await click("Try Again")
            try await calendarSaved()
            try checkSaved(home, of: subject)
            if isChanged {
                try await alertSays(notSaved, refused)
                try await click("OK")
            }
            try await noAlertComes()
        }
    }

    /// The move fails in the end. The user clicked Try Again during it, so the home is saved as soon as it can be.
    func homeWhileMoving() async throws {
        watchNothing()
        let (subject, sealed, _) = try newHomes()
        try await chooseWhileUnreadable(sealed, for: subject)
        try setReadable(true, libraryFile)
        let before = try Data(contentsOf: libraryFile)
        calendar.isMovingLibrary = true
        await model.reloadSpaces()
        calendar.retrySave()
        try check(!calendar.hasPendingSaves, "a save started while the library moves")
        try await settle(seconds: 0.2)
        try check(try Data(contentsOf: libraryFile) == before, "library.json was written while the library moves")
        calendar.isMovingLibrary = false
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkSaved(sealed, of: subject)
    }

    // MARK: - The library closes

    /// First in another place, as after a move. Then while the home is being saved, before anyone could say that this
    /// failed.
    func homeInLibraryOpenedAgain() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        try await chooseWhileUnreadable(sealed, for: subject)
        try setReadable(true, libraryFile)
        let moved = root.deletingLastPathComponent().appending(path: "Moved", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: root, to: moved)
        try await openLibrary(at: moved)
        try check(calendar.saveError == nil, said)
        try checkSaved(sealed, of: subject)

        aroundSaves { number, _ in
            if number == 1 {
                try await self.openLibrary(at: moved)
            }
            throw DocumentStoreError.unavailable("")
        }
        calendar.setHome(open, forSubject: subject)
        try await waitFor("the library to be opened again", seconds: 30) { calendar.saveError != nil }
        try await calendarOpened()
        try check(calendar.saveError == homeNotSaved, said)
        try checkShown(open, of: subject)
    }

    func homeAndAnotherLibrary() async throws {
        watchNothing()
        let (subject, sealed, _) = try newHomes()
        let other = try await makeOtherLibrary()
        try await openLibrary(at: other)
        let homes = calendar.calendarSettings
        try await openLibrary(at: root)
        try await chooseWhileUnreadable(sealed, for: subject)
        let (catalog, snapshot) = try await readLibrary(at: other)
        model.closeLibrary()
        // The app shows its spaces before it opens its calendar, though right before.
        model.services = Services(catalog: catalog, root: other, safetyDirectory: safetyDirectory)
        model.rootURL = other
        let before = try Data(contentsOf: libraryFile)
        model.apply(snapshot)
        try await settle(seconds: 0.2)
        try check(try Data(contentsOf: libraryFile) == before, "a closed calendar saved into another library")
        model.didOpen(snapshot, catalog: catalog, root: other, safetyDirectory: safetyDirectory)
        try await calendarOpened()
        try check(calendar.saveError == nil, said)
        try check(calendar.calendarSettings == homes, "another library shows a home from the one before")
        try checkSaved(homes.homes[subject], of: subject)
    }

    /// One was chosen before the library closed and is saved since it is open again, the other one comes from another
    /// Mac. The calendar opens after that, and brings back nothing that was read with the library.
    func homesBeforeOpening() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let other = try otherSubjects(than: subject)[0]
        try await chooseWhileUnwritable(sealed, for: subject)
        let events = root.appending(path: "Calendar/.ithil/events.json")
        try setReadable(false, events)
        let (catalog, snapshot) = try await readLibrary(at: root)
        model.closeLibrary()
        model.didOpen(snapshot, catalog: catalog, root: root, safetyDirectory: safetyDirectory)
        try await waitFor("the first try", seconds: 5) { calendar.state != .loading }
        try setWritable(true, libraryFolder)
        try chooseOutside([other: open])
        let order = Array(model.spaces.map(\.id).reversed())
        try changeLibrary { $0.spaces.reverse() }
        await model.reloadSpaces()
        calendar.work(in: .space(sealed.space))
        try await calendarSaved()
        try setReadable(true, events)
        await calendar.reloadFromDisk()?.value
        try await calendarOpened()
        try checkShown(open, of: other)
        try checkSaved(sealed, of: subject)
        try check(calendar.spaces.map(\.id) == order, "the spaces are shown as they were before")
        try check(calendar.workplace == .space(sealed.space), "the calendar works somewhere else")
        try check(calendar.saveError == nil, said)
    }

    /// A save of the library before is answered while one of the other library is on its way. It changes nothing there.
    func otherLibraryWhileSaving() async throws {
        watchNothing()
        let (subject, sealed, open) = try newHomes()
        let third = try otherSubjects(than: subject)[0]
        let homeOfThird = calendar.calendarSettings.homes[third]
        let other = try await makeOtherLibrary()
        let save = calendar.saveSettings
        let read = calendar.readLibraryAgain
        for answer in Answer.allCases {
            try await openLibrary(at: root)
            let readings = Count()
            let answers = Count()
            let running = Count()
            let openOther: @MainActor () async throws -> Void = {
                try await self.openLibrary(at: other)
                self.calendar.setHome(open, forSubject: subject)
                try await self.waitFor("the other library's save", seconds: 10) { running.value == 1 }
                answers.value += 1
            }
            calendar.readLibraryAgain = {
                readings.value += 1
                if answer == .refusedThenRead {
                    try? await openOther()
                }
                await read?()
            }
            aroundSaves { number, save in
                guard number == 1 else {
                    // The other library's save, which takes longer than the answer to the first one.
                    running.value += 1
                    defer { running.value -= 1 }
                    while answers.value == 0 {
                        try await Task.sleep(for: .milliseconds(5))
                    }
                    try await Task.sleep(for: .milliseconds(100))
                    guard running.value == 1, self.calendar.hasPendingSaves else {
                        throw Failure(description: "the library before saved too, or ended this one's saving")
                    }
                    return try await save()
                }
                guard answer != .refusedThenRead else { throw DocumentStoreError.changedOnDisk }
                var saved = try await save()
                // As if another Mac had chosen it, and then a change that only the library before may get.
                saved.setHome(sealed, forSubject: third)
                self.calendar.setHome(nil, forSubject: third)
                try await openOther()
                switch answer {
                case .saved, .refusedThenRead: return saved
                case .refused: throw DocumentStoreError.changedOnDisk
                case .failed: throw DocumentStoreError.unavailable("")
                }
            }
            calendar.setHome(sealed, forSubject: subject)
            try await waitFor("the other library to open", seconds: 30) { answers.value == 1 }
            try await calendarSaved()
            try check(calendar.saveError == nil, "\(answer): \(said)")
            try check(model.rootURL == other, "\(answer): the other library isn't open")
            try checkShown(homeOfThird, of: third)
            try checkSaved(open, of: subject)
            let expected = answer == .refusedThenRead ? 1 : 0
            try check(readings.value == expected, "\(answer): a library was read again \(readings.value) times")

            // Both libraries as they were, for the next answer.
            calendar.saveSettings = save
            calendar.readLibraryAgain = read
            for library in [other, root] {
                try await openLibrary(at: library)
                calendar.setHome(nil, forSubject: subject)
                try await calendarSaved()
            }
        }
    }

    /// Both libraries have a space called Uni, and the change was meant for the first one's. It is made in neither.
    func otherLibraryWhileWaiting() async throws {
        watchNothing()
        let other = try await makeOtherLibrary()
        guard let shown = model.spaces.first(where: { $0.name == "Uni" }) else {
            throw Failure(description: "the demo library has no Uni space")
        }
        var edited = shown
        edited.isSealed = true
        edited.name = "University"
        let (catalog, snapshot) = try await readLibrary(at: other)
        try check(
            snapshot.spaces.contains { $0.name == shown.name && !$0.isSealed }, "the other library has no such space")
        let (before, end) = AsyncStream.makeStream(of: Void.self)
        model.run(
            "Before",
            UndoableStep { _ in
                for await _ in before {}
                return nil
            })
        model.updateSpace(from: shown, to: edited)
        model.closeLibrary()
        model.didOpen(snapshot, catalog: catalog, root: other, safetyDirectory: safetyDirectory)
        end.finish()
        await model.lastStep?.value
        try check(reported == nil, "the app said: \(reported ?? "nothing")")
        try check(model.spaces == snapshot.spaces, "the change was made in the other library")
        for root in [root, other] {
            let spaces = try await readLibrary(at: root).snapshot.spaces
            try check(spaces.contains { $0.name == shown.name && !$0.isSealed }, "the change is in \(root.path)")
        }
        try await calendarOpened()
    }

    /// How a save ends for a library that isn't open any more.
    private enum Answer: CaseIterable { case saved, refused, refusedThenRead, failed }

    /// What happened to the library before when it is read once more.
    private enum LibraryBefore: CaseIterable { case asItWas, unreadable, gone }

    /// The answer about the library before changes nothing: neither its spaces, read or remembered, nor that its folder
    /// is gone.
    func otherLibraryWhileReading() async throws {
        watchNothing()
        let other = try await makeOtherLibrary()
        try changeLibrary(in: other.appending(path: ".elenath/library.json")) { $0.spaces.reverse() }
        let file = libraryFile
        for before in LibraryBefore.allCases {
            // It has been read by then, so that it opens before the answer comes.
            let (catalog, snapshot) = try await readLibrary(at: other)
            try check(snapshot.spaces != model.spaces, "both libraries have the same spaces")
            switch before {
            case .asItWas: break
            case .unreadable: try setReadable(false, file)
            case .gone: try FileManager.default.removeItem(at: root)
            }
            let reading = Task { await model.reloadSpaces() }
            await Task.yield()
            model.closeLibrary()
            model.didOpen(snapshot, catalog: catalog, root: other, safetyDirectory: safetyDirectory)
            await reading.value
            try check(model.state == .ready && model.rootURL == other, "\(before): the library before closed this one")
            try check(model.spaces == snapshot.spaces, "\(before): the spaces of the library before are shown")
            try await calendarOpened()
            if before != .gone {
                try setReadable(true, file)
                try await openLibrary(at: root)
            }
        }
    }

    /// Nobody can save it, and that is no news.
    func homeWithoutLibrary() async throws {
        let (subject, sealed, _) = try newHomes()
        model.services = nil
        calendar.setHome(sealed, forSubject: subject)
        try await calendarSaved()
        try check(calendar.saveError == nil, said)
        try checkShown(sealed, of: subject)
    }

    // MARK: - Helpers

    /// Nothing is read again but what the step reads. It has nothing before it to wait for, unlike `holdWatcher()`.
    private func watchNothing() {
        model.stepsInFlight += 1
    }

    /// The user has read what isn't saved.
    private func closeAlert() {
        model.alerts.remove(.calendarNotSaved, .homeNotSaved, .changeGone)
    }

    /// What the alert says while library.json can't be read.
    private var homeNotSaved: String { CalendarMessages.settingsSaveFailed(DocumentStoreError.unavailable("")) }

    /// The first subject, and homes for it in two spaces where it isn't: a sealed one, and one that mixes.
    private func newHomes() throws -> (subject: UUID, sealed: SubjectHome, open: SubjectHome) {
        guard let subject = calendar.library.subjects.first?.id else { throw Failure(description: "no subjects") }
        let spaces = model.spaces.filter { $0.id != calendar.calendarSettings.homes[subject]?.space }
        guard let sealed = spaces.first(where: \.isSealed), let open = spaces.first(where: { !$0.isSealed }) else {
            throw Failure(description: "there are too few spaces")
        }
        return (subject, SubjectHome(space: sealed.id), SubjectHome(space: open.id))
    }

    /// At least two more subjects that have a home.
    private func otherSubjects(than subject: UUID) throws -> [UUID] {
        let others = calendar.library.subjects.map(\.id).filter {
            $0 != subject && calendar.calendarSettings.homes[$0] != nil
        }
        try check(others.count >= 2, "there are too few subjects with a home")
        return others
    }

    /// Chooses a home while library.json can't be read, and closes the alert that says so.
    private func chooseWhileUnreadable(_ home: SubjectHome, for subject: UUID) async throws {
        try setReadable(false, libraryFile)
        await model.reloadSpaces()
        calendar.setHome(home, forSubject: subject)
        try await calendarSaved()
        try check(calendar.saveError == homeNotSaved, said)
        try checkShown(home, of: subject)
        closeAlert()
    }

    /// The same while library.json can be read and not written, as on a full disk.
    private func chooseWhileUnwritable(_ home: SubjectHome, for subject: UUID) async throws {
        try setWritable(false, libraryFolder)
        calendar.setHome(home, forSubject: subject)
        try await calendarSaved()
        try check(calendar.saveError?.hasPrefix("Elenath couldn't save the calendar's settings.") == true, said)
        try checkShown(home, of: subject)
        closeAlert()
    }

    private var libraryFolder: URL { libraryFile.deletingLastPathComponent() }

    private typealias Save = @MainActor () async throws -> CalendarSettings

    /// Runs `body` instead of each save of the calendar's settings, with its number and the save itself.
    private func aroundSaves(_ body: @escaping @MainActor (Int, Save) async throws -> CalendarSettings) {
        guard let save = calendar.saveSettings else { return }
        let saves = Count()
        calendar.saveSettings = { edited, shown in
            saves.value += 1
            return try await body(saves.value) { try await save(edited, shown) }
        }
    }

    /// Counts how often the calendar has the library read again.
    private func countReadings() -> Count {
        let readings = Count()
        calendar.readLibraryAgain = { [read = calendar.readLibraryAgain] in
            readings.value += 1
            await read?()
        }
        return readings
    }

    /// Counts how often the calendar says that event files may belong to another space.
    private func countChangesOfHomes() -> Count {
        let changes = Count()
        calendar.eventFilesMayHaveChanged = { _ in changes.value += 1 }
        return changes
    }

    private func checkShown(_ home: SubjectHome?, of subject: UUID) throws {
        let shown = calendar.calendarSettings.homes[subject]
        try check(shown == home, "the home shown is \(name(of: shown)), not \(name(of: home))")
    }

    /// The home is shown, and library.json holds just what is shown.
    private func checkSaved(_ home: SubjectHome?, of subject: UUID) throws {
        try checkShown(home, of: subject)
        let inFile = CalendarSettings(from: try libraryInFile().settings)
        try check(
            inFile == calendar.calendarSettings,
            "library.json holds other settings than those shown, with the home \(name(of: inFile.homes[subject]))")
    }

    private func name(of home: SubjectHome?) -> String {
        guard let home else { return "none" }
        return model.spaces.first { $0.id == home.space }?.name ?? "in a space that is gone"
    }

    private func libraryInFile() throws -> LibraryDocument {
        try DocumentCodec.decode(LibraryDocument.self, from: Data(contentsOf: libraryFile)).document
    }

    /// Changes library.json as another Mac would.
    private func changeLibrary(_ change: (inout LibraryDocument) -> Void) throws {
        try changeLibrary(in: libraryFile, change)
    }

    /// Chooses homes on another Mac, or takes them away.
    private func chooseOutside(_ homes: [UUID: SubjectHome?]) throws {
        try changeLibrary { library in
            var settings = CalendarSettings(from: library.settings)
            for (subject, home) in homes { settings.setHome(home, forSubject: subject) }
            settings.written(into: &library.settings)
        }
    }

    private func changeLibrary(in file: URL, _ change: (inout LibraryDocument) -> Void) throws {
        var library = try DocumentCodec.decode(LibraryDocument.self, from: Data(contentsOf: file)).document
        change(&library)
        try DocumentCodec.encode(library, savedAt: Date()).write(to: file, options: .atomic)
    }

    /// A second library beside the first one: the demo's too, with an id of its own.
    private func makeOtherLibrary() async throws -> URL {
        let folder = safetyDirectory.deletingLastPathComponent().appending(path: "Another", directoryHint: .isDirectory)
        let root = folder.appending(path: "Library", directoryHint: .isDirectory)
        let safety = folder.appending(path: "Safety", directoryHint: .isDirectory)
        let files = LocalFileSystem()
        try files.createDirectory(at: root)
        try files.createDirectory(at: safety)
        _ = try await DemoLibrary.write(
            to: root, safetyDirectory: safety, now: Date(), timeZone: .current, fileSystem: files)
        try changeLibrary(in: root.appending(path: ".elenath/library.json")) { $0.id = LibraryID() }
        return root
    }
}
