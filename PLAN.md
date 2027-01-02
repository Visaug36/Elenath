# The plan for 0.3.1

85 small chunks, approved by the user on 2026-12-23 (CLAUDE.md, decisions log). A ticked box is done, checked and pushed.
A new session starts at the first open box.

## How it works

- One number is one chunk and one commit, in this order, one at a time. A chunk that turns out bigger is cut again.
- One helper builds a chunk in a worktree of its own, and another helper checks it and runs the tests. The coordinator
  then tests it again on the work branch, ticks its box, commits and pushes. Only then does the next one start.
- No wide swarm of helpers: the user asked for small chunks that are saved as they go.
- Stop for the stops below, for a decision only the user can make, and when the usage limit runs out.
- `main` is not touched until the user says so.
- **here** means the chunk is tested on Linux. **Mac** means only CI's macOS runner can check it.

The line under a chunk is a hint for the helper that builds it. Line numbers are those of commit `b0a00b8`. The notes it
names are the explorers' files of 2026-12-23. They aren't in the repo: the user has them as
`elenath-notes-2026-12-23.zip`, so ask for it when they are needed and gone.

The job of a coming chunk is worked out in `plan/`, one file per chunk (`plan/03.md`): the fault, what must hold, the
tests. It wins over the hint, and it is deleted by the commit that finishes the chunk. Chunks without a file get theirs
when it is nearly their turn.

### For the helper that builds a chunk

1. Work only in the worktree you were given, and only on what your chunk needs. Never commit, push or touch GitHub.
2. CLAUDE.md's rules hold. A contract goes into docs/ARCHITECTURE.md and a screen into docs/DESIGN.md before the code.
3. Start with a test that fails on today's code, and say in the report that you saw it fail.
4. Use an `ELENATH_SHADOW_DIR` of your own. Run `scripts/dev/core-test.sh` once, then `swift build --build-tests` and
   `swift test --skip-build --filter Name` in that folder, and the whole suite at the end.
   For the calendar's model and what it asks of the library, `scripts/dev/app-steps/run.sh` runs the app's own code here.
5. `scripts/check-rules.sh` and its self-test pass. A new query on `Retrieval` or `CalendarReach` needs its leak test.
6. New words on screen go into `Elenath/Localizable.xcstrings`. Names, titles, text and paths are never logged in public.
7. Leave CHANGELOG.md, CLAUDE.md and this file to the coordinator, and say which line they need.

### For the helper that checks it

Never the one that built it, and in a worktree of its own. Read the diff against the chunk's line, run the whole suite,
take the fix out and see the new test fail, then put it back. Look for lost text, broken sealing, private data in logs and
work on the main thread. Report findings with file and line, and change nothing.

## 1. Nothing gets lost

Faults in 0.3.0 today. Most need something to go wrong first, such as a file that can't be read for a moment.

- [x] **1.** This plan is saved in the repo, so any new session can carry on from it. (here)
  - Coordinator, docs only: `HANDOFF.md`, `CLAUDE.md` (status). No absolute paths, nothing personal.
- [x] **2.** A settings or calendar file that can't be read for a moment is left alone. No older copy takes its place. (here)
- [x] **2a.** A space brought back from a backup is sealed on disk at once, and a space that can't be read never takes another's identity. (here)
- [x] **2b.** Nothing is saved over a settings or calendar file that changed while it couldn't be read, and an older backup never takes the place of a newer copy. (here)
- [x] **2e.** The same when a space was renamed in between. A new space that can't be added to the library leaves nothing behind. (here)
- [x] **2h.** A new space that can't be finished never shows up, so one you wanted sealed can't turn up open. (here)
- [x] **2i.** Two changes to your library at the same moment are both kept. (here, Mac)
- [x] **2d.** When your calendar or a settings file changed outside Elenath, you see it as it is now, and Elenath tells you to make your change again. (Mac)
- [x] **2j.** Saving a subject's home changes only that home, so two Macs changing homes don't undo each other. (here)
  - An older fault, found by the check of 2d. The app uses it since 2k.
