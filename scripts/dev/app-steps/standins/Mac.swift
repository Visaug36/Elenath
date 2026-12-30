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

@MainActor final class NSWindow {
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
