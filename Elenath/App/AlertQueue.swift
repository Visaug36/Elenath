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
    }

    let kind: Kind
    let message: String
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

    /// Whether `showWaiting(whenFree:)` has something to do. What waits is looked at only while no alert is open: the
    /// window isn't drawn again under one when something is added.
    var wantsNext: Bool { !isOpen && !waiting.isEmpty }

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

    /// What the alerts of this kind say is over: none of them comes any more, and an open one closes.
    func remove(_ kind: AppAlert.Kind) {
        waiting.removeAll { $0.kind == kind }
        if shown?.kind == kind {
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

    /// Shows what waits, one alert at a time, until it is cancelled. `isFree` tells whether the window is on the screen
    /// and has no sheet. It has to be free for a whole pause: the sheet of the alert before is gone then, and SwiftUI
    /// has drawn the window without an alert, or it wouldn't present another one.
    func showWaiting(whenFree isFree: @MainActor () -> Bool) async {
        do {
            while true {
                if wantsNext, isFree() {
                    try await Task.sleep(for: AlertQueue.pause)
                    if wantsNext, isFree() {
                        latest = waiting.removeFirst()
                        isOpen = true
                    }
                }
                try await Task.sleep(for: AlertQueue.pause)
            }
        } catch {}
    }
}
