import Foundation

/// The file operations Elenath's storage needs, behind a protocol so tests can use a
/// temporary folder or a double that fails on purpose.
///
/// URLs are file URLs. Methods that change the disk throw the underlying Foundation error.
public protocol FileSystem: Sendable {
    /// Whether anything (file, folder or link) exists at `url`.
    func fileExists(at url: URL) -> Bool
    /// Whether a folder exists at `url`.
    func isDirectory(at url: URL) -> Bool
    /// The items directly inside a folder, hidden files included, in no particular order.
    func contentsOfDirectory(at url: URL) throws -> [URL]
    /// Creates a folder and any missing parents. Succeeds if the folder already exists.
    func createDirectory(at url: URL) throws
    func readData(at url: URL) throws -> Data
    /// At most the first `maximumByteCount` bytes of a regular file, without reading the rest.
    func readData(at url: URL, upTo maximumByteCount: Int) throws -> Data
    /// Writes to a temporary file first and then renames it over `url`, so readers see either the old
    /// or the new contents, never a half-written file.
    func writeAtomically(_ data: Data, to url: URL) throws
    /// Copies a file or folder. Fails if `destination` exists.
    func copyItem(at source: URL, to destination: URL) throws
    /// Moves or renames a file or folder. Fails if `destination` exists.
    func moveItem(at source: URL, to destination: URL) throws
    /// Deletes permanently. Only for Elenath's own housekeeping files (old backups, a new space that couldn't be
    /// finished); the user's notes and files go to the Trash instead.
    func removeItem(at url: URL) throws
    /// Moves a file or folder to the Trash.
    func trashItem(at url: URL) throws
    /// Moves a file or folder to the Trash, like `trashItem(at:)`, and returns where it is in the Trash now,
    /// so it can be put back; nil when that isn't known. The default implementation calls `trashItem(at:)`
    /// and returns nil.
    func trashItemReturningURL(at url: URL) throws -> URL?
    /// When the item's contents last changed, or nil if it doesn't exist.
    func modificationDate(at url: URL) -> Date?
    /// What is at `url`, without following a symbolic link there. Nil when nothing is.
    func info(at url: URL) -> FileInfo?
}

extension FileSystem {
    /// Reads the whole file and keeps its beginning: for file systems in tests. `LocalFileSystem` reads
    /// only what is asked for.
    public func readData(at url: URL, upTo maximumByteCount: Int) throws -> Data {
        try readData(at: url).prefix(maximumByteCount)
    }

    /// Whether anything is at `url`, a path inside `root`. It only counts as missing when that is certain: the folder
    /// it would be in was listed without it or, when that folder can't be listed, is certainly missing itself. When
    /// the disk can't say, this throws the listing's error: what merely can't be looked at isn't missing.
    func isThere(_ url: URL, inside root: URL) throws -> Bool {
        if fileExists(at: url) {
            return true
        }
        let folder = url.deletingLastPathComponent()
        do {
            // Names are compared as the file system compares them.
            let key = NameSanitizer.key(url.lastPathComponent)
            return try contentsOfDirectory(at: folder).contains { NameSanitizer.key($0.lastPathComponent) == key }
        } catch {
            // The usual reason is that the folder isn't there either.
            if folder.pathComponents.count > root.pathComponents.count,
                let hasFolder = try? isThere(folder, inside: root), !hasFolder
            {
                return false
            }
            throw error
        }
    }
}

/// What identifies a file on its volume. It survives a rename or a move within the volume, so Elenath can
/// follow a note that was renamed in Finder.
public struct FileIdentity: Hashable, Sendable {
    public var volume: UInt64
    public var file: UInt64

    public init(volume: UInt64, file: UInt64) {
        self.volume = volume
        self.file = file
    }
}

/// The facts about one item on disk.
public struct FileInfo: Hashable, Sendable {
    public var isDirectory: Bool
    public var isSymbolicLink: Bool
    /// A named pipe, socket or device: never read, listed, copied or imported. Reading a named pipe
    /// waits for a writer that may never come.
    public var isSpecial: Bool
    public var byteCount: Int64
    public var modified: Date?
    public var created: Date?
    public var identity: FileIdentity?
    /// Its contents are in iCloud only (a "dataless" file, evicted to save space): reading it would download it,
    /// which can take long or fail while the Mac is offline.
    public var isEvicted: Bool
    /// A folder that Finder shows as one document (a Keynote file, an RTFD, an app): what is inside it is never a
    /// note or a file of its own.
    public var isPackage: Bool

