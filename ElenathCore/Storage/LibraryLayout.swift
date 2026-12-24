import Foundation

/// Where things are inside a library folder (docs/FORMAT.md, "The library folder").
public enum LibraryLayout {
    /// The hidden folder inside the library that holds library.json and its backups.
    public static let metadataFolderName = ".elenath"
    /// The hidden folder inside a space that holds space.json and its backups.
    public static let spaceMetadataFolderName = ".space"
    public static let libraryFileName = "library.json"
    public static let spaceFileName = "space.json"
    public static let backupsFolderName = "backups"
    /// The hidden folder inside the calendar's folder that holds events.json: Ithil's name, so the folder
    /// stays a valid Ithil folder.
    public static let calendarMetadataFolderName = ".ithil"

    /// `<root>/.elenath`
    public static func metadataFolder(in root: URL) -> URL {
        root.appending(component: metadataFolderName, directoryHint: .isDirectory)
    }

    /// `<root>/.elenath/new-space-<id>`: where a new space is made, until it is complete and moves to its place.
    static func unfinishedSpaceFolder(for id: SpaceID, in root: URL) -> URL {
        metadataFolder(in: root).appending(
            component: "new-space-\(id.rawValue.uuidString)", directoryHint: .isDirectory)
    }

    /// `<root>/Inbox`
    public static func inboxFolder(in root: URL) -> URL {
        root.appending(component: NameSanitizer.inboxFolderName, directoryHint: .isDirectory)
    }

    /// `<root>/Calendar`
    public static func calendarFolder(in root: URL) -> URL {
        root.appending(component: NameSanitizer.calendarFolderName, directoryHint: .isDirectory)
    }

    /// `<root>/Calendar/.ithil`
    public static func calendarMetadataFolder(in root: URL) -> URL {
        calendarFolder(in: root).appending(component: calendarMetadataFolderName, directoryHint: .isDirectory)
    }

    /// `<safety directory>/<library id>`: the safety copies of a library's space.json files and of its
    /// calendar, and the record of which folder is which space. Outside the library, on this Mac only.
    public static func safetyDirectory(of libraryID: LibraryID, in safetyDirectory: URL) -> URL {
        safetyDirectory.appending(component: libraryID.rawValue.uuidString, directoryHint: .isDirectory)
    }

    /// `<space folder>/.space`
    public static func spaceMetadataFolder(in spaceFolder: URL) -> URL {
        spaceFolder.appending(component: spaceMetadataFolderName, directoryHint: .isDirectory)
    }
}
