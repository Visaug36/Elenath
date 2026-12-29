import ElenathCore
import Foundation

/// A clock the tests move by hand.
final class TestClock: TimeSource, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) {
        current = start
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        current = current.addingTimeInterval(seconds)
    }
}

/// A unique folder under the temporary directory. Call `remove()` when done (usually in a `defer`).
struct TempFolder {
    let url: URL

    init() throws {
        let name = "ElenathTests-\(UUID().uuidString)"
        url = FileManager.default.temporaryDirectory.appending(component: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    /// A URL inside the folder; `path` may contain slashes. Nothing is created.
    func child(_ path: String) -> URL {
        url.appending(path: path, directoryHint: .isDirectory)
    }

    /// Creates a subfolder (and its parents; `name` may contain slashes) and returns it.
    func makeDirectory(_ name: String) throws -> URL {
        let directory = child(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory
    }
}

/// A real file system whose atomic writes fail under one folder, like a full disk or a locked file: all of them, or
/// those after the ones let through with `allowWrites`.
struct FaultyFileSystem: FileSystem {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var allowedWrites = 0
        var failsAfterWriting = false
    }

    var failingWritesUnder: URL
    let base = LocalFileSystem()
    private let state = State()

    /// Lets the next `count` writes under the folder through.
    func allowWrites(_ count: Int) {
        state.lock.withLock { state.allowedWrites = count }
    }

    /// Whether a write that fails gets there all the same, as on a network drive that goes away before it answers.
    func failAfterWriting(_ isOn: Bool) {
        state.lock.withLock { state.failsAfterWriting = isOn }
    }

    private func takeAllowance() -> Bool {
        state.lock.withLock {
            guard state.allowedWrites > 0 else { return false }
            state.allowedWrites -= 1
            return true
        }
    }

    func fileExists(at url: URL) -> Bool { base.fileExists(at: url) }
    func isDirectory(at url: URL) -> Bool { base.isDirectory(at: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
    func readData(at url: URL) throws -> Data { try base.readData(at: url) }

    func writeAtomically(_ data: Data, to url: URL) throws {
        let folder = failingWritesUnder.path
        let fails = (url.path == folder || url.path.hasPrefix(folder + "/")) && !takeAllowance()
        if !fails || state.lock.withLock({ state.failsAfterWriting }) {
            try base.writeAtomically(data, to: url)
        }
        if fails {
            throw CocoaError(.fileWriteOutOfSpace)
        }
    }

    func copyItem(at source: URL, to destination: URL) throws { try base.copyItem(at: source, to: destination) }
    func moveItem(at source: URL, to destination: URL) throws { try base.moveItem(at: source, to: destination) }
    func removeItem(at url: URL) throws { try base.removeItem(at: url) }
    func trashItem(at url: URL) throws { try base.trashItem(at: url) }
    func modificationDate(at url: URL) -> Date? { base.modificationDate(at: url) }
    func info(at url: URL) -> FileInfo? { base.info(at: url) }
}

/// A real file system that calls a hook before every write, move and removal, with what is about to be written, moved
/// or removed. The hook makes the change fail by throwing, or does what someone else does at that moment.
struct HookedFileSystem: FileSystem {
    enum Change { case write, move, removal }
    typealias Hook = @Sendable (Change, URL) throws -> Void

    private final class Hooks: @unchecked Sendable {
        let lock = NSLock()
        var current: Hook?
    }

    private let hooks = Hooks()
    let base = LocalFileSystem()

    /// Nil: every change goes through again.
    func setHook(_ hook: Hook?) {
        hooks.lock.withLock { hooks.current = hook }
    }

    private func callHook(_ change: Change, _ url: URL) throws {
        try hooks.lock.withLock { hooks.current }?(change, url)
    }

    func writeAtomically(_ data: Data, to url: URL) throws {
        try callHook(.write, url)
        try base.writeAtomically(data, to: url)
    }

    func moveItem(at source: URL, to destination: URL) throws {
        try callHook(.move, source)
        try base.moveItem(at: source, to: destination)
    }

    func removeItem(at url: URL) throws {
        try callHook(.removal, url)
        try base.removeItem(at: url)
    }

    func fileExists(at url: URL) -> Bool { base.fileExists(at: url) }
    func isDirectory(at url: URL) -> Bool { base.isDirectory(at: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
    func readData(at url: URL) throws -> Data { try base.readData(at: url) }
    func copyItem(at source: URL, to destination: URL) throws { try base.copyItem(at: source, to: destination) }
    func trashItem(at url: URL) throws { try base.trashItem(at: url) }
    func modificationDate(at url: URL) -> Date? { base.modificationDate(at: url) }
    func info(at url: URL) -> FileInfo? { base.info(at: url) }
}

/// A real file system with a Trash of its own, inside the test's temporary folder: each trashed item goes
/// into a new subfolder there, so it keeps its name. Tests never touch the user's Trash, and it works on
/// systems that have none.
struct TrashingFileSystem: FileSystem {
    let trash: URL
    let base = LocalFileSystem()

    init(trashIn folder: URL) {
        trash = folder.appending(component: "Trash", directoryHint: .isDirectory)
    }

    func fileExists(at url: URL) -> Bool { base.fileExists(at: url) }
    func isDirectory(at url: URL) -> Bool { base.isDirectory(at: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
    func readData(at url: URL) throws -> Data { try base.readData(at: url) }
    func writeAtomically(_ data: Data, to url: URL) throws { try base.writeAtomically(data, to: url) }
    func copyItem(at source: URL, to destination: URL) throws { try base.copyItem(at: source, to: destination) }
    func moveItem(at source: URL, to destination: URL) throws { try base.moveItem(at: source, to: destination) }
    func removeItem(at url: URL) throws { try base.removeItem(at: url) }
    func trashItem(at url: URL) throws { _ = try trashItemReturningURL(at: url) }

    func trashItemReturningURL(at url: URL) throws -> URL? {
        let slot = trash.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try base.createDirectory(at: slot)
        let destination = slot.appending(component: url.lastPathComponent)
        try base.moveItem(at: url, to: destination)
        return destination
    }

    func modificationDate(at url: URL) -> Date? { base.modificationDate(at: url) }
    func info(at url: URL) -> FileInfo? { base.info(at: url) }
}

/// A real file system on which some files' contents are in iCloud only (evicted), by name, until `download`.
struct EvictingFileSystem: FileSystem {
    private final class Names: @unchecked Sendable {
        let lock = NSLock()
        var evicted: Set<String> = []
    }

    private let names = Names()
    let base: any FileSystem

    init(base: any FileSystem) {
        self.base = base
    }

    func evict(_ name: String) {
        names.lock.withLock { _ = names.evicted.insert(name) }
    }

    func download(_ name: String) {
        names.lock.withLock { _ = names.evicted.remove(name) }
    }

    func fileExists(at url: URL) -> Bool { base.fileExists(at: url) }
    func isDirectory(at url: URL) -> Bool { base.isDirectory(at: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
    func readData(at url: URL) throws -> Data { try base.readData(at: url) }
    func readData(at url: URL, upTo maximumByteCount: Int) throws -> Data {
        try base.readData(at: url, upTo: maximumByteCount)
    }
    func writeAtomically(_ data: Data, to url: URL) throws { try base.writeAtomically(data, to: url) }
    func copyItem(at source: URL, to destination: URL) throws { try base.copyItem(at: source, to: destination) }
    func moveItem(at source: URL, to destination: URL) throws { try base.moveItem(at: source, to: destination) }
    func removeItem(at url: URL) throws { try base.removeItem(at: url) }
    func trashItem(at url: URL) throws { try base.trashItem(at: url) }
    func trashItemReturningURL(at url: URL) throws -> URL? { try base.trashItemReturningURL(at: url) }
    func modificationDate(at url: URL) -> Date? { base.modificationDate(at: url) }

    func info(at url: URL) -> FileInfo? {
        guard var info = base.info(at: url) else { return nil }
        info.isEvicted = names.lock.withLock { names.evicted.contains(url.lastPathComponent) }
        return info
    }
}

/// A real file system on which some folders, by name, can't be listed, as with a folder the user may not read.
struct UnlistableFileSystem: FileSystem {
    private final class Names: @unchecked Sendable {
        let lock = NSLock()
        var unlistable: Set<String> = []
    }

    private let names = Names()
    let base: any FileSystem

    init(base: any FileSystem) {
        self.base = base
    }

    func forbid(_ name: String) {
        names.lock.withLock { _ = names.unlistable.insert(name) }
    }

    func allow(_ name: String) {
        names.lock.withLock { _ = names.unlistable.remove(name) }
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        if names.lock.withLock({ names.unlistable.contains(url.lastPathComponent) }) {
            throw CocoaError(.fileReadNoPermission)
        }
        return try base.contentsOfDirectory(at: url)
    }

    func fileExists(at url: URL) -> Bool { base.fileExists(at: url) }
    func isDirectory(at url: URL) -> Bool { base.isDirectory(at: url) }
    func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
    func readData(at url: URL) throws -> Data { try base.readData(at: url) }
    func readData(at url: URL, upTo maximumByteCount: Int) throws -> Data {
        try base.readData(at: url, upTo: maximumByteCount)
    }
    func writeAtomically(_ data: Data, to url: URL) throws { try base.writeAtomically(data, to: url) }
    func copyItem(at source: URL, to destination: URL) throws { try base.copyItem(at: source, to: destination) }
    func moveItem(at source: URL, to destination: URL) throws { try base.moveItem(at: source, to: destination) }
    func removeItem(at url: URL) throws { try base.removeItem(at: url) }
    func trashItem(at url: URL) throws { try base.trashItem(at: url) }
    func trashItemReturningURL(at url: URL) throws -> URL? { try base.trashItemReturningURL(at: url) }
    func modificationDate(at url: URL) -> Date? { base.modificationDate(at: url) }
    func info(at url: URL) -> FileInfo? { base.info(at: url) }
}

/// A real file system on which some files can't be read just now, as when the disk fails, the user may not open
/// them or iCloud can't deliver them. A file is named by the end of its path, such as "Uni/.space/space.json".
struct UnreadableFileSystem: FileSystem {
    private final class Paths: @unchecked Sendable {
        let lock = NSLock()
        var unreadable: Set<String> = []
        var unreadableOnce: Set<String> = []
        var unseen: Set<String> = []
    }

    private let paths = Paths()
    let base: any FileSystem

    init(base: any FileSystem) {
        self.base = base
    }

    /// Reading the file fails from now on.
    func forbid(_ path: String) {
        paths.lock.withLock { _ = paths.unreadable.insert(path) }
    }

    /// Reading the file fails the next time, and works again after that.
    func forbidOnce(_ path: String) {
        paths.lock.withLock { _ = paths.unreadableOnce.insert(path) }
    }

    /// The file can't be looked at either from now on: it seems not to be there, except where its folder is
    /// listed.
    func hide(_ path: String) {
        paths.lock.withLock { _ = paths.unseen.insert(path) }
    }

    /// The file can be seen and read again.
    func allow(_ path: String) {
        paths.lock.withLock {
            paths.unreadable.remove(path)
            paths.unreadableOnce.remove(path)
            paths.unseen.remove(path)
        }
    }

    private func isUnseen(_ url: URL) -> Bool {
        paths.lock.withLock { paths.unseen.contains { url.path.hasSuffix("/" + $0) } }
    }

    private func checkReadable(_ url: URL) throws {
        if isUnseen(url) {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let fails = paths.lock.withLock {
            if let path = paths.unreadableOnce.first(where: { url.path.hasSuffix("/" + $0) }) {
                paths.unreadableOnce.remove(path)
                return true
            }
            return paths.unreadable.contains { url.path.hasSuffix("/" + $0) }
        }
        if fails {
            throw CocoaError(.fileReadNoPermission)
        }
    }

    func readData(at url: URL) throws -> Data {
        try checkReadable(url)
        return try base.readData(at: url)
    }

    func readData(at url: URL, upTo maximumByteCount: Int) throws -> Data {
        try checkReadable(url)
        return try base.readData(at: url, upTo: maximumByteCount)
    }

    func fileExists(at url: URL) -> Bool { !isUnseen(url) && base.fileExists(at: url) }
    func info(at url: URL) -> FileInfo? { isUnseen(url) ? nil : base.info(at: url) }
    func modificationDate(at url: URL) -> Date? { isUnseen(url) ? nil : base.modificationDate(at: url) }
    func isDirectory(at url: URL) -> Bool { base.isDirectory(at: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func createDirectory(at url: URL) throws { try base.createDirectory(at: url) }
    func writeAtomically(_ data: Data, to url: URL) throws { try base.writeAtomically(data, to: url) }
    func copyItem(at source: URL, to destination: URL) throws { try base.copyItem(at: source, to: destination) }
    func moveItem(at source: URL, to destination: URL) throws { try base.moveItem(at: source, to: destination) }
    func removeItem(at url: URL) throws { try base.removeItem(at: url) }
    func trashItem(at url: URL) throws { try base.trashItem(at: url) }
    func trashItemReturningURL(at url: URL) throws -> URL? { try base.trashItemReturningURL(at: url) }
}

/// Whether `error` is `DocumentStoreError.unavailable`, whatever its message.
func storeErrorIsUnavailable(_ error: (any Error)?) -> Bool {
    guard let storeError = error as? DocumentStoreError, case .unavailable = storeError else { return false }
    return true
}

/// Small helpers for looking at what a test left on disk.
enum TestFiles {
    /// The names of the items in a folder, hidden ones included; empty if it doesn't exist.
    static func names(in folder: URL) -> Set<String> {
        let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return Set(contents.map(\.lastPathComponent))
    }

    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Every item under a folder, hidden ones included, by path inside it: the bytes of each file, and nil for
    /// each folder or link. Equal before and after means the folder was left untouched.
    static func snapshot(of folder: URL) -> [String: Data?] {
        var result: [String: Data?] = [:]
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard
            let walker = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: keys, options: [], errorHandler: nil)
        else { return result }
        let base = folder.resolvingSymlinksInPath().path + "/"
        for case let item as URL in walker {
            let path = String(item.resolvingSymlinksInPath().path.dropFirst(base.count))
            let values = try? item.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true || values?.isSymbolicLink == true {
                result[path.isEmpty ? item.lastPathComponent : path] = .some(nil)
            } else {
                result[path] = try? Data(contentsOf: item)
            }
        }
        return result
    }
}
