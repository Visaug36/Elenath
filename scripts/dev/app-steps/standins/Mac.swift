import Foundation

// What Foundation and AppKit have on a Mac only.

/// Localized strings are their English keys here.
struct EnglishText: ExpressibleByStringInterpolation {
    let text: String
    init(stringLiteral value: String) { text = value }
}

extension String {
    init(localized: EnglishText, comment: StaticString? = nil) { self = localized.text }
    init(localized: EnglishText, table: String?, comment: StaticString? = nil) { self = localized.text }
}

extension AttributedString {
    /// With what macOS makes of `^[2 note](inflect: true)`.
    init(localized: EnglishText) {
        self.init(
            localized.text.replacing(#/\^\[(\d+) (\w+)\]\(inflect: true\)/#) { counted in
                "\(counted.1) \(counted.2)\(counted.1 == "1" ? "" : "s")"
            })
    }
}

/// Counts the steps that were registered and dropped. It doesn't undo anything.
final class UndoManager {
    var levelsOfUndo = 0
    var isUndoing = false
    var isRedoing = false
    private(set) var actionNames: [String] = []
    var canUndo: Bool { !actionNames.isEmpty }
    var undoActionName: String { actionNames.last ?? "" }

    func registerUndo<Target: AnyObject>(withTarget target: Target, handler: @escaping (Target) -> Void) {
        actionNames.append("")
    }
    func setActionName(_ name: String) {
        guard !actionNames.isEmpty else { return }
        actionNames[actionNames.count - 1] = name
    }
    func removeAllActions(withTarget target: Any) { actionNames.removeAll() }
    @MainActor func registerAsOwnGroup(_ body: () -> Void) { body() }
}

/// The parts of an alert that the crash check looks for.
@MainActor class NSView {
    var subviews: [NSView] = []
}

final class NSTextField: NSView {
    let stringValue: String
    init(labelWithString text: String) { stringValue = text }
}

final class NSTextView: NSView {
    var string = ""
}

final class NSButton: NSView {
    let title: String
    private let onClick: @MainActor () -> Void
    init(title: String, onClick: @escaping @MainActor () -> Void) {
        self.title = title
        self.onClick = onClick
    }
    func performClick(_ sender: Any?) { onClick() }
}

@MainActor final class NSWindow {
    var isVisible = true
    var contentView: NSView?
    var attachedSheet: NSWindow?
    func endSheet(_ sheet: NSWindow, returnCode: NSApplication.ModalResponse) { attachedSheet = nil }
}

@MainActor final class NSApplication {
    enum ModalResponse { case cancel }
    let windows = [NSWindow()]
}

// swift-format-ignore: AlwaysUseLowerCamelCase
@MainActor let NSApp = NSApplication()

// swift-format-ignore: AlwaysUseLowerCamelCase
let UNNotificationDismissActionIdentifier = "dismiss"

enum UserNotificationScheduler {
    static let openFilesActionIdentifier = "open files"
}

enum NSSound {
    static func beep() { FileHandle.standardOutput.write(Data("    (beep)\n".utf8)) }
}
