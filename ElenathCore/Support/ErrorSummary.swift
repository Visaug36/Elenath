import Foundation

/// An error as the diagnostics report may show it: its type, its case and its code, never its message or
/// values. An error's own description can name a file and its folder, and a temporary folder's path names the
/// Mac's user.
public enum ErrorSummary {
    public static func describe(_ error: any Error) -> String {
        var name = String(describing: type(of: error))
        let mirror = Mirror(reflecting: error)
        if mirror.displayStyle == .enum {
            // The case's name, never its values.
            name += "." + (mirror.children.first?.label ?? String(describing: error))
        }
        let bridged = error as NSError
        return "\(name) (\(bridged.domain) \(bridged.code))"
    }
}
