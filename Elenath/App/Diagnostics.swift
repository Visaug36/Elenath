import AppKit
import ElenathCore
import Foundation
import FoundationModels
import NaturalLanguage

/// The report for the checks only a real Mac can make (docs/ARCHITECTURE.md, "What CI can't check"):
/// whether the on-device model answers from the sandboxed, ad-hoc-signed app, whether the embedding
/// assets arrive without a network entitlement, and whether the folder's bookmark survived an update.
///
/// The report names no note, title or file: it can be copied and sent as it is.
enum Diagnostics {
    @MainActor
    static func run(model: AppModel) async -> String {
        var lines: [String] = []
        lines.append("Elenath diagnostics, \(Date.now.formatted(.iso8601))")
        lines.append("")
        lines.append("Elenath: \(SavedFolder.currentVersion)\(model.isDemo ? " (demo)" : "")")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Mac: \(sysctlString("hw.model") ?? "?"), \(sysctlString("machdep.cpu.brand_string") ?? "?")")
        lines.append("Memory: \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB")
        let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
        lines.append("App Sandbox: \(sandboxed ? "on" : "off")")
        lines.append("")
        lines.append("Library")
        lines.append("  Folder bookmark: \(model.bookmarkStatus)")
        lines.append("  State: \(stateName(model.state))\(model.isReadOnly ? ", read-only" : "")")
        lines.append("  Spaces: \(model.spaces.count), sealed: \(model.spaces.filter(\.isSealed).count)")
        if let services = model.services {
            let notes =
                (try? await services.retrieval.search(SearchQuery(text: "", limit: 100_000), from: .everywhere))?.count
            lines.append("  Notes indexed (spaces that mix): \(notes.map(String.init) ?? "?")")
            lines.append("  Inbox items: \((try? await services.retrieval.inboxCount()) ?? 0)")
        }
        lines.append(
            "  SQLite: \(IndexDiagnostics.sqliteVersion), full-text search: \(IndexDiagnostics.hasFullTextSearch ? "yes" : "no")"
        )
        lines.append("")
        lines += await languageModelReport()
        lines.append("")
        lines += await embeddingReport()
        lines.append("")
        lines += await meaningReport(model: model)
        return lines.joined(separator: "\n")
    }

    // MARK: - The on-device model

