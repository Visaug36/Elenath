import ElenathCore
import Foundation
import os

// Random orders of what can happen to events.json while the calendar is open: changes, Try Again, versions from outside, the
// watcher's reports, and saves and readings that work, take a while or fail. A simple model says what must be true
// (`RandomOrders.judge`).
//
// A seed fixes the events of an order and the pauses between them. It doesn't fix how long the disk takes or which thread is
// first, so the same seed can end differently, and a failure brings all that happened. One order again:
// `randomOrders(1, firstSeed: SEED)`.
//
// It takes the place of no other step. It finds what nobody thought of, but it can miss a fault that a step made for it
// always sees.
//
// Known gaps are found and counted, but the step doesn't fail for them: their texts are in brackets. When a chunk of PLAN.md
// closes one, its brackets go.
// - 2n: a calendar from a newer version isn't read again while it is open.
// - 2p: there is one message at a time. "Your change is gone" can be replaced before its alert is closed, and Try Again is
//   offered when nothing is left to save.
// - 11: a change that couldn't be saved is lost when the library closes.
// - 74: a save goes over a version that no report has come for, or whose report came while saves were on their way. And
//   `load()` writes a restored or an empty calendar over a version that came after it had looked. That one is left out
//   (`outwaitLoad()`): about one order in a thousand met it.

extension DemoSelfCheck {
    /// `count` random orders, with the seeds from `firstSeed` on. The first one that goes wrong ends the step.
    /// With `closes`, the library is closed and opened again in the middle of some.
    func randomOrders(_ count: Int, firstSeed: UInt64 = 4_000_001, closes: Bool = false) async throws {
        // Every report is one of the order's own.
        try await holdWatcher()
        orderDisk.log.isOn = true
        os.isQuiet = true
        // So short that readings begin by themselves in the middle of an order.
        calendar.retryDelays.delays = [.milliseconds(1), .milliseconds(2), .milliseconds(5)]
        defer {
            orderDisk.set(unreadable: false, unwritable: false, writesAndFails: false, delay: 0)
            orderDisk.log.isOn = false
            os.isQuiet = false
            orderDisk.log.clear()
            releaseWatcher()
        }
        guard let services = model.services else { throw Failure(description: "no library is open") }
        let snapshot = try await services.catalog.open()
        let orders = RandomOrders(calendar: calendar, root: services.root, safety: safetyDirectory, snapshot: snapshot)
        calendar.addChangeObserver(orders)
        var leftOut: [String: Int] = [:]
        for number in 0..<count {
            let seed = firstSeed + UInt64(number)
            let (found, story) = try await orders.run(seed: seed, closes: closes)
            for gap in found where gap.hasPrefix("(") { leftOut[gap, default: 0] += 1 }
            let failures = found.filter { !$0.hasPrefix("(") }
            guard failures.isEmpty else {
                let order = story.map { "    " + $0 }.joined(separator: "\n")
                throw Failure(
                    description: "seed \(seed), order \(number + 1) of \(count): "
                        + failures.joined(separator: "; ") + ". What happened:\n" + order)
            }
        }
        let gaps = leftOut.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }
        say("    \(count) orders from seed \(firstSeed); known gaps: \(gaps.joined(separator: ", "))")
    }
}

/// What happened, in order. Entries come from the main actor and from the store's thread.
final class OrderLog: @unchecked Sendable {
    enum Entry {
        case change(UUID)
        case outside(UUID, String)
        case note(String)
        case report(isSaving: Bool, isReading: Bool)
        /// None of the calendar's own saves is on its way any more.
        case savesEnded
        case shown(Set<UUID>, String)
        case said(String?)
        case wrote(before: Set<UUID>?, after: Set<UUID>)
        case writeFailed
        case read(Set<UUID>?, String)
        case closed(stands: Bool, isSaving: Bool, isReading: Bool)
    }
    private let lock = NSLock()
    private var list: [Entry] = []
    private var isRecording = false
    var entries: [Entry] { lock.withLock { list } }
    /// Only while `randomOrders` is at work. The disk passes everything on otherwise.
    var isOn: Bool {
        get { lock.withLock { isRecording } }
        set { lock.withLock { isRecording = newValue } }
    }
    func add(_ entry: Entry) { lock.withLock { if isRecording { list.append(entry) } } }
    func clear() { lock.withLock { list = [] } }
}