- [x] **2k.** A subject's home that couldn't be saved stays, and Try Again saves it. (Mac)
- [x] **2f.** A change to your calendar that couldn't be saved is never replaced without a word. (here, Mac)
- [x] **2l.** The calendar reads its file again by itself when it couldn't at first. (Mac)
- [x] **2q.** No change of yours goes over a settings or calendar file that changed without Elenath having read it. (here, Mac)
- [x] **2n.** A calendar that couldn't be opened opens by itself as soon as it can. Until now you had to quit Elenath and open it again. (Mac)
- [x] **2g.** A space you seal is sealed in the calendar at once, and saving a space's settings never does nothing without a word. (here, Mac)
- [x] **2m.** What goes wrong while a message is open gets a message of its own. (Mac)
- [x] **2p.** The same for the calendar's messages. (Mac)
- [x] **2s.** When the calendar's file and all its copies are lost while Elenath is open, the calendar on your screen is always saved again. (here, Mac)
  - Older, found while building 2p.
- [x] **2o.** A copy of a space that you made in Finder never takes the original's place. (here)
  - It was part of 2c.
- [ ] **2c.** Elenath recognizes a space's folder even after you renamed it in Finder, also when its settings are damaged. (here)
  - Found while building 2a. The job: `plan/02c.md`. Before chunk 3, which changes the same record.
- [ ] **3.** If the library folder can't be read for a moment, Elenath says so and forgets no space. (here, Mac)
  - `ElenathCore/Storage/LibraryCatalog.swift` (491, 656-678) throws; `ElenathCoreTests/Storage/LibraryCatalogTests.swift`; `Elenath/App/AppModel.swift` apply (573-579) removes no index. Notes: links-rename 6.2, icloud-storage 6 step 2, app-core A4b.
- [ ] **4.** A sealed space that arrives without its settings stays closed until you decide. (here)
  - `ElenathCore/Storage/LibraryCatalog.swift` loadSpace (521-574), its tests, `ElenathCoreTests/Index/SealingLeakTests.swift`, `docs/FORMAT.md`. Sealed and pending while a known space is missing or library.json lists an id no folder has; an ordinary new folder on this Mac stays open. The iCloud rule comes with the iCloud part. Notes: links-rename 6.3, icloud-storage 3.5, app-core A4c.
- [ ] **4a.** A space that was sealed never comes back open from an old copy of its settings. (here)
  - Found by the checks of 2a and 2e. The job: `plan/04a.md`.
- [ ] **4b.** A sealed space that you copy in Finder while Elenath is open is never shown open, not even for a moment. (here, Mac)
  - Older, found by the check of 2o. When Elenath looks before Finder has copied the hidden `.space` folder, the copy is a new folder without settings, so it becomes an open space and
    its notes are indexed (`LibraryCatalog.loadSpace`). It can be held, as in chunk 4, until nothing has changed in it for some seconds. First a probe on CI: in which order, and with
    which dates, does Finder copy a folder? An item that isn't finished is said to have a creation date of 24 January 1984.
- [ ] **5.** A second calendar folder, such as iCloud's "Calendar 2", never becomes an open space. (here)
  - `ElenathCore/Storage/LibraryCatalog.swift`: a top-level folder holding `.ithil` is never adopted as a space; its tests, `ElenathCoreTests/Index/SealingLeakTests.swift`, `docs/FORMAT.md`. Notes: calendar 3.8.
- [ ] **6.** A missing calendar file never becomes an empty calendar by itself. Elenath asks first. (here, Mac)
  - `ElenathCore/Calendar/Library/CalendarStore.swift` (129-137) and its tests, `Elenath/Calendar/Model/CalendarModel.swift`, `Elenath/Localizable.xcstrings`. A brand-new library still gets its calendar. Notes: calendar 3.2.
