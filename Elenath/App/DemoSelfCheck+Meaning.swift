import ElenathCore
import Foundation

/// The crash check's steps for 0.3, with the runner's real PDFKit, Vision and embedder: files' text is read and
/// found, an event file only where its home space may be read, related notes stay on their side of the seal,
/// and pausing holds back the background passes.
extension DemoSelfCheck {
    func readFilesAndFindMeaning() async throws {
        guard let services = model.services, let uni = model.spaces.first(where: { $0.name == "Uni" }),
            let redCross = model.spaces.first(where: { $0.name == "Red Cross" })
        else { throw Failure(description: "the demo's spaces are missing") }
        try await waitForBackground("the files to be read") { $0.filesWaiting == 0 }
        let retrieval = services.retrieval
        func hits(_ text: String, from workplace: Workplace) async throws -> [SearchHit] {
            try await retrieval.search(SearchQuery(text: text, limit: 50), from: workplace)
        }
        func isEventFile(_ hit: SearchHit) -> Bool {
            if case .eventFile = hit.item { true } else { false }
        }

        // A PDF beside the notes, by the words of its second page.
        let sheet = SearchHit.Item.file(.space(uni.id), ItemPath("Physics/Formula sheet.pdf")!)
        guard let hoop = try await hits("hoop", from: .everywhere).first(where: { $0.item == sheet }), hoop.page == 2
        else { throw Failure(description: "the formula sheet's second page wasn't found by its text") }
        // A photo in a lecture's attachments, read by Vision.
        let photo = SearchHit.Item.file(.space(uni.id), ItemPath("Physics/Attachments/Whiteboard - torque.png")!)
        var foundPhoto = false
        for word in ["wrench", "handle", "force"] where !foundPhoto {
            foundPhoto = try await hits(word, from: .everywhere).contains { $0.item == photo }
        }
        guard foundPhoto else { throw Failure(description: "the whiteboard photo's text wasn't recognized") }
        // An event file in its home space's index: the lecture's slides, by their text.
        guard try await hits("inertia", from: .space(uni.id)).contains(where: isEventFile) else {
            throw Failure(description: "the lecture's slides weren't found by their text")
        }
        // The shift's rota is homed in the sealed space: found inside it, by its text and its name, and nowhere else.
        guard try await hits("harbour", from: .space(redCross.id)).contains(where: isEventFile) else {
            throw Failure(description: "the sealed shift's file wasn't found inside its space")
        }
        // ("rota" also starts "rotation", the lecture's slides, which are found everywhere, rightly.)
        for workplace: Workplace in [.everywhere, .space(uni.id), .inbox] {
            for word in ["harbour", "rota", "shift"] {
                let leaked = try await hits(word, from: workplace).contains {
                    Self.container(of: $0.item) == .space(redCross.id) || $0.title == "Shift rota.pdf"
                }
                if leaked {
                    throw Failure(description: "the sealed shift's file was found from \(workplace) by \"\(word)\"")
                }
            }
        }

        // Meaning, when this Mac has an embedding model. macOS may deliver it after launch: the app looks again
        // until it does (`retryForModelIfWaiting`), and every passage gets its meaning then.
        let lecture = NoteRef(container: .space(uni.id), path: ItemPath("Physics/Lecture 7 notes.md")!)
        if try await !waitForEmbeddingModel() {
            say("SELF-CHECK note: no embedding model on this Mac; search by meaning and related notes are off")
        } else {
            try await waitForBackground("the passages to get their meaning") {
                $0.passagesWaiting == 0 && $0.passagesWithoutModel == 0
            }
            let related = try await retrieval.related(to: lecture, from: .space(uni.id), limit: 5)
            for hit in related where Self.container(of: hit.item) == .space(redCross.id) {
                throw Failure(description: "a note related to a lecture came from the sealed space")
            }
            say("SELF-CHECK note: related to Lecture 7: \(related.map(\.title))")
            let fused = try await retrieval.searchByMeaning(
                SearchQuery(text: "why a spinning skater speeds up", limit: 10), from: .everywhere)
            say("SELF-CHECK note: by meaning, a spinning skater: \(fused.prefix(3).map(\.title))")
        }
        // The note shows its Related section; search shows both passes.
        model.open(lecture)
        try await settle(seconds: 1)
        model.searchText = "inertia"
        try await settle(seconds: 1)
        model.searchText = ""
        try await settle()

        // Pausing holds back the background passes; resuming lets them go on.
        model.setIndexingPaused(true)
        try await waitForIndexer("pause") { $0.isPaused }
        model.setIndexingPaused(false)
        try await waitForIndexer("resume") { !$0.isPaused }

        // The app's own memory after reading the files and making the vectors: the quality bar is 400 MB.
        if let footprint = DemoSelfCheck.memoryFootprint() {
            let megabytes = footprint / 1_048_576
            say("SELF-CHECK note: memory after reading files and finding meaning: \(megabytes) MB")
            try check(megabytes < 400, "Elenath uses \(megabytes) MB, more than the quality bar's 400 MB")
        }

        // The diagnostics report, the retrieval benchmark included, runs on the demo and names no note: its part
        // about meaning goes into the log.
        let report = await Diagnostics.run(model: model)
        var aboutMeaning = false
        for line in report.split(separator: "\n") {
            aboutMeaning = aboutMeaning || line.hasPrefix("Search by meaning")
            if aboutMeaning {
                say("SELF-CHECK note: \(line)")
            }
        }
        try await sweepRelevance()
    }

