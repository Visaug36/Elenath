import ElenathCore
import Foundation
import Testing

/// Elenath's calendar settings in library.json: each subject's home, kept out of events.json.
struct CalendarSettingsTests {
    private let physics = UUID(uuidString: "8E2F0000-0000-4000-8000-000000000001")!
    private let shifts = UUID(uuidString: "8E2F0000-0000-4000-8000-000000000002")!
    private let clubs = UUID(uuidString: "8E2F0000-0000-4000-8000-000000000003")!
    private let uni = SpaceID(UUID(uuidString: "5B1D0000-0000-4000-8000-000000000001")!)
    private let redCross = SpaceID(UUID(uuidString: "5B1D0000-0000-4000-8000-000000000002")!)

    @Test func homesRoundTripThroughLibrarySettings() {
        var settings = CalendarSettings(calendarID: physics)
        settings.setHome(SubjectHome(space: uni, folder: ItemPath("Physics/Lectures")!), forSubject: physics)
        settings.setHome(SubjectHome(space: uni), forSubject: shifts)
        var stored: [String: JSONValue] = ["appearance": .string("night")]
        settings.written(into: &stored)

        let read = CalendarSettings(from: stored)
        #expect(read == settings)
        #expect(read.calendarID == physics)
        #expect(
            read.entry(forSubject: physics) == .home(SubjectHome(space: uni, folder: ItemPath("Physics/Lectures")!)))
        #expect(read.entry(forSubject: shifts) == .home(SubjectHome(space: uni, folder: .root)))
        #expect(stored["appearance"] == .string("night"))
    }

    @Test func theStoredShapeIsTheDocumentedOne() {
        var settings = CalendarSettings()
        settings.setHome(SubjectHome(space: uni, folder: ItemPath("Physics")!), forSubject: physics)
        var stored: [String: JSONValue] = [:]
        settings.written(into: &stored)
        let expected: JSONValue = .object([
            "homes": .object([
                physics.uuidString: .object([
                    "space": .string(uni.rawValue.uuidString), "folder": .string("Physics"),
                ])
            ])
        ])
        #expect(stored["calendar"] == expected)
    }

    @Test func noSettingsWriteNothing() {
        var stored: [String: JSONValue] = ["appearance": .string("dawn")]
        CalendarSettings().written(into: &stored)
        #expect(stored == ["appearance": .string("dawn")])
    }

    @Test func anEventWithoutASubjectOrASubjectWithoutAnEntryHasNoHome() {
        let settings = CalendarSettings()
        #expect(settings.entry(forSubject: nil) == SubjectHomeEntry.none)
        #expect(settings.entry(forSubject: physics) == SubjectHomeEntry.none)
    }

    @Test func keysThisVersionDoesntKnowAreKept() {
        let stored: [String: JSONValue] = [
            "calendar": .object([
                "homes": .object([
                    physics.uuidString: .object([
                        "space": .string(uni.rawValue.uuidString), "folder": .string(""), "colorHint": .string("x"),
                    ]),
                    "not-a-subject": .string("kept"),
                ]),
                "weekStartsOn": .number(2),
            ])
        ]
        var settings = CalendarSettings(from: stored)
        settings.setHome(SubjectHome(space: uni), forSubject: shifts)
        var written = stored
        settings.written(into: &written)
        guard case .object(let calendar) = written["calendar"], case .object(let homes) = calendar["homes"] else {
            Issue.record("No calendar settings were written")
            return
        }
        #expect(calendar["weekStartsOn"] == .number(2))
        #expect(homes["not-a-subject"] == .string("kept"))
        #expect(homes.count == 3)
    }

    /// A damaged entry fails closed: it may have named a sealed space.
    @Test func anEntryThatCantBeReadIsUnreadableAndKept() {
        let damaged: [String: JSONValue] = [
            "calendar": .object([
                "homes": .object([
                    physics.uuidString: .object(["space": .string("not an id")]),
                    shifts.uuidString: .string("Red Cross"),
                ])
            ])
        ]
        var settings = CalendarSettings(from: damaged)
        #expect(settings.entry(forSubject: physics) == .unreadable)
        #expect(settings.entry(forSubject: shifts) == .unreadable)
        var written: [String: JSONValue] = [:]
        settings.written(into: &written)
        #expect(written == damaged)

        // Giving the subject a home replaces the damaged entry.
        settings.setHome(SubjectHome(space: uni), forSubject: physics)
        #expect(settings.entry(forSubject: physics) == .home(SubjectHome(space: uni)))
        settings.setHome(nil, forSubject: shifts)
        #expect(settings.entry(forSubject: shifts) == SubjectHomeEntry.none)
        written = [:]
        settings.written(into: &written)
        guard case .object(let calendar) = written["calendar"], case .object(let homes) = calendar["homes"] else {
            Issue.record("No calendar settings were written")
            return
        }
        #expect(homes.count == 1)
    }

    /// A folder that isn't a folder of notes reads as the top of the space; the space still counts.
    @Test func aHomeFolderOutsideTheNotesIsTheTopOfTheSpace() {
        for folder in ["../Elsewhere", "/Users", ".space", "Physics/Attachments", "Sketches.board", "a//b"] {
            let stored: [String: JSONValue] = [
                "calendar": .object([
                    "homes": .object([
                        physics.uuidString: .object([
                            "space": .string(uni.rawValue.uuidString), "folder": .string(folder),
                        ])
                    ])
                ])
            ]
            #expect(
                CalendarSettings(from: stored).entry(forSubject: physics) == .home(SubjectHome(space: uni)),
                "\(folder)")
        }
    }

    @Test func theCatalogKeepsTheLibrarysOtherSettings() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let library = LibraryDocument(id: LibraryID(), settings: ["appearance": .string("night")])
        try fixture.write(
            String(decoding: try DocumentCodec.encode(library, savedAt: LibraryFixture.start), as: UTF8.self),
            to: ".elenath/library.json")
        let snapshot = try await fixture.catalog.open()
        #expect(snapshot.calendarSettings == CalendarSettings())

        var settings = snapshot.calendarSettings
        settings.calendarID = physics
        settings.setHome(SubjectHome(space: uni), forSubject: physics)
        try await fixture.catalog.saveCalendarSettings(settings, changedFrom: snapshot.calendarSettings)

        let reopened = try await fixture.catalog.open()
        #expect(reopened.calendarSettings == settings)
        let data = try Data(contentsOf: fixture.url(".elenath/library.json"))
        let stored = try DocumentCodec.decode(LibraryDocument.self, from: data).document
        #expect(stored.settings["appearance"] == .string("night"))
    }

    // MARK: - Found in the review for 0.2.0

    /// `calendar` or its `homes` that isn't an object at all may have named a sealed space for any subject:
    /// every subject's home is unreadable, and the value is written back as it was found until the app
    /// settles it.
    @Test func damagedSettingsFailClosedAndAreKeptAsFound() {
        let values: [JSONValue] = [.array([.string("x")]), .string("Red Cross"), .number(1), .null]
        var stored: [[String: JSONValue]] = values.map { ["calendar": .object(["homes": $0])] }
        stored += values.dropLast().map { ["calendar": $0] }
        for damaged in stored {
            let settings = CalendarSettings(from: damaged)
            #expect(settings.isDamaged, "\(damaged)")
            #expect(settings.entry(forSubject: physics) == .unreadable, "\(damaged)")
            #expect(settings.entry(forSubject: nil) == SubjectHomeEntry.none)
            var written: [String: JSONValue] = [:]
            settings.written(into: &written)
            #expect(written == damaged, "\(damaged)")
        }
    }

    /// Settling damage gives each of the calendar's subjects an entry that can't be read (its events stay
    /// sealed until it gets a home) and keeps what was found; a subject made later has no home, as usual.
    @Test func settledDamageKeepsEachSubjectSealedUntilItHasAHome() {
        let found: JSONValue = .array([.string("x")])
        var settings = CalendarSettings(from: [
            "calendar": .object(["id": .string(physics.uuidString), "homes": found])
        ])
        let settled = settings.settleDamage(subjects: [physics, shifts])
        #expect(settled && !settings.isDamaged)
        let settledAgain = settings.settleDamage(subjects: [physics])
        #expect(!settledAgain)
        #expect(settings.calendarID == physics)
        #expect(settings.entry(forSubject: physics) == .unreadable)
        #expect(settings.entry(forSubject: shifts) == .unreadable)
        #expect(settings.entry(forSubject: UUID()) == SubjectHomeEntry.none)

        var written: [String: JSONValue] = [:]
        settings.written(into: &written)
        let reread = CalendarSettings(from: written)
        #expect(reread.entry(forSubject: physics) == .unreadable)
        #expect(reread.entry(forSubject: shifts) == .unreadable)
        guard case .object(let calendar) = written["calendar"] else {
            Issue.record("No calendar settings were written")
            return
        }
        #expect(calendar["foundUnreadable"] == found)

        settings.setHome(SubjectHome(space: uni), forSubject: physics)
        #expect(settings.entry(forSubject: physics) == .home(SubjectHome(space: uni)))
    }

    /// Two entries for one subject (keys that differ only in letter case): which counts would depend on the
    /// order they are read in, so neither does.
    @Test func twoEntriesForOneSubjectAreUnreadable() {
        let sealed = SpaceID(UUID(uuidString: "5B1D0000-0000-4000-8000-000000000002")!)
        let stored: [String: JSONValue] = [
            "calendar": .object([
                "homes": .object([
                    shifts.uuidString: .object(["space": .string(sealed.rawValue.uuidString)]),
                    shifts.uuidString.lowercased(): .object(["space": .string(uni.rawValue.uuidString)]),
                ])
            ])
        ]
        let settings = CalendarSettings(from: stored)
        #expect(settings.entry(forSubject: shifts) == .unreadable)
        var written: [String: JSONValue] = [:]
        settings.written(into: &written)
        #expect(written == stored)
    }

    /// A subject's new home is backed up at once, as a space's seal is: a library recovered from a backup
    /// (on another Mac, without the safety copy) still keeps a sealed subject's events sealed.
    @Test func aNewHomeSurvivesRecoveryFromABackup() async throws {
        let fixture = try await LibraryFixture()
        defer { fixture.remove() }
        let redCross = try await fixture.space("Red Cross", sealed: true)
        fixture.clock.advance(by: 20 * 60)
        let shown = await fixture.catalog.calendarSettings()
        var settings = shown
        settings.setHome(SubjectHome(space: redCross.id), forSubject: shifts)
        try await fixture.catalog.saveCalendarSettings(settings, changedFrom: shown)

        try FileManager.default.removeItem(at: fixture.url(".elenath/library.json"))
        try? FileManager.default.removeItem(at: fixture.safety)
        let catalog = LibraryCatalog(
            root: fixture.root, safetyDirectory: fixture.safety, fileSystem: fixture.fileSystem,
            timeSource: fixture.clock)
        let snapshot = try await catalog.open()
        #expect(snapshot.calendarSettings.entry(forSubject: shifts) == .home(SubjectHome(space: redCross.id)))
    }

    // MARK: - Taking only what was changed

    /// The user changed the settings as they were shown, and library.json says something else by now.
    @Test func onlyWhatWasChangedIsTaken() {
        let shown = CalendarSettings(calendarID: physics, homes: [physics: SubjectHome(space: uni)])
        let now = CalendarSettings(from: [
            "calendar": .object([
                "id": .string(shifts.uuidString),
                "homes": .object([
                    physics.uuidString: .object(["space": .string(redCross.rawValue.uuidString)]),
                    shifts.uuidString: .object(["space": .string(redCross.rawValue.uuidString)]),
                    UUID().uuidString: .string("can't be read"),
                    "not-a-subject": .string("kept"),
                ]),
                "weekStartsOn": .number(2),
            ])
        ])
        #expect(now.applying(changesFrom: shown, to: shown) == now)

        let changes: [(inout CalendarSettings) -> Void] = [
            { $0.calendarID = clubs },
            { $0.setHome(SubjectHome(space: uni, folder: ItemPath("Physics")!), forSubject: physics) },
            { $0.setHome(nil, forSubject: physics) },
            { $0.setHome(SubjectHome(space: uni), forSubject: clubs) },
        ]
        for change in changes {
            var edited = shown
            change(&edited)
            var expected = now
            change(&expected)
            #expect(now.applying(changesFrom: shown, to: edited) == expected)
        }
    }

    @Test func homesChosenOnTwoMacsAreBothKept() {
        let shown = CalendarSettings(homes: [physics: SubjectHome(space: uni), shifts: SubjectHome(space: uni)])
        var here = shown
        here.setHome(SubjectHome(space: uni, folder: ItemPath("Physics")!), forSubject: physics)
        var there = shown
        there.setHome(SubjectHome(space: redCross), forSubject: shifts)

        var both = here
        both.setHome(SubjectHome(space: redCross), forSubject: shifts)
        #expect(there.applying(changesFrom: shown, to: here) == both)
        #expect(here.applying(changesFrom: shown, to: there) == both)
    }

    /// An entry that can't be read gives way to what the user chooses. It is nobody's choice itself, so it takes no
    /// home away. A subject without a home is never sealed, so there it counts.
    @Test func anEntryThatCantBeReadGivesWayAndTakesNothingAway() {
        let unreadable = CalendarSettings(from: [
            "calendar": .object([
                "homes": .object([physics.uuidString: .string("Uni"), shifts.uuidString: .object([:])])
            ])
        ])
        var edited = unreadable
        edited.setHome(SubjectHome(space: uni), forSubject: physics)
        #expect(edited.entry(forSubject: shifts) == .unreadable)
        #expect(unreadable.applying(changesFrom: unreadable, to: edited) == edited)
        edited.setHome(nil, forSubject: shifts)
        #expect(unreadable.applying(changesFrom: unreadable, to: edited) == edited)

        let sealed = CalendarSettings(homes: [physics: SubjectHome(space: redCross)])
        let damaged = CalendarSettings(from: ["calendar": .string("Red Cross")])
        #expect(sealed.applying(changesFrom: sealed, to: damaged) == sealed)
        let both = sealed.applying(changesFrom: sealed, to: unreadable)
        #expect(both.entry(forSubject: physics) == .home(SubjectHome(space: redCross)))
        #expect(both.entry(forSubject: shifts) == .unreadable)
    }

    /// Another Mac settled the damage for a calendar that doesn't have Clubs yet. Clubs has no entry then, which would
    /// mean that it is never sealed.
    @Test func aSubjectThatAnotherMacDidNotKnowStaysSealed() {
        let damaged = CalendarSettings(from: ["calendar": .string("Red Cross")])
        var here = damaged
        _ = here.settleDamage(subjects: [physics, clubs])
        var there = damaged
        _ = there.settleDamage(subjects: [physics])
        there.setHome(SubjectHome(space: uni), forSubject: physics)

        // Seen as damaged here, and seen as the other Mac settled it.
        for shown in [damaged, there] {
            let now = there.applying(changesFrom: shown, to: here)
            #expect(now.entry(forSubject: physics) == .home(SubjectHome(space: uni)))
            #expect(now.entry(forSubject: clubs) == .unreadable)
            var written: [String: JSONValue] = [:]
            now.written(into: &written)
            #expect(CalendarSettings(from: written) == now)
        }
    }

    /// The app settled the damage for the calendar's subjects, and the user gave one of them a home.
    @Test func damageSettledHereIsSettledUnlessAnotherMacDidIt() {
        let shown = CalendarSettings(from: ["calendar": .object(["homes": .array([.string("x")])])])
        var edited = shown
        _ = edited.settleDamage(subjects: [physics, shifts])
        edited.calendarID = clubs
        edited.setHome(SubjectHome(space: uni), forSubject: physics)

        // Still damaged in library.json, in another way: each subject but the one with a home stays sealed.
        let now = CalendarSettings(from: ["calendar": .string("Red Cross")])
        let settled = now.applying(changesFrom: shown, to: edited)
        var written: [String: JSONValue] = [:]
        settled.written(into: &written)
        let home: JSONValue = .object(["space": .string(uni.rawValue.uuidString), "folder": .string("")])
        #expect(
            written == [
                "calendar": .object([
                    "id": .string(clubs.uuidString), "foundUnreadable": .string("Red Cross"),
                    "homes": .object([physics.uuidString: home, shifts.uuidString: .object([:])]),
                ])
            ])

        // Settled by another Mac too, where Shifts has a home again.
        var there = now
        _ = there.settleDamage(subjects: [physics, shifts])
        there.setHome(SubjectHome(space: redCross), forSubject: shifts)
        #expect(there.applying(changesFrom: shown, to: shown) == there)
        var both = there
        both.calendarID = clubs
        both.setHome(SubjectHome(space: uni), forSubject: physics)
        #expect(there.applying(changesFrom: shown, to: edited) == both)
    }

    /// Every way in which the settings that were shown, what the user made of them and library.json can differ about one
    /// subject. It ends up as library.json says, as the user chose, or sealed.
    @Test func noCombinationOpensASealThatNobodyOpened() {
        let homes = [uni, redCross].map { SubjectHome(space: $0) }
        let unreadable: JSONValue = .object(["homes": .object([physics.uuidString: .string("can't be read")])])
        let damaged = [.object(["homes": .array([])]), .string("x")].map { CalendarSettings(from: ["calendar": $0]) }
        let inFile =
            damaged + [CalendarSettings(), CalendarSettings(from: ["calendar": unreadable])]
            + homes.map { CalendarSettings(homes: [physics: $0]) }
        var inApp = inFile
        for (settings, home) in damaged.flatMap({ settings in homes.map { (settings, $0) } }) {
            inApp.append(settings)
            inApp[inApp.count - 1].setHome(home, forSubject: physics)
        }

        for shown in inApp {
            for edited in inApp {
                for now in inFile {
                    let after = now.applying(changesFrom: shown, to: edited)
                    let (was, made) = (shown.entry(forSubject: physics), edited.entry(forSubject: physics))
                    let (says, entry) = (now.entry(forSubject: physics), after.entry(forSubject: physics))
                    let isSettled = shown.isDamaged && !edited.isDamaged
                    let comment: Comment = "shown \(was), made \(made), library.json \(says): \(entry)"

                    #expect(entry == says || entry == .unreadable || (entry == made && made != was), comment)
                    #expect(entry != .none || made == .none || !isSettled, comment)
                    #expect(entry != .unreadable || says == entry || made == entry || isSettled, comment)
                    if case .home = made, made != was { #expect(entry == made, comment) }
                    #expect(after.isDamaged == (now.isDamaged && !isSettled), comment)
                    #expect(after.applying(changesFrom: shown, to: edited) == after, comment)
                }
            }
        }
    }

    /// Settling needs the calendar's subjects: one that is left out would have no home, and never be sealed.
    @Test func damageThatNobodySettledStays() {
        let now = CalendarSettings(from: ["calendar": .object(["homes": .array([])])])
        #expect(now.applying(changesFrom: now, to: now) == now)

        let home = SubjectHome(space: uni)
        let chosen = now.applying(changesFrom: CalendarSettings(), to: CalendarSettings(homes: [physics: home]))
        #expect(chosen.isDamaged)
        #expect(chosen.entry(forSubject: physics) == .home(home))
        #expect(chosen.entry(forSubject: shifts) == .unreadable)

        // A home that was shown before the damage was settled is no change. What the file says about it can't be read.
        var settled = chosen
        _ = settled.settleDamage(subjects: [physics, shifts])
        let applied = now.applying(changesFrom: chosen, to: settled)
        #expect(!applied.isDamaged)
        #expect(applied.entry(forSubject: physics) == .unreadable)
        #expect(applied.entry(forSubject: shifts) == .unreadable)
    }
}