- [ ] **7.** A note can't be typed in before it has loaded, so nothing you type is thrown away. (Mac)
  - `Elenath/App/EditorSession.swift` (65-66, 137-144), `Elenath/Views/Editor/EditorCoordinator.swift` (49, 170, 214-244), a step in `Elenath/App/DemoSelfCheck.swift`. The place a search result opens at is kept until the note is shown. Notes: app-core 7.1 and 7.11, notes-import L1.
- [ ] **8.** A note that can't be read says so, with Try Again, instead of looking empty. (Mac)
  - `Elenath/App/EditorSession.swift` (131-134, 462-473), `Elenath/Views/Editor/NoteEditorView.swift`, `Elenath/Localizable.xcstrings`, `docs/DESIGN.md` (banners). Notes: notes-import L3 and L7, app-core 7.9.
- [ ] **9.** Elenath only says "kept in Recovery" when it is true, and keeps one copy per note, not one every five seconds. (here, Mac)
  - `Elenath/App/EditorSession.swift` (355-385, 412-416), RecoveryFolder in ElenathCore with its tests, `Elenath/Localizable.xcstrings`. It returns whether it worked; one copy per open note, replaced, withdrawn after a good save. Notes: app-core 7.2, 7.4, 7.18.
- [ ] **10.** Quitting while a save is stuck leaves a recovery copy. (Mac)
  - `Elenath/App/AppDelegate.swift`, `Elenath/App/AppModel.swift` (413-427), `Elenath/App/EditorSession.swift`. After the chunk before it. Notes: notes-import L2, app-core 7.3.
- [ ] **11.** A calendar change whose save failed survives quitting. (here, Mac)
  - `ElenathCore/Storage/DocumentStore.swift` (232-258) and its tests, `Elenath/Calendar/Model/CalendarModel.swift` (625-708). Notes: app-core 7.12, A3d. The job: `plan/11.md`.
- [ ] **12.** Tags changed while a note is being saved stay changed. (here, Mac)
  - `Elenath/App/EditorSession.swift` (147-163, 297-345). Also the fresh id kept after a failed save, and one write at a time. Trap: a plain while-let on `saving` can spin (app-core 7.14). Notes: notes-import L4 and L10, app-core 7.8.
- [ ] **13.** Edits rescued from a deleted note keep their tags, goals and event. (here, Mac)
  - `ElenathCore/Notes/NoteStore.swift` (create from a whole NoteText, with a fresh id), its tests, `Elenath/App/EditorSession.swift` (390-416). Notes: notes-import L5.
- [ ] **14.** A note that can't be read for a moment stays in search. (here)
  - `ElenathCore/Index/Indexer.swift` performUpdate (773-813), `ElenathCoreTests/Index/IndexTests.swift`. Notes: index 7.2 step 1.
- [ ] **15.** An event folder that can't be read for a moment keeps its files in search. (here)
  - `ElenathCore/Index/Indexer.swift` (410-512), `ElenathCore/Calendar/Files/EventFolders.swift` (571, 601), tests. A document package counts as one file. Notes: index 7.2 step 4.
- [ ] **16.** One event can't take over another event's folder. (here)
  - `ElenathCore/Calendar/Files/EventFolderMarker.swift` (62-68), `ElenathCore/Calendar/Files/EventFolders.swift` (72-97), its tests. An unreadable or unknown marker is not "no marker". Notes: calendar 3.7.
- [ ] **17.** A script or an app among an event's files asks before it opens, as in notes. (Mac)
  - `Elenath/Calendar/Files/FilesController.swift` (243-247) through `ElenathCore/Notes/OpenPolicy.swift`, as `Elenath/App/AppModel+Opening.swift` does, `Elenath/Localizable.xcstrings`. Notes: calendar 12.1.
- [ ] **18.** After the library folder is moved and found again, changes made in Finder keep showing up. (Mac)
  - `Elenath/App/AppModel.swift` closeLibrary (646) sets changeTask to nil. Notes: app-core 7.10.

**Here I ask the user:** do they want these fixes as a small early release?

## 2. Quick wins

