import ElenathCore
import SwiftUI

/// The results for what is typed in the toolbar's search field, with filters for the space, the folder,
/// what kind, which tag and when.
///
/// A search reads what the place it was started from may read: from inside a sealed space that is the
/// space alone, and from anywhere else no sealed space is in it.
struct SearchResultsView: View {
    @Environment(AppModel.self) private var model
    @State private var hits: [SearchHit] = []
    @State private var hasSearched = false
    /// One space to search in, of those the search may read. Nil: all of them.
    @State private var spaceFilter: SpaceID?
    /// One folder of the space searched in, and what is inside it.
    @State private var folder: ItemPath?
    @State private var kind: NoteKind?
    @State private var tag: String?
    @State private var period: Period = .anyTime
    @State private var selection: SearchHit.Item?

    enum Period: Hashable, CaseIterable {
        case anyTime, pastWeek, pastMonth, pastYear

        var name: Text {
            switch self {
            case .anyTime: Text("Any Time")
            case .pastWeek: Text("Past Week")
            case .pastMonth: Text("Past Month")
            case .pastYear: Text("Past Year")
            }
        }

        func start(from now: Date) -> Date? {
            switch self {
            case .anyTime: nil
            case .pastWeek: now.addingTimeInterval(-7 * 86_400)
            case .pastMonth: now.addingTimeInterval(-31 * 86_400)
            case .pastYear: now.addingTimeInterval(-366 * 86_400)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            filters
            if hits.isEmpty && hasSearched {
                emptyState
            } else {
                results
            }
        }
        // The column notes are read in; the list's rows have insets of their own.
        .frame(maxWidth: Metrics.editorColumnWidth + 32)
        .frame(maxWidth: .infinity)
        .background(Color.backgroundWindow)
        .task(
            id: Query(
                text: model.searchText, space: spaceFilter, folder: folder, kind: kind, tag: tag, period: period,
                revision: model.contentRevision)
        ) {
            await search()
        }
    }