    public init(
        isDirectory: Bool, isSymbolicLink: Bool = false, isSpecial: Bool = false, byteCount: Int64 = 0,
        modified: Date? = nil, created: Date? = nil, identity: FileIdentity? = nil, isEvicted: Bool = false,
        isPackage: Bool = false
    ) {
        self.isDirectory = isDirectory
        self.isSymbolicLink = isSymbolicLink
        self.isSpecial = isSpecial
        self.byteCount = byteCount
        self.modified = modified
        self.created = created
        self.identity = identity
        self.isEvicted = isEvicted
        self.isPackage = isPackage
    }

    /// Document packages known by their extension, for when the system can't say (it knows a type only while an
    /// app that declares it is installed, and not at all on Linux).
    public static let packageExtensions: Set<String> = [
        "app", "bundle", "framework", "plugin", "rtfd", "pages", "numbers", "key", "band", "logicx", "garageband",
        "photoslibrary", "musiclibrary", "sparsebundle", "pkg", "mpkg", "playground", "xcodeproj", "xcworkspace",
        "scptd", "fcpbundle", "imovielibrary", "dmgpart", "lpdf", "pdfd",
    ]
}

extension FileSystem {
    /// For file systems that can't tell where a trashed item went: trashes it with `trashItem(at:)` and
    /// returns nil.
    public func trashItemReturningURL(at url: URL) throws -> URL? {
        try trashItem(at: url)
        return nil
    }
}

/// The real disk, through `FileManager.default`.
public struct LocalFileSystem: FileSystem {
    public init() {}

    public func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    public func isDirectory(at url: URL) -> Bool {
        var directoryFlag: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &directoryFlag)
        return exists && directoryFlag.boolValue
    }

    public func contentsOfDirectory(at url: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
    }

    public func createDirectory(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
    }

    /// Reads a regular file. Anything else (a named pipe, a socket, a device) is refused before it is
    /// opened, since reading it could wait forever.
    public func readData(at url: URL) throws -> Data {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let type = attributes[.type] as? FileAttributeType
        guard type == .typeRegular else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: url])
        }
        return try Data(contentsOf: url)
    }

    public func readData(at url: URL, upTo maximumByteCount: Int) throws -> Data {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: url])
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: maximumByteCount) ?? Data()
    }

    public func writeAtomically(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }

    public func copyItem(at source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }

    public func moveItem(at source: URL, to destination: URL) throws {
        try FileManager.default.moveItem(at: source, to: destination)
    }

    public func removeItem(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    public func trashItem(at url: URL) throws {
        #if canImport(Darwin)
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        #else
            // Only macOS has a Trash that Foundation knows. ElenathCore still builds elsewhere (see
            // docs/ARCHITECTURE.md), where trashing reports that it isn't supported.
            throw CocoaError(.featureUnsupported)
        #endif
    }

    public func trashItemReturningURL(at url: URL) throws -> URL? {
        #if canImport(Darwin)
            var resultingItem: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &resultingItem)
            return resultingItem.map { $0 as URL }
        #else
            throw CocoaError(.featureUnsupported)
        #endif
    }

    public func modificationDate(at url: URL) -> Date? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return attributes[.modificationDate] as? Date
    }

    public func info(at url: URL) -> FileInfo? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let type = attributes[.type] as? FileAttributeType
        var identity: FileIdentity?
        if let volume = (attributes[.systemNumber] as? NSNumber)?.uint64Value,
            let file = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
        {
            identity = FileIdentity(volume: volume, file: file)
        }
        return FileInfo(
            isDirectory: type == .typeDirectory,
            isSymbolicLink: type == .typeSymbolicLink,
            isSpecial: type != .typeRegular && type != .typeDirectory && type != .typeSymbolicLink,
            byteCount: (attributes[.size] as? NSNumber)?.int64Value ?? 0,
            modified: attributes[.modificationDate] as? Date,
            created: attributes[.creationDate] as? Date,
            identity: identity,
            isEvicted: type == .typeRegular && LocalFileSystem.isDataless(url),
            isPackage: type == .typeDirectory && LocalFileSystem.isPackage(url))
    }

    /// Whether a folder is a document package: as the system says, or by its extension.
    private static func isPackage(_ url: URL) -> Bool {
        if FileInfo.packageExtensions.contains(url.pathExtension.lowercased()) {
            return true
        }
        #if canImport(Darwin)
            return (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
        #else
            return false
        #endif
    }

    /// Whether the file's contents are in iCloud only: the "dataless" flag, read without downloading anything.
    private static func isDataless(_ url: URL) -> Bool {
        #if canImport(Darwin)
            var status = stat()
            // SF_DATALESS
            return lstat(url.path, &status) == 0 && status.st_flags & 0x4000_0000 != 0
        #else
            return false
        #endif
    }
}