- [ ] **19.** The calendar's toolbar loses the extra back and forward arrows. (Mac)
  - `Elenath/Views/LibraryWindow.swift` (100-102), `docs/DESIGN.md` (188-191, 485, 565), screenshots. The shortcuts are menu commands and stay. Look at the gray toolbar on 27 too. Notes: views 1, calendar 6.
- [ ] **20.** Selected rows are easy to read in every list. (Mac)
  - SearchResultsView.swift (358-361), HitRows.swift (85-95), SidebarView.swift (322-325), NoteRows.swift, SpacesSettingsView.swift, `docs/DESIGN.md` (contrast). Notes: views 5, pieces 5 and 8.
- [ ] **21.** Amber only where the design allows it. (Mac)
  - NoteRows.swift (38), `Elenath/Views/Editor/NoteEditorView.swift` (39-45), LinkRepairBanner.swift (27-32), SpaceSheet.swift (75-81), OnboardingView.swift (152). Notes: views 5, piece 6.
- [ ] **22.** Search no longer flashes "Nothing by that name." before it has finished looking. (Mac)
  - SearchResultsView.swift (284-288), `Elenath/Localizable.xcstrings`, `docs/DESIGN.md`. Notes: views 5, piece 4.
- [ ] **23.** Small wording and VoiceOver fixes, such as "1 spaces". (Mac)
  - JumpPanel.swift, NoteHeaderView.swift, NoteRows.swift (40), OnboardingView.swift (261), the filter capsules in SearchResultsView.swift, `Elenath/Localizable.xcstrings`. Notes: views 5, piece 7.
  - The counts in the sheet that brings in an Ithil calendar (BringInIthilSheet.swift 315, 321 and 333): `String(localized:)` leaves `^[2 event](inflect: true)` as it is.
    `LibraryMessages.keptEdits` shows how it works. Found while building 2m.
- [ ] **24.** The link to a file you drop on a note always lands where you dropped it. (Mac)
  - `Elenath/Views/Editor/NoteTextView.swift` (438-449), EditorCoordinator. Notes: notes-import L6.
- [ ] **25.** Quick Capture never makes the same note twice. (Mac)
  - `Elenath/App/AppModel+Import.swift` (249-290). Notes: app-core 7.15.
- [ ] **26.** Out-of-date docs corrected. (here)
  - docs-backlog 3 lists every line; also `.gitignore` for exported models and weights.
- [ ] **27.** A release can only come from a commit whose tests passed. (here)
  - `.github/workflows/release.yml` (51-125), `docs/RELEASE_CHECKLIST.md`. Notes: ci-scripts 9, D.
- [ ] **28.** Gaps in the script that checks the project's rules are closed. (here)
  - `scripts/check-rules.sh` (81-127), `scripts/check-rules-test.sh`: a planted violation for each. Notes: ci-scripts 6 and 9, pieces 2 to 4.
- [ ] **29.** The automatic crash check can't skip its own limits. (here, Mac)
  - `scripts/selfcheck/run.sh` (26-39: real seconds), `Elenath/App/DemoSelfCheck+Meaning.swift` (115-118, 149: fail when the embedder in use has no report; find it by stamp). Notes: ci-scripts 9, pieces 5 and 6; index bug 12.

## 3. Better search by meaning

A first estimate on this machine: Apple's model puts the right note in its first five for 58% of the test questions. The four candidates reach 85% to 94%, and the two best are nearly equal. The Mac test machine has to confirm this.

- [ ] **30.** See which questions the two best models still miss, and check the half-size model files. The app doesn't change. (here)
  - All four are exported and bge's half-size file is checked (`d2714d6`). Left: the questions the two best still miss (candidates, next smallest step). Nothing in the app changes.
- [x] **31.** The app tells a model whether a text is a question or a passage. (here)
  - Done in `6ca0942`: `TextRole`.
- [ ] **32.** Questions and passages are each compared with their own average. (here)
  - `ElenathCore/Index/Retrieval.swift` (561-609): one mean per role, and a partial background is never kept. Notes: meaning 10 step 2.
