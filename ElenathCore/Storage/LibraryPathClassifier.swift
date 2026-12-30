import Foundation

/// What a batch of file system changes inside the library folder means for Elenath.
public struct LibraryChange: Hashable, Sendable {
    /// The library's own shape may have changed: a space's folder came, went or was renamed, or a
    /// space's settings were written. The catalog has to be opened again.
    public var reloadsCatalog = false
    /// The containers in which something changed. Their index needs a refresh.
    public var containers: Set<Container> = []
    /// The notes that changed, so that one that is open can react.
    public var notes: Set<NoteRef> = []
    /// The calendar's events.json may have changed, or its folder came, went or was renamed: the calendar
    /// has to be read again (unless the change was Elenath's own save).
    public var reloadsCalendar = false
    /// Something changed in the calendar's event folders: a file came or went, or a folder was renamed or
    /// moved in Finder. Event folders are looked up again and their file lists refreshed.
    public var calendarFiles = false

    public init() {}

    /// Anything may have changed, because nobody can say what did, or nobody looked for a while. The catalog and the
    /// calendar have to be read again, and the event folders looked up. With the catalog comes every container's index.
    public static var everything: LibraryChange {
        var change = LibraryChange()
        change.reloadsCatalog = true
        change.reloadsCalendar = true
        change.calendarFiles = true
        return change
    }

    public var isEmpty: Bool {
        !reloadsCatalog && containers.isEmpty && notes.isEmpty && !reloadsCalendar && !calendarFiles
    }

    /// Adds what another batch found.
    public mutating func merge(_ other: LibraryChange) {
        reloadsCatalog = reloadsCatalog || other.reloadsCatalog
        containers.formUnion(other.containers)
        notes.formUnion(other.notes)
        reloadsCalendar = reloadsCalendar || other.reloadsCalendar
        calendarFiles = calendarFiles || other.calendarFiles
    }
}

/// Sorts the paths a folder watcher reports by what they mean (docs/ARCHITECTURE.md, "The watcher"), so
/// that a `.DS_Store` written by Finder, a backup of space.json or a file that is still being copied
/// doesn't cost anything.
public enum LibraryPathClassifier {
    /// - Parameters:
    ///   - paths: Absolute paths with symbolic links resolved, as FSEvents reports them.
    ///   - rootPath: The library folder, resolved the same way.
    ///   - spaces: The spaces as the catalog last found them.
    public static func classify(paths: [String], rootPath: String, spaces: [Space]) -> LibraryChange {
        var change = LibraryChange()
        var spacesByName: [String: SpaceID] = [:]
        for space in spaces {
            spacesByName[NameSanitizer.key(space.name)] = space.id
        }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        for path in paths {
            // The library folder itself, or something that can't be placed, means everything.
            guard path.hasPrefix(prefix) else {
                change.merge(.everything)
                continue
            }
            let parts = path.dropFirst(prefix.count).split(separator: "/").map(String.init)
            guard let first = parts.first else {
                change.merge(.everything)
                continue
            }
            if first.hasPrefix(".") {
                continue  // Elenath's own files, and other hidden items.
            }
            let container: Container
            if NameSanitizer.key(first) == NameSanitizer.key(NameSanitizer.inboxFolderName) {
                container = .inbox
            } else if let space = spacesByName[NameSanitizer.key(first)] {
                container = .space(space)
            } else if NameSanitizer.key(first) == NameSanitizer.key(NameSanitizer.calendarFolderName) {
                classifyCalendar(Array(parts.dropFirst()), into: &change)
                continue
            } else {
                // A folder Elenath doesn't know yet, or a file beside the spaces. A file there is nothing
                // to Elenath, but only the catalog can tell the two apart.
                change.reloadsCatalog = true
                continue
            }
            let rest = Array(parts.dropFirst())
            guard !rest.isEmpty else {
                if container == .inbox {
                    change.containers.insert(.inbox)
                } else {
                    change.reloadsCatalog = true  // A space's folder was renamed, moved or deleted.
                }
                continue
            }
            if rest[0] == LibraryLayout.spaceMetadataFolderName {
                // The space's settings, or their folder moved in or away as a whole.
                if rest.count == 1 || rest == [LibraryLayout.spaceMetadataFolderName, LibraryLayout.spaceFileName] {
                    change.reloadsCatalog = true
                }
                continue
            }
            if rest.contains(where: { $0.hasPrefix(".") }) {
                continue
            }
            change.containers.insert(container)
            if let name = rest.last, ItemPath.isNoteFileName(name),
                !rest.dropLast().contains(where: NameSanitizer.isReservedInSpace),
                let itemPath = ItemPath(rest.joined(separator: "/"))
            {
                change.notes.insert(NoteRef(container: container, path: itemPath))
            }
        }
        return change
    }

    /// A path inside the calendar's folder (a space from Elenath 0.1 called "Calendar" was matched as a
    /// space before this).
    private static func classifyCalendar(_ rest: [String], into change: inout LibraryChange) {
        guard let first = rest.first else {
            // The calendar's folder itself came, went or was renamed. It can be a space's too, or have been one's until
            // now, and only the catalog can tell.
            change.reloadsCalendar = true
            change.calendarFiles = true
            change.reloadsCatalog = true
            return
        }
        if first == LibraryLayout.calendarMetadataFolderName {
            // Only events.json matters, or its folder moved in or away as a whole. Backups, damaged copies set aside and
            // half-written files don't.
            if rest.count == 1 || rest == [LibraryLayout.calendarMetadataFolderName, CalendarDocument.fileName] {
                change.reloadsCalendar = true
            }
            return
        }
        if rest.last == ".DS_Store" {
            return
        }
        change.calendarFiles = true
    }
}