    @MainActor
    private static func languageModelReport() async -> [String] {
        var lines = ["Apple Intelligence (the on-device model Nano bot will use)"]
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            lines.append("  Availability: available")
        case .unavailable(let reason):
            lines.append("  Availability: unavailable, \(describe(reason))")
            return lines
        }
        lines.append("  Context size: \(model.contextSize) tokens")
        lines.append("  Supports English: \(model.supportsLocale(Locale(identifier: "en_US")) ? "yes" : "no")")
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let session = LanguageModelSession()
            let response = try await session.respond(to: "Answer with the single word OK.")
            let answer = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("  Test answer: \"\(answer.prefix(40))\" in \(format(clock.now - start))")
        } catch {
            lines.append("  Test answer: failed after \(format(clock.now - start)): \(describe(error))")
        }
        return lines
    }

    private static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible: "this Mac can't run Apple Intelligence"
        case .appleIntelligenceNotEnabled: "Apple Intelligence is turned off in System Settings"
        case .modelNotReady: "the model is still downloading"
        @unknown default: "\(reason)"
        }
    }

    // MARK: - Embeddings

    private static func embeddingReport() async -> [String] {
        var lines = ["The English embedding model"]
        guard let embedding = NLContextualEmbedding(language: .english) else {
            lines.append("  English: no model on this Mac")
            return lines
        }
        lines.append(
            "  Model: \(embedding.modelIdentifier), revision \(embedding.revision), \(embedding.dimension) dimensions")
        lines.append("  Assets on this Mac: \(embedding.hasAvailableAssets ? "yes" : "no")")
        if !embedding.hasAvailableAssets {
            do {
                let result = try await embedding.requestAssets()
                switch result {
                case .available: lines.append("  Requesting assets: they arrived")
                case .notAvailable: lines.append("  Requesting assets: not available")
                case .error: lines.append("  Requesting assets: an error")
                @unknown default: lines.append("  Requesting assets: \(result.rawValue)")
                }
            } catch {
                lines.append("  Requesting assets failed: \(describe(error))")
            }
        }
        let clock = ContinuousClock()
        let start = clock.now
        do {
            try embedding.load()
            let result = try embedding.embeddingResult(
                for: "Rotational motion and the moment of inertia.", language: .english)
            lines.append("  Test sentence: \(result.sequenceLength) tokens embedded in \(format(clock.now - start))")
            embedding.unload()
        } catch {
            lines.append("  Test sentence failed: \(describe(error))")
        }
        return lines
    }

    // MARK: - Meaning and files' text

    /// The models search by meaning can use here, what reading files still has to do, and the retrieval
    /// benchmark for each embedder: the demo library's questions asked on this Mac's models, in a copy made in a
    /// temporary folder for it. Which embedder finds more is what chooses between them. Names no note or file of
    /// the library, and no path.
    @MainActor
    private static func meaningReport(model: AppModel) async -> [String] {
        var lines = ["Search by meaning and the text of files"]
        if let services = model.services {
            let backlog = await services.indexer.backlog()
            lines.append(
                "  Files: \(backlog.filesRead) read, \(backlog.filesWaiting) waiting, \(backlog.filesUnreadable) unreadable"
            )
            lines.append(
                "  Passages waiting for meaning: \(backlog.passagesWaiting), for a model not on this Mac yet: \(backlog.passagesWithoutModel)"
            )
            lines.append("  Indexing paused: \(model.isIndexingPaused ? "yes" : "no")")
        }
        for candidate in MeaningEmbedders.candidates() {
            lines.append("  Embedder \(candidate.name)\(candidate.isInUse ? " (in use)" : ""):")
            let models = await candidate.embedder.models().sorted { $0.script < $1.script }
            if models.isEmpty {
                lines.append("    Models: none on this Mac yet")
                continue
            }
            for embedding in models {
                lines.append("    \(embedding.script): \(embedding.stamp.key), \(embedding.dimension) dimensions")
            }
            lines += await benchmark(candidate.embedder)
        }
        return lines
    }

    /// The retrieval benchmark's lines for one embedder.
    private static func benchmark(_ embedder: any Embedder) async -> [String] {
        let folder = FileManager.default.temporaryDirectory.appending(
            component: "Elenath-benchmark-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let score = try await RetrievalBenchmark.run(
                embedder: embedder, extractor: SystemTextExtractor(), in: folder)
            var lines = [
                "    Retrieval benchmark: \(score.found) of \(score.asked) in the top \(RetrievalBenchmark.topCount), in \(format(clock.now - start))",
                "    Found by meaning alone: \(score.shown) for the questions; for unrelated ones \(score.noise) from everywhere and \(score.smallNoise) from small spaces (should be none)",
            ]
            for question in score.missed {
                lines.append("      Missed: \(question)")
            }
            return lines
        } catch {
            return ["    Retrieval benchmark failed: \(describe(error))"]
        }
    }

    // MARK: - Helpers

    /// An error by its type, case and code only (`ErrorSummary`): never a message that could name a path.
    private static func describe(_ error: any Error) -> String {
        ErrorSummary.describe(error)
    }

    /// The state without the folder's path, which would name the Mac's user.
    private static func stateName(_ state: LibraryState) -> String {
        switch state {
        case .needsFolder: "no folder chosen"
        case .loading: "opening"
        case .ready: "open"
        case .folderMissing: "the folder is missing"
        case .noLibrary: "the folder holds no library"
        case .unreadable: "the library's settings couldn't be read"
        }
    }

    private static func format(_ duration: Duration) -> String {
        let milliseconds = Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        return "\(Int(milliseconds.rounded())) ms"
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
