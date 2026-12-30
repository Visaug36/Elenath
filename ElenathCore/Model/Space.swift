import Foundation

/// A space: a top-level folder of the library with its settings from space.json.
public struct Space: Hashable, Sendable, Identifiable {
    public var id: SpaceID
    /// The folder's name, which is the space's name.
    public var name: String
    public var color: SpaceColor
    /// An SF Symbol name.
    public var symbol: String
    /// A sealed space's content is used only while working inside it (see `Reach`).
    public var isSealed: Bool
    /// What the space is for, in a sentence. Helps file things here.
    public var description: String
    /// Words that mean this space, for filing and for Quick Capture ("uni: …"). Lowercase, no duplicates.
    public var keywords: [String]
    /// Its space.json was written by a newer Elenath, so nothing in the space is changed.
    public var isReadOnly: Bool

    public init(
        id: SpaceID = SpaceID(),
        name: String,
        color: SpaceColor = .fallback,
        symbol: String = Space.fallbackSymbol,
        isSealed: Bool = false,
        description: String = "",
        keywords: [String] = [],
        isReadOnly: Bool = false
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.symbol = symbol
        self.isSealed = isSealed
        self.description = description
        self.keywords = Space.normalizedKeywords(keywords)
        self.isReadOnly = isReadOnly
    }

    /// This space with a change made to it: what differs between `shown`, the space as the user saw it, and `edited`,
    /// what they made of it, is taken from `edited`. The rest stays, as it can be newer than what they saw, and so do
    /// the id and `isReadOnly`.
    public func applying(changesFrom shown: Space, to edited: Space) -> Space {
        var space = self
        func take<Value: Equatable>(_ setting: WritableKeyPath<Space, Value>) {
            if edited[keyPath: setting] != shown[keyPath: setting] {
                space[keyPath: setting] = edited[keyPath: setting]
            }
        }
        take(\.name)
        take(\.color)
        take(\.symbol)
        take(\.isSealed)
        take(\.description)
        take(\.keywords)
        return space
    }

    /// The symbol a space gets when nothing else is chosen.
    public static let fallbackSymbol = "folder"

    /// Keywords as they are stored: trimmed, lowercase, without empty ones or duplicates, in their order.
    public static func normalizedKeywords(_ keywords: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for keyword in keywords {
            let cleaned = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !cleaned.isEmpty, seen.insert(cleaned).inserted {
                result.append(cleaned)
            }
        }
        return result
    }
}

extension [Space] {
    /// The space that `shown`, as the user saw it, is by now, or nil when it is gone: the one with its id, or else the
    /// one in the folder with its name. A stand-in for settings that couldn't be read can have had an id of its own.
    public func current(of shown: Space) -> Space? {
        let key = NameSanitizer.key(shown.name)
        return first { $0.id == shown.id } ?? first { $0.name == shown.name }
            ?? first { NameSanitizer.key($0.name) == key }
    }
}
