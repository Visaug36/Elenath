import ElenathCore
import Foundation

/// The calendar's sentences for the user (from Ithil's `LibraryMessages`). Technical details go to the log,
/// never here. Each sentence is its own localized string.
enum CalendarMessages {
    // MARK: - Opening

    static func couldNotOpen(_ error: any Error) -> String {
        if (error as? CalendarStoreError) == .notAFolder {
            return joined(
                String(
                    localized: "The calendar's folder can't be used: “Calendar” in your library is a file or a link."),
                String(localized: "Move it out of the library folder, and Elenath makes a calendar folder there."))
        }
        if let storeError = error as? DocumentStoreError, case .unreadable = storeError {
            return joined(
                String(localized: "The calendar file is damaged, and there's no backup Elenath can restore it from."),
                String(localized: "Elenath left the file as it was."))
        }
        if isUnavailable(error) {
            return joined(
                String(localized: "Elenath couldn't read the calendar file just now."),
                String(localized: "Nothing was changed. To try again, quit Elenath and open it again."))
        }
        return joined(String(localized: "Elenath couldn't open the calendar."), error.localizedDescription)
    }

    // MARK: - Saving

    static func saveFailed(_ error: any Error) -> String {
        if (error as? DocumentStoreError) == .readOnly {
            return joined(
                String(localized: "This calendar was saved by a newer version."),
                String(localized: "This version of Elenath won't change it."))
        }
        if (error as? DocumentStoreError) == .changedOnDisk {
            return joined(
                String(
                    localized: "Your calendar was changed outside Elenath, so your latest change couldn't be saved."),
                String(localized: "The calendar is shown as it is now."),
                String(localized: "Make your change again."))
        }
        if (error as? CocoaError)?.code == .fileNoSuchFile {
            return joined(
                String(localized: "Elenath can't find its folder. Your changes are still open in Elenath."),
                String(localized: "Reconnect the drive or put the folder back, then try again."))
        }
        if isUnavailable(error) {
            return changesStillOpen
        }
        return joined(String(localized: "Elenath couldn't save your latest changes."), error.localizedDescription)
    }

    /// events.json can't be read just now, so nothing was saved over it.
    static var changesStillOpen: String {
        joined(
            String(
                localized: "Elenath couldn't read the calendar file just now. Your changes are still open in Elenath."),
            String(localized: "Try again in a moment."))
    }

    /// A subject's home couldn't be saved. It stays as the user chose it.
    static func settingsSaveFailed(_ error: any Error) -> String {
        let notSaved = String(localized: "Elenath couldn't save the calendar's settings.")
        if (error as? LibraryCatalogError) == .readOnly || (error as? DocumentStoreError) == .readOnly {
            // The library is from a newer version, so trying again can't help.
            return joined(notSaved, LibraryMessages.operationFailed(error))
        }
        // The settings are in library.json. When it changed outside Elenath, it was read again before this is said, so a
        // save that is still refused means that it couldn't be read.
        let isUnread = isUnavailable(error) || (error as? DocumentStoreError) == .changedOnDisk
        let reason =
            isUnread
            ? String(localized: "Elenath couldn't read the library file just now.") : error.localizedDescription
        return joined(
            notSaved, reason, String(localized: "Your changes are still open in Elenath."),
            String(localized: "Try again in a moment."))
    }

    /// Whether the file couldn't be read just now. It may be fine, so nothing calls it damaged.
    static func isUnavailable(_ error: any Error) -> Bool {
        if let storeError = error as? DocumentStoreError, case .unavailable = storeError {
            return true
        }
        return false
    }

    // MARK: - Recovery

    /// What happened and what Elenath did, for the "Elenath restored your calendar" alert.
    static func recovery(_ report: RecoveryReport) -> String {
        var sentences: [String] = []
        if report.damagedFileMovedTo != nil {
            sentences.append(String(localized: "Your calendar file was damaged."))
        } else {
            sentences.append(String(localized: "Your calendar file was missing."))
        }
        let savedText = report.recoveredSavedAt?.formatted(date: .long, time: .shortened)
        switch (report.source, savedText) {
        case (.backup, let savedAt?):
            sentences.append(String(localized: "Elenath restored the backup saved \(savedAt)."))
            sentences.append(String(localized: "Changes made after that may be missing."))
        case (.backup, nil):
            sentences.append(String(localized: "Elenath restored its newest backup."))
            sentences.append(String(localized: "Changes made after that may be missing."))
        case (.safetyCopy, let savedAt?):
            sentences.append(
                String(localized: "Elenath restored the safety copy it keeps on this Mac, saved \(savedAt)."))
        case (.safetyCopy, nil):
            sentences.append(String(localized: "Elenath restored the safety copy it keeps on this Mac."))
        }
        if let damaged = report.damagedFileMovedTo {
            let path = FolderAccess.displayPath(damaged.path)
            sentences.append(String(localized: "The damaged file was kept at \(path)."))
        }
        return sentences.joined(separator: " ")
    }

    static var startedOverLostFile: String {
        joined(
            String(localized: "The calendar's file was missing, and there was no backup to bring it back from."),
            String(localized: "Elenath started an empty calendar. The event folders and their files are untouched."))
    }

    private static func joined(_ sentences: String...) -> String {
        sentences.joined(separator: " ")
    }
}