/// The real disk, where events.json can be slow, unreadable or unwritable.
final class OrderDisk: FileSystem, @unchecked Sendable {
    let log = OrderLog()
    private let base = LocalFileSystem()
    /// Held while events.json is read or replaced, by Elenath or from outside.
    private let lock = NSLock()
    private var isUnreadable = false
    private var isUnwritable = false
    private var writesAndFails = false
    private var maximumDelay: UInt32 = 0

    enum Access { case read, write }
    private var toHold: Access?
    private var isHeld = false
    private let gate = DispatchSemaphore(value: 0)

    /// The next time events.json is read, or written, that hangs when it is done, until `letGo()`.
    func holdNext(_ access: Access) { lock.withLock { toHold = access } }
    var isHolding: Bool { lock.withLock { isHeld } }
    func letGo() {
        let wasHeld = lock.withLock {
            defer { (toHold, isHeld) = (nil, false) }
            return isHeld
        }
        if wasHeld { gate.signal() }
    }
    private func hangIfHeld(_ access: Access, _ url: URL) {
        let hangs = lock.withLock {
            guard isEvents(url), toHold == access else { return false }
            (toHold, isHeld) = (nil, true)
            return true
        }
        if hangs { gate.wait() }
    }

    func set(unreadable: Bool? = nil, unwritable: Bool? = nil, writesAndFails half: Bool? = nil, delay: UInt32? = nil) {
        lock.withLock {
            isUnreadable = unreadable ?? isUnreadable
            isUnwritable = unwritable ?? isUnwritable
            writesAndFails = half ?? writesAndFails
            maximumDelay = delay ?? maximumDelay
        }
    }

    func locked<T>(_ body: () throws -> T) rethrows -> T { try lock.withLock { try body() } }

    static func ids(in data: Data?) -> Set<UUID>? {
        guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let events = object["events"] as? [[String: Any]]
        else { return nil }
        return Set(events.compactMap { ($0["id"] as? String).flatMap(UUID.init(uuidString:)) })
    }

    private func isEvents(_ url: URL) -> Bool { url.lastPathComponent == "events.json" }
    private func pause() {
        let most = lock.withLock { maximumDelay }
        if most > 0 { usleep(UInt32.random(in: 0...most)) }
    }

    func readData(at url: URL) throws -> Data {
        defer { hangIfHeld(.read, url) }
        guard isEvents(url), log.isOn else { return try base.readData(at: url) }
        pause()
        defer { pause() }
        return try lock.withLock {
            if isUnreadable {
                log.add(.read(nil, "unreadable"))
                throw CocoaError(.fileReadNoPermission)
            }
            do {
                let data = try base.readData(at: url)
                log.add(.read(Self.ids(in: data), "ok"))
                return data
            } catch {
                log.add(.read(nil, "failed"))
                throw error
            }
        }
    }