    /// The results, the selected one on an `AccentSoft` row as in the sidebar and Jump (the system's selection
    /// would put the row's text on amber). A click opens a result; ↑ and ↓ move, ↩ opens.
    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(hits, id: \.item) { hit in
                        Button {
                            selection = hit.item
                            open(hit.item)
                        } label: {
                            SearchResultRow(hit: hit)
                                .padding(.horizontal, 10)
                                .background {
                                    if selection == hit.item {
                                        RoundedRectangle(cornerRadius: Metrics.Radius.listRow, style: .continuous)
                                            .fill(Color.accentSoft)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(hit.item)
                        .accessibilityAddTraits(selection == hit.item ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .scrollContentBackground(.hidden)
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(.downArrow) {
                moveSelection(by: 1)
                return .handled
            }
            .onKeyPress(.upArrow) {
                moveSelection(by: -1)
                return .handled
            }
            .onKeyPress(.return) {
                guard let selection else { return .ignored }
                open(selection)
                return .handled
            }
            .onChange(of: selection) { _, item in
                if let item {
                    proxy.scrollTo(item)
                }
            }
        }
    }

    private func moveSelection(by step: Int) {
        guard !hits.isEmpty else { return }
        guard let current = hits.firstIndex(where: { $0.item == selection }) else {
            selection = hits[step > 0 ? 0 : hits.count - 1].item
            return
        }
        selection = hits[min(max(current + step, 0), hits.count - 1)].item
    }

    private struct Query: Hashable {
        var text: String
        var space: SpaceID?
        var folder: ItemPath?
        var kind: NoteKind?
        var tag: String?
        var period: Period
        var revision: Int
    }

    /// The space the search was started in, if it was started in one.
    private var originSpace: Space? {
        if case .space(let id) = model.searchOrigin {
            return model.space(id)
        }
        return nil
    }

    /// The space whose folders the folder filter offers: a sealed space the search started in, or the
    /// space chosen in the space filter.
    private var folderSpace: SpaceID? {
        if let space = originSpace, space.isSealed {
            return space.id
        }
        return spaceFilter
    }

    private var filters: some View {
        HStack(spacing: 8) {
            if let space = originSpace, space.isSealed {
                Label("\(space.name) only", systemImage: "lock.fill")
                    .font(Typography.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.controlFill, in: Capsule())
            } else if model.searchOrigin == .inbox {
                Label("Inbox only", systemImage: "tray")
                    .font(Typography.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.controlFill, in: Capsule())
            } else {
                // Spaces that mix: a sealed space is searched only from inside it.
                FilterMenu(
                    title: spaceFilter.flatMap { model.space($0) }.map { Text(verbatim: $0.name) }
                        ?? Text("Every Space"),
                    isActive: spaceFilter != nil
                ) {
                    Button("Every Space") {
                        spaceFilter = nil
                        folder = nil
                    }
                    ForEach(model.spaces.filter { !$0.isSealed }, id: \.id) { space in
                        Button {
                            spaceFilter = space.id
                            folder = nil
                        } label: {
                            Text(verbatim: space.name)
                        }
                    }
                }
            }
            if let folderSpace, let paths = model.folders[folderSpace], !paths.isEmpty {
                FilterMenu(
                    title: folder.map { Text(verbatim: Self.folderName($0)) } ?? Text("Any Folder"),
                    isActive: folder != nil
                ) {
                    Button("Any Folder") { folder = nil }
                    ForEach(paths, id: \.self) { path in
                        Button {
                            folder = path
                        } label: {
                            Text(verbatim: Self.folderName(path))
                        }
                    }
                }
            }
            FilterMenu(
                title: kind.map { Text(verbatim: KindStyle.name(for: $0)) } ?? Text("Any Kind"), isActive: kind != nil
            ) {
                Button("Any Kind") { kind = nil }
                ForEach(NoteKind.allCases, id: \.self) { choice in
                    Button(KindStyle.name(for: choice)) { kind = choice }
                }
            }
            FilterMenu(title: tag.map { Text(verbatim: "#\($0)") } ?? Text("Any Tag"), isActive: tag != nil) {
                Button("Any Tag") { tag = nil }
                ForEach(model.tags, id: \.tag) { choice in
                    Button {
                        tag = choice.tag
                    } label: {
                        Text(verbatim: "#\(choice.tag)")
                    }
                }
            }
            FilterMenu(title: period.name, isActive: period != .anyTime) {
                ForEach(Period.allCases, id: \.self) { choice in
                    Button {
                        period = choice
                    } label: {
                        choice.name
                    }
                }
            }
            Spacer()
            if hasSearched {
                Text("^[\(hits.count) result](inflect: true)")
                    .font(Typography.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.textTertiary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(.emptySearch)
                .accessibilityHidden(true)
                .padding(.bottom, 10)
            Text("Nothing by that name.")
                .font(Typography.emptyHeadline)
                .foregroundStyle(Color.textPrimary)
            Text("No notes match “\(model.searchText)”.")
                .font(Typography.secondary)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func search() async {
        guard let services = model.services else { return }
        let text = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            hits = []
            hasSearched = false
            return
        }
        // A short pause, so that typing a word is one search and not one per letter.
        do {
            try await Task.sleep(for: .milliseconds(80))
        } catch {
            return
        }
        var query = SearchQuery(text: text, tag: tag, kind: kind, limit: 60)
        query.modifiedAfter = period.start(from: model.timeSource.now)
        query.space = spaceFilter
        query.folder = folder
        // Words first, at once; then the same results fused with those by meaning, when they arrive. The
        // selected row stays selected as it moves.
        let found = (try? await services.retrieval.search(query, from: model.searchOrigin)) ?? []
        guard !Task.isCancelled else { return }
        show(found)
        let fused =
            (try? await services.retrieval.searchByMeaning(query, from: model.searchOrigin, keyword: found)) ?? found
        guard !Task.isCancelled, fused != found else { return }
        show(fused)
    }

    private func show(_ found: [SearchHit]) {
        hits = found
        hasSearched = true
        if let selection, !found.contains(where: { $0.item == selection }) {
            self.selection = nil
        }
    }

    /// "Physics › Week 1" for the folder Physics/Week 1.
    private static func folderName(_ path: ItemPath) -> String {
        path.description.split(separator: "/").joined(separator: " › ")
    }

    private func open(_ item: SearchHit.Item) {
        guard let hit = hits.first(where: { $0.item == item }) else { return }
        model.open(hit)
    }
}

/// A capsule that opens a menu of choices; amber-tinted while a choice narrows the search.
private struct FilterMenu<Choices: View>: View {
    let title: Text
    let isActive: Bool
    @ViewBuilder var choices: Choices

    var body: some View {
        Menu {
            choices
        } label: {
            title
                .font(Typography.footnote)
                .foregroundStyle(isActive ? Color.accentText : Color.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(isActive ? Color.accentSoft : Color.controlFill, in: Capsule())
    }
}

/// One result: the title, a snippet with the matched words marked, and where and when.
private struct SearchResultRow: View {
    let hit: SearchHit
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: HitDisplay.symbol(for: hit))
                .font(.system(size: 13))
                .foregroundStyle(Color.textSecondary)
                .frame(width: 18)
                .accessibilityLabel(Text(verbatim: HitDisplay.kindName(for: hit)))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: hit.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                if !hit.snippet.text.isEmpty {
                    Text(marked(hit.snippet))
                        .font(Typography.secondary)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(2)
                }
                HitPlaceLabel(hit: hit)
            }
            Spacer(minLength: 8)
            Text(verbatim: DateText.short(hit.modified, now: model.timeSource.now))
                .font(Typography.footnote)
                .monospacedDigit()
                .foregroundStyle(Color.textTertiary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(verbatim: HitDisplay.openingHint(for: hit)))
    }

    /// The snippet with what matched in the primary text color on an amber wash.
    private func marked(_ snippet: MarkedText) -> AttributedString {
        var result = AttributedString(snippet.text)
        for mark in snippet.marks {
            guard let range = Range(mark, in: snippet.text),
                let lower = AttributedString.Index(range.lowerBound, within: result),
                let upper = AttributedString.Index(range.upperBound, within: result)
            else { continue }
            result[lower..<upper].backgroundColor = Color.accentSoft
            result[lower..<upper].foregroundColor = Color.textPrimary
        }
        return result
    }
}