- [ ] **33.** A model that can't work for a moment is asked again later, instead of giving up on a passage for good. (here, Mac)
  - Both Apple embedders, `ElenathCore/Index/Indexer.swift` (258-265): can't work now throws, nil means this text can't be read. Notes: index 7.2 step 5, meaning 9.2.
- [ ] **34.** The rule for choosing a model, written as code. (here)
  - RankingScore, `ElenathCore/Meaning/RetrievalBenchmark+Settings.swift`, their tests, `docs/ARCHITECTURE.md`. Notes: meaning 10 steps 5 and 6.
- [ ] **35.** Finer settings tried for every model. (here)
  - `ElenathCore/Meaning/RetrievalBenchmark.swift` (question vectors kept), `ElenathCore/Meaning/RetrievalBenchmark+Settings.swift` (8-17). Notes: meaning 10 steps 3 and 4, candidates (the wider sweep).
- [ ] **36.** A tiny test model shows whether Core AI, Apple's way of running models, works on the Mac test machine. (Mac)
  - coreai 13 tasks 1 to 3, risk 1 (flexible sizes on the CPU; the way out is fixed sizes); ci-scripts 4 (the draft workflow and the probe). Random weights, tens of KB.
- [ ] **37.** The same inside the real, locked-down app. (Mac)
  - coreai 13 task 4, risk 2 (sandbox, hardened runtime, ad-hoc signature).
- [x] **38.** Each model's own settings, written down and tested. (here)
  - Done in `6ca0942`: `SentenceModel`.
- [x] **39.** Texts turned into the model's input. (here)
  - Done in `6ca0942`: `SentenceBatches`.
- [ ] **40.** The part that runs a model, tested with a fake one. (here)
  - The contract is in `docs/ARCHITECTURE.md`, "The bundled model". Notes: meaning 10 step 11, coreai 13 task 5. Neither fault of meaning 9.1 and 9.2.
- [ ] **41.** The same part with a real model. (Mac)
  - meaning 10 step 12, coreai 1.3 (sketch) and sections 9 and 11 (a broken cache entry: delete it, try once more).
- [ ] **42.** bge-small measured. (Mac)
  - ci-scripts 4 and 9 (A, B), meaning 10 step 13. In Release, Apple's two included.
- [ ] **43.** MiniLM measured. (Mac)
  - The same workflow, one more row.
- [ ] **44.** arctic-embed-s measured. (Mac)
  - The same workflow, one more row.
- [ ] **45.** e5-small measured. (Mac)
  - The same workflow, one more row. Better without its prefixes in the estimate: measure both.
- [ ] **46.** The table for you.
  - `docs/ARCHITECTURE.md`, `CLAUDE.md` log. Nothing is switched.

**Stop: the user picks the model.** Parts 5 to 8 don't need it, so they go on meanwhile.

## 4. After your pick

- [ ] **47.** The model file goes in, with its license and a check that it is the right file. (Mac)
  - ci-scripts 5 and 9 E, coreai 13 task 9. Half-size weights: GitHub refuses a file over 100 MB. The user's OK on the pick comes first.
- [ ] **48.** The app uses it, and your index rebuilds itself once. (Mac)
  - index 7.2 steps 8 and 9 (stamp guard), app-core A7b and A7d.
- [ ] **49.** The model leaves memory a minute after its last use. (here, Mac)
  - index 7.2 step 7, app-core A7a, coreai 13 task 6.
- [ ] **50.** Search tuned for it. (Mac)
  - index 7.2 step 14; the crash check's floor.
- [ ] **51.** Related notes tuned on their own. (Mac)
  - index 7.2 step 14: Related's own settings, and Related in the benchmark.
- [ ] **52.** The About window, README and Settings say what is bundled. (Mac)
  - views 3 and piece 20.

## 5. Links and folders

