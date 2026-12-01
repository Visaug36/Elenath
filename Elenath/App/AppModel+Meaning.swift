import AppKit
import ElenathCore
import Foundation

/// Reading files and finding meaning in the background, the event files the index holds, and pausing both
/// (docs/ARCHITECTURE.md, "Meaning"; docs/DESIGN.md, Settings › Files).
///
/// - Keyword search works from the first moment and never waits for any of this.
/// - One background pass at a time: asked again while it runs, it runs once more afterwards.
/// - Pausing, by the user or Low Power Mode, holds back only reading files and making vectors: notes are
///   indexed as they are saved.
extension AppModel {
    /// Gives the index this Mac's text extractor and embedder, and follows Low Power Mode.
    func startMeaning(_ services: LibraryServices) async {
        await services.indexer.setTextExtractor(SystemTextExtractor())
        let embedder = MeaningEmbedders.inUse()
        await services.indexer.setEmbedder(embedder)
        await services.retrieval.setEmbedder(embedder)
        meaningScripts = (await embedder.models()).map(\.script).sorted()
        observePowerState()
        applyIndexingPause()
    }

    // MARK: - The background pass

    /// Reads the files that wait and makes the vectors that are missing, in the background.
    func scheduleBackgroundIndexing() {
        guard let services, state == .ready else { return }
        guard backgroundIndexing == nil else {
            backgroundIndexingAgain = true
            return
        }
        let session = librarySession
        // Below the windows: reading files and making vectors yield to what the user is doing.
        backgroundIndexing = Task(priority: .utility) {
            repeat {
                backgroundIndexingAgain = false
                let read = await services.indexer.readAllFiles()
                let made = await services.indexer.embedAll()
                guard session == librarySession, !Task.isCancelled else { return }
                await refreshBacklog()
                // Files read: their text is found now. Vectors made: Related may have more to say. The note
                // saved before this pass has already told the lists.
                if read > 0 {
                    contentChanged()
                }
                if read > 0 || made > 0 {
                    meaningRevision += 1
                }
            } while backgroundIndexingAgain && session == librarySession && !Task.isCancelled
            if session == librarySession {
                backgroundIndexing = nil
                retryForModelIfWaiting()
            }
        }
    }

    /// While passages wait for a model macOS hasn't delivered yet, looks again later: 30 seconds, then twice as
    /// long each time, at most every ten minutes. Once nothing waits for a model, the interval starts over.
    private func retryForModelIfWaiting() {
        guard indexBacklog.passagesWithoutModel > 0 else {
            modelRetryDelay = .seconds(30)
            return
        }
        guard modelRetry == nil else { return }
        let session = librarySession
        let delay = modelRetryDelay
        modelRetryDelay = min(delay * 2, .seconds(600))
        modelRetry = Task(priority: .utility) {
            try? await Task.sleep(for: delay)
            guard session == librarySession, !Task.isCancelled else { return }
            modelRetry = nil
            // Asked afresh: the model may be there now.
            meaningScripts = nil
            scheduleBackgroundIndexing()
        }
    }

    /// Counts what reading files and finding meaning still have to do, for Settings › Files.
    func refreshBacklog() async {
        guard let services else { return }
        indexBacklog = await services.indexer.backlog()
        if meaningScripts?.isEmpty ?? true {
            meaningScripts = (await services.indexer.embeddingScripts()).sorted()
        }
    }

    // MARK: - Pausing

    /// Pauses reading files and finding meaning, or lets them go on.
    func setIndexingPaused(_ paused: Bool) {
        isIndexingPausedByUser = paused
        applyIndexingPause()
    }

    /// Whether the background passes are held back now: by the user, or by Low Power Mode.
    var isIndexingPaused: Bool {
        isIndexingPausedByUser || isLowPowerMode
    }

    private func applyIndexingPause() {
        guard let services else { return }
        let paused = isIndexingPaused
        Task {
            if paused {
                await services.indexer.pause()
            } else {
                await services.indexer.resume()
            }
        }
    }