    /// How each embedder does on the retrieval benchmark with each way of comparing, on this runner: recall and MRR
    /// in its own ranking, as search shows it and by words alone, and the strays (docs/ARCHITECTURE.md, "Measuring
    /// search by meaning"). What chooses the embedder `startMeaning` uses and `Retrieval.defaultSettings`.
    private func sweepRelevance() async throws {
        // The default and its neighbours, to see whether a new model moves the balance; and the plain closeness
        // the default replaced, as the baseline.
        let rules = [
            Retrieval.defaultSettings,
            Retrieval.MeaningSettings(relevance: .standOut(1.5), isCentered: true, minimum: 0.35),
            Retrieval.MeaningSettings(relevance: .standOut(2.5), isCentered: true, minimum: 0.35),
            Retrieval.MeaningSettings(relevance: .standOut(2), isCentered: true, minimum: 0.25),
            Retrieval.MeaningSettings(relevance: .aboveBackground(0.05)),
        ]
        let embedders: [(name: String, embedder: any Embedder)] = [
            ("contextual", ContextualEmbedder()), ("sentence", SentenceEmbedder()),
        ]
        for (name, embedder) in embedders {
            guard await !embedder.models().isEmpty else {
                say("SELF-CHECK note: \(name): no model on this Mac")
                continue
            }
            let folder = FileManager.default.temporaryDirectory.appending(
                component: "Elenath-sweep-\(UUID().uuidString)", directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: folder) }
            let reports = try await RetrievalBenchmark.sweep(
                settings: rules, embedder: embedder, extractor: SystemTextExtractor(), in: folder)
            for report in reports {
                say("SELF-CHECK note: \(name), \(report.settings):")
                for line in report.lines(indent: "  ") {
                    say("SELF-CHECK note: \(line)")
                }
            }
            // The embedder in use is the score to beat: what its own ranking misses is logged, and search with the
            // defaults must still find a share of the answers and show few strays. Loose until the new benchmark's
            // first run on the runner sets the bar.
            if let chosen = reports.first(where: { $0.settings == Retrieval.defaultSettings }),
                ObjectIdentifier(type(of: embedder)) == ObjectIdentifier(type(of: MeaningEmbedders.inUse()))
            {
                for question in chosen.missed(at: 5) {
                    say("SELF-CHECK note: \(name) misses, \(question)")
                }
                let recall = chosen.shown.recall(at: 5)
                try check(
                    recall >= 0.15, "search by meaning found \(recall) of the questions' answers in the first five")
                let strays = chosen.shown.straysPerUnrelatedQuestion
                try check(strays <= 3, "search by meaning showed \(strays) results per unrelated question")
            }
        }
    }

    /// The app's own memory, as Activity Monitor's Memory column shows it (the physical footprint); nil if it
    /// can't be read.
    static func memoryFootprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let task = task_self_trap()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(task, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.phys_footprint : nil
    }

    private static func container(of item: SearchHit.Item) -> Container {
        switch item {
        case .note(let note): note.container
        case .file(let container, _): container
        case .eventFile(let container, _, _): container
        }
    }

    /// Whether the embedder has a model, waiting up to two minutes for macOS to deliver one.
    private func waitForEmbeddingModel() async throws -> Bool {
        guard let services = model.services else { return false }
        let deadline = ContinuousClock.now + .seconds(120)
        while await services.indexer.embeddingScripts().isEmpty {
            guard ContinuousClock.now < deadline else { return false }
            try await Task.sleep(for: .seconds(1))
        }
        return true
    }

    /// Waits until the background pass has stopped and the backlog is as `done` says.
    private func waitForBackground(_ what: String, _ done: (IndexBacklog) -> Bool) async throws {
        guard let services = model.services else { return }
        let deadline = ContinuousClock.now + .seconds(180)
        while true {
            let backlog = await services.indexer.backlog()
            if done(backlog) && model.backgroundIndexing == nil {
                return
            }
            guard ContinuousClock.now < deadline else {
                throw Failure(description: "timed out waiting for \(what): \(backlog)")
            }
            try await Task.sleep(for: .milliseconds(250))
        }
    }

    private func waitForIndexer(_ what: String, _ condition: (IndexStatus) -> Bool) async throws {
        guard let services = model.services else { return }
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(await services.indexer.status()) {
            guard ContinuousClock.now < deadline else { throw Failure(description: "the index didn't \(what)") }
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}
