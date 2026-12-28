import Foundation

/// Called for every error that is logged, before the logging returns, with the logger's category. A step can change the
/// disk here, between a refused save and what comes after it.
nonisolated(unsafe) public var onError: ((_ category: String) -> Void)?

/// Nothing is written while this is true. `onError` is still called.
nonisolated(unsafe) public var isQuiet = false

public enum OSLogPrivacy { case `private`, `public`, auto }

public struct OSLogMessage: ExpressibleByStringInterpolation {
    public struct StringInterpolation: StringInterpolationProtocol {
        var text = ""
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ literal: String) { text += literal }
        public mutating func appendInterpolation<T>(_ value: T, privacy: OSLogPrivacy = .auto) { text += "\(value)" }
    }
    let text: String
    public init(stringLiteral value: String) { text = value }
    public init(stringInterpolation: StringInterpolation) { text = stringInterpolation.text }
}

/// Writes errors, warnings and notices to the output, private parts included: everything here is invented.
public struct Logger: Sendable {
    let category: String
    public init(subsystem: String, category: String) { self.category = category }
    public func error(_ message: OSLogMessage) {
        write("error", message)
        onError?(category)
    }
    public func warning(_ message: OSLogMessage) { write("warning", message) }
    public func notice(_ message: OSLogMessage) { write("notice", message) }
    public func info(_ message: OSLogMessage) {}
    public func debug(_ message: OSLogMessage) {}
    private func write(_ level: String, _ message: OSLogMessage) {
        guard !isQuiet else { return }
        FileHandle.standardOutput.write(Data("    \(level) \(category): \(message.text)\n".utf8))
    }
}