    func writeAtomically(_ data: Data, to url: URL) throws {
        defer { hangIfHeld(.write, url) }
        guard isEvents(url), log.isOn else { return try base.writeAtomically(data, to: url) }
        pause()
        defer { pause() }
        try lock.withLock {
            if isUnwritable {
                log.add(.writeFailed)
                throw CocoaError(.fileWriteOutOfSpace)
            }
            let before = Self.ids(in: try? Data(contentsOf: url))
            try base.writeAtomically(data, to: url)
            log.add(.wrote(before: before, after: Self.ids(in: data) ?? []))
            if writesAndFails {
                writesAndFails = false
                log.add(.note("that write threw all the same"))
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    func fileExists(at url: URL) -> Bool { base.fileExists(at: url) }
    func isDirectory(at url: URL) -> Bool { base.isDirectory(at: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
    func copyItem(at source: URL, to destination: URL) throws { try base.copyItem(at: source, to: destination) }
    func moveItem(at source: URL, to destination: URL) throws { try base.moveItem(at: source, to: destination) }
    func removeItem(at url: URL) throws { try base.removeItem(at: url) }
    func trashItem(at url: URL) throws { try base.trashItem(at: url) }
    func trashItemReturningURL(at url: URL) throws -> URL? { try base.trashItemReturningURL(at: url) }
    func modificationDate(at url: URL) -> Date? { base.modificationDate(at: url) }
    func info(at url: URL) -> FileInfo? { base.info(at: url) }
}

let orderDisk = OrderDisk()

/// The same numbers for the same seed.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// One order after the other, on one calendar.
@MainActor final class RandomOrders: CalendarChangeObserver {
    let calendar: CalendarModel
    let root: URL
    let safety: URL
    let snapshot: LibrarySnapshot
    let template: [String: Any]
    let templateEvents: [[String: Any]]
    var log: OrderLog { orderDisk.log }
    var file: URL { root.appending(path: "Calendar/.ithil/events.json") }
    var names: [UUID: String] = [:]

    init(calendar: CalendarModel, root: URL, safety: URL, snapshot: LibrarySnapshot) {
        self.calendar = calendar
        self.root = root
        self.safety = safety
        self.snapshot = snapshot
        let data = try! Data(contentsOf: root.appending(path: "Calendar/.ithil/events.json"))
        template = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        templateEvents = Array((template["events"] as! [[String: Any]]).prefix(2))
    }

    func calendarDidChange(_ change: CalendarChange, from old: CalendarDocument, to new: CalendarDocument) {
        let kind: String
        switch change {
        case .added: kind = "added"
        case .restored: kind = "restored"
        case .opened: kind = "opened"
        case .closed: kind = "closed"
        default: kind = "other"
        }
        log.add(.shown(Set(new.events.map(\.id)), kind))
    }

    /// Writes a version from outside, whole: a new event after the ones in the file when `goesOn`, or else after the
    /// two that every order starts with.
    func outside(goesOn: Bool, schema: Int? = nil, undecodable: Bool = false) {
        orderDisk.locked {
            var object = template
            var events = templateEvents
            if goesOn, let data = try? Data(contentsOf: file),
                let now = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let theirs = now["events"] as? [[String: Any]]
            {
                events = theirs
            }
            let id = UUID()
            names[id] = "V\(names.count + 1)"
            var event = templateEvents[0]
            event["id"] = id.uuidString
            event["title"] = names[id]!
            events.append(event)
            object["events"] = events
            if let schema { object["schemaVersion"] = schema }
            if undecodable { object["events"] = "changed in the newer version" }
            try! JSONSerialization.data(withJSONObject: object).write(to: file, options: .atomic)
            log.add(.outside(id, undecodable ? "newer, undecodable" : schema == nil ? "version" : "newer"))
        }
    }

    func open() async {
        calendar.open(
            libraryRoot: root, libraryID: snapshot.id, safetyDirectory: safety, snapshot: snapshot)
        while calendar.state == .loading { try? await Task.sleep(for: .microseconds(300)) }
    }

    func quiet(_ seconds: Double) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while calendar.hasPendingSaves || calendar.reading != nil {
            if ContinuousClock.now > deadline { return false }
            try? await Task.sleep(for: .microseconds(500))
        }
        return true
    }

    /// Leaves the race inside `load()` out. While the file is gone or damaged, `load()` may be about to write a
    /// restored or an empty calendar, and a version that comes just then is written over. So it comes afterwards.
    func outwaitLoad() async {
        guard OrderDisk.ids(in: try? Data(contentsOf: file)) == nil else { return }
        _ = await quiet(calendar.state == .ready ? 1 : 0.01)
    }

    /// One order from its fresh start to its end. What was found is in brackets when it is a known gap.
    func run(seed: UInt64, closes: Bool) async throws -> (found: [String], story: [String]) {
        var random = SplitMix64(state: seed)
        // A fresh start.
        os.onError = nil
        orderDisk.set(unreadable: false, unwritable: false, writesAndFails: false, delay: 0)
        calendar.close()
        // What the calendar before was still doing ends now.
        try await Task.sleep(for: .milliseconds(6))
        for place in [root.appending(path: "Calendar/.ithil/backups"), safety] {
            try? FileManager.default.removeItem(at: place)
        }
        names = [:]
        for event in templateEvents {
            names[UUID(uuidString: event["id"] as! String)!] = "E\(names.count + 1)"
        }
        var object = template
        object["events"] = templateEvents
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: object).write(to: file, options: .atomic)
        await open()
        calendar.showsSaveError = false
        guard await quiet(3), calendar.state == .ready else { return (["the start didn't work"], []) }
        log.clear()
        log.add(.shown(Set(calendar.library.events.map(\.id)), "start"))
        orderDisk.set(delay: [0, 300, 1_000, 3_000].randomElement(using: &random)!)

        var kept: Data? = try? Data(contentsOf: file)
        var number = 0
        for _ in 0..<Int.random(in: 4...22, using: &random) {
            switch Int.random(in: 0..<100, using: &random) {
            case 0..<26:
                guard calendar.canEdit else { break }
                number += 1
                var event = calendar.newEvent(on: calendar.today, startMinute: 600)
                event.title = "C\(number)"
                names[event.id] = "C\(number)"
                log.add(.change(event.id))
                calendar.add(event)
            case 26..<44:
                log.add(.report(isSaving: calendar.isSavingCalendar, isReading: calendar.reading != nil))
                calendar.reloadFromDisk()
            case 44..<52:
                log.add(.note("Try Again"))
                calendar.retrySave()
            case 52..<66:
                let goesOn = Bool.random(using: &random)
                await outwaitLoad()
                outside(goesOn: goesOn)
            case 66..<68:
                await outwaitLoad()
                log.add(.note("the file is put back as it was once"))
                let bytes = kept
                orderDisk.locked { if let bytes { try? bytes.write(to: file, options: .atomic) } }
            case 68..<70:
                kept = try? Data(contentsOf: file)
            case 70..<76:
                log.add(.note("unreadable"))
                orderDisk.set(unreadable: true)
            case 76..<81:
                log.add(.note("readable"))
                orderDisk.set(unreadable: false)
            case 81..<86:
                log.add(.note("unwritable"))
                orderDisk.set(unwritable: true)
            case 86..<90:
                log.add(.note("writable"))
                orderDisk.set(unwritable: false)
            case 90..<91:
                log.add(.note("the next write throws after writing"))
                orderDisk.set(writesAndFails: true)
            case 91..<93:
                orderDisk.locked {
                    log.add(.note("everything is gone"))
                    for place in [file, root.appending(path: "Calendar/.ithil/backups"), safety] {
                        try? FileManager.default.removeItem(at: place)
                    }
                }
            case 93..<94:
                orderDisk.locked {
                    log.add(.note("the file is gone"))
                    try? FileManager.default.removeItem(at: file)
                }
            case 94..<95:
                orderDisk.locked {
                    log.add(.note("the file is damaged"))
                    try? Data("damaged".utf8).write(to: file, options: .atomic)
                }
            case 95..<96:
                let isUndecodable = Bool.random(using: &random)
                await outwaitLoad()
                outside(goesOn: true, schema: CalendarDocument.currentSchemaVersion + 1, undecodable: isUndecodable)
            default:
                if closes, Int.random(in: 0..<3, using: &random) == 0 {
                    log.add(
                        .closed(
                            stands: calendar.changeStands, isSaving: calendar.isSavingCalendar,
                            isReading: calendar.reading != nil))
                    calendar.close()
                    if Bool.random(using: &random) { try? await Task.sleep(for: .microseconds(700)) }
                    await open()
                } else {
                    log.add(.note("the alert is closed"))
                    calendar.showsSaveError = false
                }
            }
            switch Int.random(in: 0..<6, using: &random) {
            case 0, 1: break
            case 2: await Task.yield()
            case 3: try? await Task.sleep(for: .microseconds(Int.random(in: 50...500, using: &random)))
            case 4: try? await Task.sleep(for: .microseconds(Int.random(in: 500...4_000, using: &random)))
            default: _ = await quiet(calendar.state == .ready ? 1 : 0.01)
            }
        }
        // The disk is well again, and the watcher reports what is there.
        var found: [String] = []
        log.add(.note("— the disk is well"))
        orderDisk.set(unreadable: false, unwritable: false, writesAndFails: false)
        if !(await quiet(3)) { found.append("HANG: a save or a reading never ends") }
        if closes, calendar.state != .ready {
            return (found + judge(screen: [], inFile: nil) + ["(the calendar didn't open again)"], story())
        }
        if closes {
            // For the last save of a calendar that was closed. The watcher would report that one, too.
            try await Task.sleep(for: .milliseconds(20))
        }
        log.add(.report(isSaving: calendar.isSavingCalendar, isReading: calendar.reading != nil))
        await calendar.reloadFromDisk()?.value
        if !(await quiet(3)) { found.append("HANG: a save or a reading never ends") }
        if Bool.random(using: &random), calendar.changeStands {
            log.add(.note("— Try Again"))
            calendar.retrySave()
            if !(await quiet(3)) { found.append("HANG: a save or a reading never ends") }
            // One stands in a calendar from a newer version that couldn't be shown, too, and the user was told why.
            if calendar.changeStands, calendar.canEdit, OrderDisk.ids(in: try? Data(contentsOf: file)) != nil {
                found.append("a change stands after another try on a disk that is well")
            }
        }
        let screen = Set(calendar.library.events.map(\.id))
        let inFile = OrderDisk.ids(in: try? Data(contentsOf: file))
        found += judge(screen: screen, inFile: inFile)
        let ending =
            "screen \(name(screen)), file \(name(inFile)), stands \(calendar.changeStands), state \(calendar.state), "
            + "read-only \(calendar.isReadOnly), said \(kind(calendar.calendarSaveError))"
        return (found, story() + [ending])
    }

    // MARK: - What must be true

    func kind(_ text: String?) -> String {
        guard let text else { return "nothing" }
        if text == CalendarMessages.saveFailed(DocumentStoreError.changedOnDisk) { return "GONE" }
        if text == CalendarMessages.saveFailed(DocumentStoreError.readOnly) { return "GONE (newer)" }
        if text == CalendarMessages.changesStillOpen { return "still open" }
        return "not saved"
    }

    /// What must be true, by the events' ids:
    /// - a change that was never saved leaves the screen only when the user is told that it is gone (LOST), and the
    ///   user is told so only when one did (FALSE ALARM);
    /// - a version from outside that the watcher has reported is shown before anything is saved over it (OVERWRITTEN).
    ///   When saves were on their way as the report came, that holds from the moment they have ended;
    /// - in the end, with a disk that is well and one more report, the screen shows what the file says (DIFFERENT), or
    ///   a change stands, and the user was told after the last one (STANDS).
    /// `run` sees to the rest: every save and every reading ends (HANG), and with a disk that is well another try saves
    /// the change that stands.
    func judge(screen final: Set<UUID>, inFile: Set<UUID>?) -> [String] {
        var found: [String] = []
        var unsaved: Set<UUID> = []
        var screen: Set<UUID> = []
        /// What is on the screen and not in what Elenath wrote last. When nothing is left on the disk, the store starts an
        /// empty calendar, and then this is all of it.
        var onScreenOnly: Set<UUID> = []
        /// Versions from outside that nobody has been shown, and what reports there were since.
        var unseen: [UUID: String] = [:]
        var saidGone = false
        var openMessage = "nothing"
        var lastChange = -1
        var triedAgain = false
        var atClose: [UUID: String] = [:]
        var lastFailureSaid = -1
        for (index, entry) in log.entries.enumerated() {
            switch entry {
            case .change(let id):
                unsaved.insert(id)
                lastChange = index
            case .outside(let id, _):
                // The one before it is gone from the disk, and Elenath had no part in that.
                unseen = [id: "no report"]
            case .report(let isSaving, let isReading):
                for id in unseen.keys {
                    if isReading || !isSaving {
                        unseen[id] = "a report"
                    } else if unseen[id] == "no report" {
                        unseen[id] = "a report during a save"
                    }
                }
            case .savesEnded:
                for (id, state) in unseen where state == "a report during a save" {
                    unseen[id] = "a report"
                }
            case .said(let text):
                let now = kind(text)
                if now.hasPrefix("GONE") { saidGone = true }
                if openMessage.hasPrefix("GONE"), now != "nothing", !now.hasPrefix("GONE") {
                    found.append("(GONE was replaced by another message before the alert was closed: 2p)")
                }
                openMessage = now
                if now != "nothing" { lastFailureSaid = index }
            case .shown(let ids, let kind):
                let vanished = unsaved.intersection(screen).subtracting(ids)
                if kind == "closed" {
                    // Judged at the close itself.
                } else if !vanished.isEmpty, !saidGone {
                    found.append("LOST: a change that was never saved left the screen without a word")
                } else if vanished.isEmpty, onScreenOnly.isSubset(of: ids), saidGone, kind == "restored" {
                    found.append(
                        triedAgain
                            ? "(told that a change is gone when none was, after a Try Again: 2p)"
                            : "FALSE ALARM: told that a change is gone when none was")
                }
                unsaved.subtract(vanished)
                saidGone = false
                screen = ids
                onScreenOnly.formIntersection(ids)
                for id in ids { unseen[id] = nil }
            case .wrote(let before, let after):
                unsaved.subtract(after)
                onScreenOnly = screen.subtracting(after)
                for id in after where atClose[id] != nil {
                    found.append("(unsaved when the library closed, \(atClose[id]!), and saved all the same)")
                    atClose[id] = nil
                }
                for (id, state) in unseen where before?.contains(id) == true && !after.contains(id) {
                    switch state {
                    case "no report":
                        found.append("(saved over a version before any report: 74)")
                    case "a report during a save":
                        found.append("(saved over a version whose report came during a save: 74)")
                    default:
                        found.append("OVERWRITTEN: a reported version nobody was shown was saved over")
                    }
                }
                unseen = [:]
            case .closed(let stands, let isSaving, let isReading):
                let lost = unsaved.intersection(screen)
                if !lost.isEmpty {
                    let how =
                        isReading && isSaving
                        ? "it waited for a reading" : isSaving ? "its save was on its way" : stands ? "it stood" : "?"
                    for id in lost { atClose[id] = how }
                }
                unsaved = []
                screen = []
                onScreenOnly = []
            case .note(let text):
                if text.hasSuffix("Try Again") { triedAgain = true }
                if text == "that write threw all the same" { triedAgain = true }
            case .writeFailed, .read: break
            }
        }
        for how in Set(atClose.values) {
            found.append("(unsaved when the library closed, \(how), and gone without a word: 11)")
        }
        if calendar.state == .ready, inFile == nil {
            found.append("(the file can't be shown in the end)")
        } else if calendar.state == .ready, final != inFile, !calendar.isReadOnly {
            if !calendar.changeStands {
                found.append("DIFFERENT: the screen isn't what the file says, and no change stands")
            } else if lastFailureSaid < lastChange {
                found.append("STANDS: a change stands and nobody said so")
            }
        }
        if calendar.isReadOnly, calendar.state == .ready, let inFile, final != inFile {
            found.append("(read-only, and the file changed since: 2n)")
        }
        return found
    }

    func name(_ ids: Set<UUID>?) -> String {
        guard let ids else { return "?" }
        return "{" + ids.map { names[$0] ?? "?" }.sorted().joined(separator: " ") + "}"
    }

    func story() -> [String] {
        log.entries.map { entry in
            switch entry {
            case .change(let id): "change \(names[id] ?? "?")"
            case .outside(let id, let kind): "outside: \(names[id] ?? "?") (\(kind))"
            case .note(let text): text
            case .report(let isSaving, let isReading):
                "report" + (isReading ? " while reading" : isSaving ? " while saving" : "")
            case .savesEnded: "  no save is on its way"
            case .shown(let ids, let kind): "  shown \(name(ids)) (\(kind))"
            case .said(let text): "  said: \(kind(text))"
            case .wrote(let before, let after): "  wrote \(name(after)) over \(name(before))"
            case .writeFailed: "  a write failed"
            case .read(let ids, let how): "  read \(name(ids)) \(how)"
            case .closed(let stands, let isSaving, let isReading):
                "close (stands \(stands), saving \(isSaving), reading \(isReading))"
            }
        }
    }
}
