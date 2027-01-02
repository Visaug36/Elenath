import Foundation
import Observation

/// Something the main window tells the user in an alert.
struct AppAlert: Equatable {
    /// What it is about: its title and its buttons.
    enum Kind {
        /// A settings file was restored, or a space was sealed because its settings couldn't be read.
        case recovery
        /// Edits that couldn't be saved before Elenath last closed can be put back.
        case keptEdits
        /// The folder the user just chose can't be used.
        case folder
        /// Something the user asked for couldn't be done.
        case operation
        /// The calendar came back from a backup or the safety copy.
        case calendarRestored
        /// The calendar was lost, with nothing to bring it back from, and an empty one was started.
        case calendarStartedOver
        /// A change to the calendar isn't saved yet.
        case calendarNotSaved
        /// The home of a subject isn't saved yet. It is in another file than the calendar.
        case homeNotSaved
        /// A change to the calendar is gone, or can never be saved, because another version took its place.
        case changeGone
        /// Something went wrong with an event's files or its folder.
        case files
    }

    let kind: Kind
    let message: String
}

/// What the window that alerts open on looks like.
enum AlertWindow {
    /// It isn't on the screen: closed, hidden or in the Dock.
    case away
    /// It is on the screen, without a sheet.
    case free
    /// It is on the screen with a sheet, an alert's or another one.
    case covered
}

/// The main window's alerts, one after another. SwiftUI ignores what changes in an alert that is open, so whatever else
/// happens meanwhile waits here until that is closed.
@Observable @MainActor
final class AlertQueue {
    private static let pause = Duration.milliseconds(300)

    /// The alert on the screen, or the one before: its words hold still while its sheet goes away.
    private(set) var latest: AppAlert?
    /// Whether `latest` is on the screen.
    private(set) var isOpen = false
    private var waiting: [AppAlert] = []

    /// The alert on the screen. Another one never takes its place while it is open.
    var shown: AppAlert? { isOpen ? latest : nil }

    /// Whether an alert is open or waits, and `showWaiting(on:)` has something to do. What waits is looked at only
    /// while none is open: the window isn't drawn again under one when something is added.
    var hasAlerts: Bool { isOpen || !waiting.isEmpty }

    /// Shows an alert once the ones before it are closed. The same one isn't there twice.
    func add(_ alert: AppAlert) {
        guard alert != shown, !waiting.contains(alert) else { return }
        waiting.append(alert)
    }

    /// The user closed this alert. SwiftUI can say so late, when another one is open.
    func close(_ alert: AppAlert) {
        guard alert == shown else { return }
        isOpen = false
    }

    /// What the alerts of these kinds say is over: none of them comes any more, and an open one closes. The calendar
    /// calls this at every save, so the window isn't drawn again when nothing was taken away.
    func remove(_ kinds: AppAlert.Kind...) {
        if waiting.contains(where: { kinds.contains($0.kind) }) {
            waiting.removeAll { kinds.contains($0.kind) }
        }
        if let shown, kinds.contains(shown.kind) {
            isOpen = false
        }
    }

    /// Nobody read the alert that was open: it is the first one when there is a window again.
    func windowClosed() {
        guard let shown else { return }
        isOpen = false
        waiting.insert(shown, at: 0)
    }

    /// What the first alert of this kind says, open or waiting.
    func message(of kind: AppAlert.Kind) -> String? {
        if let shown, shown.kind == kind {
            return shown.message
        }
        return waiting.first { $0.kind == kind }?.message
    }

    /// Shows what waits, one alert at a time, until it is cancelled. It looks at the window again and again, and does
    /// something only when that was free for a whole pause:
    /// - *No alert is open:* the next one comes. The sheet of the one before is gone then, and SwiftUI has drawn the
    ///   window without an alert, or it wouldn't present another one.
    /// - *One is open, and its sheet was there:* it was closed, and SwiftUI didn't say so. It counts as closed, or no
    ///   other alert would ever come.
    func showWaiting(on window: @MainActor () -> AlertWindow) async {
        var before = (isFree: false, isOpen: false)
        var hadSheet = false
        do {
            while true {
                let look = window()
                let now = (isFree: look == .free, isOpen: isOpen)
                if isOpen, look == .covered {
                    hadSheet = true
                }
                if now.isFree, now == before {
                    if isOpen, hadSheet {
                        isOpen = false
                    } else if !isOpen, !waiting.isEmpty {
                        latest = waiting.removeFirst()
                        isOpen = true
                        hadSheet = false
                    }
                }
                before = now
                try await Task.sleep(for: AlertQueue.pause)
            }
        } catch {}
    }
}