- [ ] **53.** A new folder can't take over a renamed space's identity. (here)
  - links-rename 6.1 and 7 (i): start with a test, it was only read.
- [ ] **54.** Elenath notices a space renamed in Finder and remembers its old name. (here)
  - links-rename 7 (ii), app-core A8a; `docs/FORMAT.md` (folders.json).
- [ ] **55.** Links that use the old name are found. (here)
  - links-rename 7 (iii); a new Retrieval query needs its leak test (rule 4).
- [ ] **56.** A banner offers "Update Links". (Mac)
  - links-rename 6.9b, app-core A8b; a crash-check step.
- [ ] **57.** Moving or renaming a folder in Elenath updates every link that points into it. (here, Mac)
  - links-rename 6.5 and 6.6, notes-import N6. Also: undoing a rename and a seal made in one step leaves `[[Space/Title]]` links in other spaces on the new name (unseal before renaming back).
- [ ] **58.** Giving a note a title another note already has doesn't change where links lead. (here)
  - links-rename 6.7.
- [ ] **59.** Two copies of the same note can't be mixed up after a rename in Finder. (here)
  - notes-import 4 and N5: write the failing test for D1 first.
- [ ] **60.** A subject's home follows its folder when you rename or move it in Elenath. (here, Mac)
  - calendar 5 and step 11.

## 6. Fast search with many notes

- [ ] **61.** Rebuild Index can't leave old results in use. (here)
  - index 7.2 step 2.
- [ ] **62.** All the search data of a space in one block of memory. (here, Mac)
  - index 7.2 step 10: new files with their tests, nothing uses them yet.
- [ ] **63.** Search and Related use it. (here, Mac)
  - index 7.2 steps 3, 9 and 11.
- [ ] **64.** Only what changed is loaded again. (here)
  - index 7.2 step 12.
- [ ] **65.** Speed and sealing checked with 20,000 passages. (here, Mac)
  - index 7.2 step 13.

## 7. iCloud Drive as a safe home

**Before this part, ask the user whether they still want it:** on 2026-12-24 they said that Elenath is to be fully local.

- [ ] **66.** The rules for iCloud, written down first. (here)
  - icloud-storage 3.1 to 3.11 into `docs/ARCHITECTURE.md`, `docs/FORMAT.md`, `docs/DESIGN.md`.
- [ ] **67.** Elenath can tell "only in iCloud" from "missing" and "damaged". (here, Mac)
  - icloud-storage 6 steps 4, 5 and 7. One commit each.
- [ ] **68.** Settings, spaces and the calendar wait for iCloud instead of guessing. (here, Mac)
  - icloud-storage 6 steps 6, 8, 9 and 10; calendar 8 steps 3 and 4. One commit each.
  - A home that another Mac chose isn't noticed until the spaces are read again: `LibraryPathClassifier` leaves out what changes in
    `.elenath`, library.json too.
- [ ] **2r.** A calendar saved by a newer version of Elenath follows its file, and can be changed again as soon as this version may. (here, Mac)
  - It was part of 2n, and waits for this part, because it takes two Macs with different versions and one library to need it. The job:
    `plan/02r.md`.
- [ ] **69.** A screen that says Elenath is waiting for iCloud. (Mac)
  - icloud-storage 6 step 12, app-core A4e and A4f, views 5 piece 12.
- [ ] **70.** Notes that are only in iCloud are listed by title and downloaded when you open them. (here, Mac)
  - icloud-storage 6 step 13, notes-import N8 and N9, app-core A5a and A5b.
- [ ] **71.** The same for pictures, PDFs and event files. (Mac)
  - icloud-storage 6 step 14, notes-import N10, calendar 8 step 14.
- [ ] **72.** Indexing never downloads anything by itself. (here, Mac)
  - index 7.2 steps 15 to 19, 21 and 22.
- [ ] **73.** Settings shows how many notes are only in iCloud, with a Download button. (Mac)
  - index 7.2 step 20, app-core A6c.
