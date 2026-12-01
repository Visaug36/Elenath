import ElenathCore
import SwiftUI

/// What search results and related notes show of a hit: its symbol, and its place line (docs/DESIGN.md,
/// "Search and Jump" and "The editor").
enum HitDisplay {
    /// A note's kind's symbol, or the file type's, or the calendar's for a file in an event's folder.
    static func symbol(for hit: SearchHit) -> String {
        switch hit.item {
        case .note: KindStyle.symbol(for: hit.kind ?? .note)
        case .file(_, let path): fileSymbol(path.name)
        case .eventFile: "calendar"
        }
    }

    /// What the symbol shows, for VoiceOver: the kind of note, or of file.
    static func kindName(for hit: SearchHit) -> String {
        switch hit.item {
        case .note:
            return KindStyle.name(for: hit.kind ?? .note)
        case .file(_, let path):
            return fileKindName(path.name)
        case .eventFile(_, _, let path):
            return String(
                localized: "\(fileKindName(path.name)) in an event's folder",
                comment: "VoiceOver: a search result's kind, e.g. \"PDF in an event's folder\"")
        }
    }

    /// What opening a hit does, for VoiceOver.
    static func openingHint(for hit: SearchHit) -> String {
        switch hit.item {
        case .note:
            String(localized: "Opens the note at the passage", comment: "VoiceOver hint for a search result")
        case .file:
            String(localized: "Opens the file in its app", comment: "VoiceOver hint for a search result")
        case .eventFile:
            String(
                localized: "Shows the file in its event's folder in Finder",
                comment: "VoiceOver hint for a search result")
        }
    }

    static func fileKindName(_ name: String) -> String {
        switch FileTextKind(fileName: name) {
        case .pdf: String(localized: "PDF", comment: "A kind of file, as search results name it")
        case .picture: String(localized: "Picture", comment: "A kind of file, as search results name it")
        case .plainText: String(localized: "Text file", comment: "A kind of file, as search results name it")
        case nil: String(localized: "File", comment: "A kind of file, as search results name it")
        }
    }

    static func fileSymbol(_ name: String) -> String {
        switch FileTextKind(fileName: name) {
        case .pdf: "doc.richtext"
        case .picture: "photo"
        case .plainText: "doc.plaintext"
        case nil: "doc"
        }
    }
}

/// The place line of a hit: the space dot with the space and folder, or with the event's title and day for a
/// file in an event's folder, and the page of a PDF.
struct HitPlaceLabel: View {
    let hit: SearchHit
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            switch hit.item {
            case .note(let note):
                PlaceLabel(container: note.container, folder: note.path.folder)
            case .file(let container, let path):
                PlaceLabel(container: container, folder: path.folder)
            case .eventFile(let container, let event, _):
                HStack(spacing: 5) {
                    SpaceDot(space: model.space(of: container), size: 6)
                    if let label = model.eventLabel(of: event) {
                        Text(
                            "\(label.title) · \(label.day)",
                            comment:
                                "A search result's place: the event's title and its day, e.g. \"Physics Lecture · Mon 16 Nov\""
                        )
                        .font(Typography.footnote)
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(1)
                    }
                }
            }
            if let page = hit.page {
                Text("Page \(page)", comment: "The page of a PDF a search result was found on")
                    .font(Typography.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.textTertiary)
            }
        }
    }
}