    private func observePowerState() {
        guard powerObserver == nil else { return }
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
                self.applyIndexingPause()
            }
        }
    }

    // MARK: - Event files

    /// Works out again which event files the index holds, and in which space, whenever the events, a subject's
    /// home or an event folder may have changed. At once, never after a pause: a file whose event moved into a
    /// sealed space leaves the open one first. The folders' files are listed again only when `contentsChanged`
    /// (a file came or went) or a folder's space changed: a drag in the week moves no file.
    func eventFoldersMayHaveChanged(contentsChanged: Bool = true) {
        guard services != nil, state == .ready else { return }
        eventFolderContentsChanged = eventFolderContentsChanged || contentsChanged
        guard eventFolderTask == nil else {
            eventFoldersAgain = true
            return
        }
        let session = librarySession
        eventFolderTask = Task(priority: .utility) {
            repeat {
                eventFoldersAgain = false
                let relisting = eventFolderContentsChanged
                eventFolderContentsChanged = false
                await updateEventFolders(relisting: relisting)
            } while eventFoldersAgain && session == librarySession && !Task.isCancelled
            guard session == librarySession else { return }
            eventFolderTask = nil
            scheduleBackgroundIndexing()
        }
    }

    /// Where each event's files may be found now, for `Retrieval` at every query: the space of its event's home.
    /// Nil while the calendar isn't open, and then no event file is found.
    func eventHomeSpaces() -> [UUID: SpaceID]? {
        guard calendar.state == .ready else { return nil }
        let reach = CalendarReach(workplace: .everywhere, spaces: spaces, settings: calendar.calendarSettings)
        return reach.eventHomeSpaces(in: calendar.library)
    }

    private func updateEventFolders(relisting: Bool) async {
        guard let services, calendar.state == .ready, let calendarFolder = calendar.rootURL,
            let folders = eventFolders?()
        else { return }
        let reach = CalendarReach(workplace: .everywhere, spaces: spaces, settings: calendar.calendarSettings)
        let document = calendar.library
        // The day folders' scans are kept and read again only where a day folder changed.
        let marked = relisting ? await folders.markedFolders() : await folders.knownFolders()
        await services.indexer.setEventFolders(
            reach.indexedHomes(of: marked, in: document, calendarFolder: calendarFolder), relisting: relisting)
    }

    // MARK: - Opening what was found

    /// Opens a search or related hit: a note in the editor (at its first match, or at its passage when it was
    /// found by meaning alone), a file in its app, a file of an event's folder in Finder.
    func open(_ hit: SearchHit) {
        switch hit.item {
        case .note(let note):
            if hit.matchedTerms.isEmpty, let range = hit.range {
                open(note, atPassage: range)
            } else {
                open(note, highlighting: hit.matchedTerms)
            }
        case .file(let container, let path):
            openFile(path, in: container)
        case .eventFile(_, _, let path):
            revealEventFile(path)
        }
    }

    /// The event a hit's event file belongs to, by its title and day, from the calendar: what the hit's place
    /// line shows. A title crosses every seal, and the hit itself came only from where its home may be read.
    func eventLabel(of link: EventLink) -> (title: String, day: String)? {
        guard let id = link.occurrenceID, let event = calendar.library.events.first(where: { $0.id == id.eventID })
        else { return nil }
        let day = id.date.start(in: calendar.timeZone).formatted(
            .dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return (event.title, day)
    }
}

/// The embedders search by meaning can use on this Mac (docs/ARCHITECTURE.md, "Meaning › Embedders").
enum MeaningEmbedders {
    /// What the index and search use.
    static func inUse() -> any Embedder {
        ContextualEmbedder()
    }

    /// Each embedder, for the diagnostics report: the one in use first.
    static func candidates() -> [(name: String, isInUse: Bool, embedder: any Embedder)] {
        [("contextual", true, ContextualEmbedder()), ("sentence", false, SentenceEmbedder())]
    }
}