- [ ] **74.** Saving never overwrites a newer version from another Mac. (here, Mac)
  - icloud-storage 6 steps 11, 16 and 17; calendar 8 step 5.
  - Known gaps: every save looks at the file first (2q), but a version that arrives between that look and the write is saved
    over. The disk can hang just there, and the library can be closed, opened again and saved meanwhile. And a library.json
    that another Mac wrote whole can lack an entry for a subject its calendar didn't have, which then counts as one without
    a home, never sealed. The same for a subject that comes from another Mac only after damaged homes were settled.
    And when the file is gone or damaged, `load()` writes a restored or an empty one, which goes over a version that arrives
    in just that moment.
- [ ] **75.** When iCloud has two versions of a file, both are kept and you are told. (here, Mac)
  - icloud-storage 6 step 18, calendar 8 steps 13 and 15, notes-import N16.
- [ ] **76.** Moving the library into iCloud checks everything first. (here, Mac)
  - icloud-storage 6 step 19, app-core A3c, A6a and A6b.
- [ ] **77.** Onboarding, Settings and the README explain the setup. (Mac)
  - icloud-storage 6 step 20, views 5 pieces 13, 16, 17 and 18.

**Stop: the user tries it on their Mac** with a small test library, not the real one. If something iCloud does can't
be made safe, the app and the README say so and recommend Time Machine instead.

## 8. The diagnostics report

- [ ] **78.** A scanned page that failed is not stored as "no text", and is tried again. (here, Mac)
  - diagnostics 10, R1 and R3.
- [ ] **79.** Scans that 0.3.0 read badly are read again. (here)
  - diagnostics 10, R2.
- [ ] **80.** Each part of the report has a time limit, and lines appear as they come. (Mac)
  - diagnostics 10, D1 and D2.
- [ ] **81.** It says whether folder access and notifications survived an update. (Mac)
  - diagnostics 10, D5 and D6.
- [ ] **82.** It says how scans are read on your Mac, and how long that takes. (Mac)
  - diagnostics 10, R4, D7 and D8.
- [ ] **83.** It covers iCloud and the new model. (Mac)
  - diagnostics 10, D3, D9 and D10.

## 9. The release

- [ ] **84.** An independent review of everything. Each finding gets its own small fix. (here, Mac)
  - docs-backlog 7, `docs/RELEASE_CHECKLIST.md`.
- [ ] **85.** Screenshots, changelog and version number. (Mac)
  - ci-scripts 7 and 9 F, docs-backlog 6.

**Stop: the user's OK,** then `main` and the 0.3.1 release.

## Choices the user agreed to with the plan

- In a library kept in iCloud Drive, a new folder made in Finder starts closed until the user says it is an ordinary space.
- Notes that are only in iCloud are never fetched on their own: they download when opened, or with the Download button.
- For iCloud, Elenath recommends "Keep Downloaded" on the library's folder. Turning Optimize Mac Storage off for everything
  is the alternative.
- A subject's home follows its folder when the user renames that folder.
- These small faults wait until after 0.3.1:
  - link completion can offer a title that leads to another note ("C# notes" when there is a note "C")
  - a note titled like a file ("Node.js") can't be followed from a link
  - undoing a space's rename can leave short links short
  - a space brought back from the Trash as "Uni 2" doesn't get its links repaired
  - an "Update Links" offer is forgotten when you quit
  - a note moved between spaces in Finder gets no such offer
  - one event that can't be read makes the whole calendar file unreadable (nothing is lost)

Found while building, and small enough to wait until after 0.3.1 too:

- a library file that is damaged while its safety copy can't be read for good (two faults at once) keeps the library closed.
  Elenath could offer its newest backup then (check of 2b).
- "Make your change again" is said without a change of yours, when every copy of the calendar's file had vanished and another
  version arrived before Elenath had saved the one on the screen again (check of 2l), or when a change was saved although
  the disk said that it wasn't (22 of 7,200 random orders, 2p).
- a message about the calendar that nobody has read yet is dropped when the library is moved at that moment (check of 2p).
