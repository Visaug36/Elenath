import AppKit
import ElenathCore
import SwiftUI

/// The main window's content: one screen per `LibraryState`, plus the alert for what Elenath has to tell.
///
/// Until onboarding is done (`AppSettings.hasCompletedOnboarding`), `.needsFolder` shows onboarding's
/// welcome and folder pages, and `.ready` its first-spaces page; afterwards they show `ChooseFolderView`
/// and the library. The window's undo manager becomes `AppModel.undoManager` and `CalendarModel.undoManager`,
/// so Edit › Undo and Redo reach what was done to notes, folders, spaces and events.
struct MainView: View {
    /// The main window's scene ID, for `openWindow(id:)`.
    static let windowID = "main"

    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationsController.self) private var notifications
    @Environment(\.undoManager) private var undoManager
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        content
            .frame(minWidth: Metrics.windowMinimumWidth, minHeight: Metrics.windowMinimumHeight)
            .modifier(QueuedAlert())
            .onAppear {
                model.undoManager = undoManager
                model.calendar.undoManager = undoManager
                let openWindow = openWindow
                notifications.openMainWindow = {
                    openWindow(id: MainView.windowID)
                }
            }
            .onChange(of: undoManager) { _, newValue in
                model.undoManager = newValue
                model.calendar.undoManager = newValue
            }
            .onChange(of: model.demoOpensSettings) { _, opens in
                guard opens else { return }
                model.demoOpensSettings = false
                openSettings()
            }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .needsFolder:
            if settings.hasCompletedOnboarding {
                ChooseFolderView()
            } else {
                OnboardingView(startAt: .welcome)
            }
        case .loading:
            LoadingView(isStarry: !settings.hasCompletedOnboarding)
        case .ready:
            if settings.hasCompletedOnboarding {
                LibraryWindow()
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        VStack(spacing: 0) {
                            if let offer = model.visibleLinkRepairOffer {
                                LinkRepairBanner(offer: offer)
                            }
                            if model.isReadOnly {
                                ReadOnlyBanner()
                            }
                        }
                    }
            } else {
                OnboardingView(startAt: .spaces)
            }
        case .folderMissing(let path):
            FolderMissingView(path: path)
        case .noLibrary(let path):
            NoLibraryView(path: path)
        case .unreadable(let path, let message):
            UnreadableLibraryView(path: path, message: message)
        }
    }
}

/// A quiet spinner while the library opens. It only appears after a moment, so a fast launch doesn't
/// flash it. During onboarding it keeps the star field, so the stars don't blink out between pages.
private struct LoadingView: View {
    /// Whether to lay the star field over the background (during onboarding).
    var isStarry = false
    @State private var showsSpinner = false

    var body: some View {
        ZStack {
            if showsSpinner {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Text("Opening your library"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Color.backgroundWindow
                if isStarry {
                    StarField()
                }
            }
            .ignoresSafeArea()
        }
        .task {
            do {
                try await Task.sleep(for: .milliseconds(400))
                showsSpinner = true
            } catch {}
        }
    }
}

/// A slim strip along the bottom of the window while the library is read-only.
private struct ReadOnlyBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .foregroundStyle(Color.accentText)
                .accessibilityHidden(true)
            Text("Read-only: this library was saved by a newer version of Elenath. Update Elenath to make changes.")
                .font(Typography.secondary)
                .foregroundStyle(Color.textSecondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(Color.backgroundSidebar)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.separatorLine)
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The alert that `AppModel.alerts` shows, with the title and the buttons of its kind. A button closes its alert before it
/// does anything, so what goes wrong then gets the next one.
private struct QueuedAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var window = WindowReference()

    func body(content: Content) -> some View {
        let alerts = model.alerts
        let alert = alerts.latest
        let isPresented = Binding(
            get: { alerts.isOpen },
            set: { isOpen in
                if !isOpen, let alert {
                    alerts.close(alert)
                }
            })
        let title = alert.map { LibraryMessages.title(of: $0.kind) } ?? ""
        content
            .background {
                WindowReader(reference: window)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .alert(Text(verbatim: title), isPresented: isPresented, presenting: alert) { alert in
                buttons(of: alert)
            } message: { alert in
                Text(verbatim: alert.message)
            }
            .task(id: alerts.hasAlerts) {
                guard alerts.hasAlerts else { return }
                await alerts.showWaiting { window.look }
            }
            .onDisappear {
                alerts.windowClosed()
            }
    }

    @ViewBuilder private func buttons(of alert: AppAlert) -> some View {
        switch alert.kind {
        case .keptEdits:
            Button("Put Them Back") {
                model.alerts.close(alert)
                model.putRecoveredEditsBack()
            }
            Button("Later", role: .cancel) {
                model.alerts.close(alert)
                model.postponeRecoveredEdits()
            }
        case .calendarNotSaved, .homeNotSaved:
            Button("Try Again") {
                model.alerts.close(alert)
                model.calendar.retrySave()
            }
            Button("OK", role: .cancel) {
                model.alerts.close(alert)
            }
        case .recovery, .folder, .operation, .calendarRestored, .calendarStartedOver, .changeGone, .files:
            Button("OK") {
                model.alerts.close(alert)
            }
        }
    }
}

/// The window that an alert would open on.
@MainActor private final class WindowReference {
    weak var view: NSView?

    /// What it looks like now. `isPresented` can't tell: it is false before the sheet of an alert is gone.
    var look: AlertWindow {
        guard let window = view?.window, window.isVisible else { return .away }
        return window.attachedSheet == nil ? .free : .covered
    }
}

/// An empty view, only there to know its window.
private struct WindowReader: NSViewRepresentable {
    let reference: WindowReference

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        reference.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
