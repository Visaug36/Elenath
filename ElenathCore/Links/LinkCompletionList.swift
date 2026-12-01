import Foundation

/// The note titles "[[" offers as links, best first: titles that start with what was typed, then titles that
/// contain it, each in the order Finder sorts names. Sorted once when made, off the main thread, so each keystroke
/// after "[[" is one pass that ends as soon as enough titles are found (review C, finding 3: sorting every title
/// at each keystroke made typing stutter in a big library).
public struct LinkCompletionList: Sendable {
    private struct Entry: Sendable {
        var key: String
        var note: NoteRef
    }

    private let entries: [Entry]
    private let resolver: LinkResolver

    public init(context: LinkContext) {
        resolver = context.resolver
        entries = context.catalog.notes.map { Entry(key: NameSanitizer.key($0.title), note: $0) }.sorted {
            first, second in
            switch first.note.title.localizedStandardCompare(second.note.title) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: first.note.path.description < second.note.path.description
            }
        }
    }

    /// At most `limit` link targets for `partial` (what follows "[["), as short as they can be written from
    /// `source`, which isn't offered itself.
    public func targets(matching partial: String, from source: NoteRef, limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        let key = NameSanitizer.key(partial.trimmingCharacters(in: .whitespaces))
        // Twice as many as wanted: two notes may be written the same way, and only one of them is kept.
        let wanted = limit * 2
        var picked: [NoteRef] = []
        for entry in entries where entry.note != source && (key.isEmpty || entry.key.hasPrefix(key)) {
            picked.append(entry.note)
            if picked.count == wanted {
                break
            }
        }
        if !key.isEmpty, picked.count < wanted {
            for entry in entries
            where entry.note != source && !entry.key.hasPrefix(key) && entry.key.contains(key) {
                picked.append(entry.note)
                if picked.count == wanted {
                    break
                }
            }
        }
        var seen = Set<String>()
        var result: [String] = []
        for note in picked {
            let target = resolver.shortestTarget(for: note, from: source)
            if seen.insert(target).inserted {
                result.append(target)
            }
            if result.count == limit {
                break
            }
        }
        return result
    }
}
