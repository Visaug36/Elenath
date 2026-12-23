# Release checklist

Before every release: the review in section R, then this pass on a real Mac for a release that people will
rely on (0.1.0 and later). CI can't check the Mac part. Test both **Night** and **Dawn**.

This list grows with the app: each phase adds its own section.

## R. The review, before every release

Since 0.1.1, every release is reviewed for errors and security problems first, by an independent reviewer
(a separate agent or person that didn't write the code), across the whole app and repository, not only what
changed. Every finding is fixed with a test that fails without the fix, or written down in CLAUDE.md's log
with the reason it stays. Cover at least:

- [ ] **Files.** Nothing is read or written outside the library and Elenath's own container: symbolic links,
      named pipes and odd names in imported folders and in the library, path tricks in titles, links and
      chat exports, Recovery and Inbox copies, `.space` and `.elenath` folders that are links.
- [ ] **Untrusted input.** Malformed, huge and hostile Markdown, front matter, chat exports, Word, RTF,
      web pages, PDFs, pictures, library.json and space.json: nothing crashes, hangs or eats memory. Time
      that grows faster than the input counts as a hang (`HostileInputTests.expectLinear`).
- [ ] **Links and files in notes.** ⌘-click opens web and mail links at once and asks about anything else;
      files that could run as a program are asked about (`OpenPolicy`).
- [ ] **SQLite.** Every value is bound, search text can't break a full-text query, a damaged database is
      replaced.
- [ ] **Privacy.** Logs, the diagnostics report and crash output never contain note text, titles, file names
      or paths (`scripts/check-rules.sh` rule 5 catches the obvious ones; read the rest).
- [ ] **Sealing.** Try to break it: every `Retrieval` query from every workplace, the editor's rescue and
      Recovery paths, imports, and anything new in this release (`SealingLeakTests`). From 0.2 the calendar
      is the one exception: a sealed event's title, time, location, file count and Open Files show
      everywhere, and nothing else of it does (`CalendarReach`, the calendar's leak tests): check every
      surface that shows events, notifications and the menu bar included.
- [ ] **Bring In.** "Bring in my Ithil calendar" never writes inside the Ithil folder, copies and never moves,
      follows no links out of it, and brings nothing in twice.
- [ ] **The repository.** No personal data added to the history. Workflows have the least permissions they
      need, actions pinned to commits, and nothing a pull request from a fork could use to push, release or
      read secrets (`scripts/check-rules.sh` rule 6).
- [ ] **The crash check** ("Crash check" in CI's job) passes: the `-demo` app walks through its screens and
      actions, hostile imports included, without crashing, hanging or reporting an error.

## 0. Before you start

- [ ] `main` is green in CI: the project's rules, lint, tests, the String Catalog check, an arm64 Release
      archive, zero warnings and the crash check.
- [ ] `MARKETING_VERSION` in the Xcode project is the version to release.
- [ ] `CHANGELOG.md` has a `## [X.Y.Z] - YYYY-MM-DD` section for it.

## 1. First launch

- [ ] Download `Elenath-X.Y.Z.zip` (not "Source code") from the release page, unzip it and move Elenath to
      Applications.
- [ ] macOS says it can't verify the developer. System Settings → Privacy & Security → Open Anyway opens it.
- [ ] The window looks right in Night and Dawn, and Settings → General switches between them.
- [ ] Help → Check for Updates… and Report an Issue… open the GitHub pages in the browser.

## 2. Accessibility and looks

- [ ] VoiceOver reads every control.
- [ ] Full keyboard access (System Settings → Keyboard → Keyboard navigation): everything is reachable.
- [ ] Reduce Motion and Increase Contrast are respected.

## 3. Notes (from 0.1)

- [ ] First launch: onboarding, choosing a folder (an empty one, and one that already holds Markdown files),
      and the first spaces.
- [ ] Quit and open again: the library opens by itself, quickly.
- [ ] ⌥Space in another app opens Quick Capture (⌥⇧Space before 0.2); ↩ saves to the Inbox, ⌘↩ saves and
      opens, "uni: …" files it in Uni, esc closes. Changing the shortcut in Settings works.
- [ ] Typing in a long note doesn't stutter. Headings, lists, quotes, code, tables, task boxes, links and tags
      are styled as you type; ⌘-click follows a link; `[[` completes titles; ticking a box changes the file.
- [ ] Dropping a picture or a PDF on a note copies it into `Attachments` and shows it under its line.
- [ ] A note edited in TextEdit while Elenath shows it updates in Elenath. Editing the same note in both before
      Elenath saves keeps both versions, with a banner.
- [ ] Renaming or moving a note rewrites the links to it; ⌘Z puts everything back. A note renamed in Finder
      keeps its links.
- [ ] Moving a note to the Trash, and ⌘Z.
- [ ] Import: a folder of Markdown files, a Word document, a PDF, and a WhatsApp chat export (unzipped first).
- [ ] A sealed space: its notes, tags and tasks never show up in search, Today or link completion from outside
      it, and other spaces' don't show up inside it.
- [ ] Settings → Files: Rebuild Index, and moving the library to another folder.

## 4. Safety (from 0.1.1)

- [ ] ⌘-click on a web or mail link opens it at once. A link to another app (`zotero://…`, `file://…`) asks
      first and names the app. A PDF or picture in `Attachments` opens in its app; an app, a script or a
      `.webloc` there asks first, and "Show in Finder" is the default.
- [ ] A note with dozens of large photos scrolls smoothly, and Elenath stays under 400 MB in Activity Monitor.
- [ ] A note over 2 MB opens as plain text and typing in it is smooth. A note over 16 MB isn't opened: a
      banner offers another app and Finder.
- [ ] Importing a saved web page (`.html`, `.webarchive`) brings in its text and loads nothing from the web.
- [ ] Importing an Obsidian vault: its `Attachments` folder arrives, and the pictures its notes embed show.
- [ ] A note of a sealed space deleted in Finder while it has unsaved edits: on closing, the edits are a
      conflict copy in that space, never in the Inbox.
- [ ] Move a note of your library to the Trash, then ⌘Z: it comes back. (CI's runner showed this for a
      library inside Elenath's own container; a library in Documents may behave differently in the sandbox.
      If Elenath says to use Finder's Put Back instead, that's the known fallback; report it.)
- [ ] Rename a note in its title field, move it with drag and drop, then ⌘Z twice: it goes back, then gets
      its old name back, one step at a time.

## 5. The calendar (from 0.2)

- [ ] Bring in your Ithil calendar (Settings › Calendar): the counts match, every event's files are in its
      folder under `Calendar` in the library, your Ithil folder is unchanged (compare it in Finder), and
      bringing it in again brings in nothing new. Then stop Ithil's alerts as the sheet says, and quit Ithil.
- [ ] With Ithil still running, ⌥Space: Elenath says the shortcut is taken instead of failing silently.
- [ ] Week, Day and Month; ⌘1, ⌘2, ⌘3 from anywhere; ⌘T; ⌘← and ⌘→; ⌘N in the calendar makes an event and a
      note elsewhere. Drag an event to move it and its edge to resize it; ⌘Z puts it back, one step at a time.
- [ ] An event with an alert: quit Elenath, and the notification still arrives ("Physics Lecture in 10 min",
      with the file count); Open Files in it opens the event's folder in Finder.
- [ ] Drop a large file (a gigabyte or two) on an event: the window stays responsive while it copies, and
      Quick Look and Show in Finder work on it. A file added to the event's folder in Finder shows up.
- [ ] Repeating events: change one, then "this and all future ones"; delete one occurrence. Events keep their
      time across a daylight-saving change, and an event in another time zone shows at the right local time.
- [ ] Quick Capture: "physics quiz thursday 10am" shows the event line; ⌥↩ adds it, ⌥⌘↩ adds and opens it, and
      ↩ still saves a note. A note that mentions a date stays a note.
- [ ] A sealed space's event (a Red Cross shift) shows on the calendar, Today, the menu bar and in its
      notification by title, time, location and file count; its notes, file names and linked notes show only
      inside Red Cross. "New Note for This Event" makes the note in the subject's home.
- [ ] The menu bar extra: today and the next event, Open Files, Capture, the Inbox count; turning it off in
      Settings.
- [ ] Settings › Subjects: deleting a subject homed in Red Cross that has events says why it can't be deleted
      yet; one without events, or homed in an open space, is deleted and its events stay. "red cross: debrief
      sat 9pm" in Quick Capture shows the Red Cross subject, and ⌥↩ makes the event there.

## 5a. Meaning and the text of files (from 0.3)

- [ ] Settings › Files › Run Diagnostics: "Search by meaning and the text of files" names a model for Latin
      (and for the other scripts you write in), and for both embedders the retrieval benchmark's lines:
      recall@1, recall@5 and MRR in its own ranking, as search shows it and by words alone, the strays per
      unrelated question, and a "Cost" line: the time for 1,000 passages and Elenath's memory while indexing and
      searching. On the macOS 27 runner the one in use put an answer in its own first five for 58% of the
      questions and showed one there for 34%, with 4.0 strays from everywhere and 0.1 inside the sealed space.
      Copy the report and send it: it chooses between the two on your Mac.
- [ ] Search for a word that is only inside a PDF you have (a lecture's slides): the PDF is found, with the
      page. Search for a word on a photo of a whiteboard or a screenshot: the picture is found.
- [ ] Search with words that aren't in a note but mean what it says ("why does a skater spin faster"): the
      note may come up, a moment after the results by words and below them, and unrelated notes don't flood
      the list. Click it: the note opens at the passage that matched.
- [ ] Under a note, Related shows notes and files about the same things, not ones it already links to; typing
      in the note doesn't make it flicker (it is asked again when meaning has been made, not at every save).
- [ ] A file you drop on an event of a subject homed in Uni is found by its text when searching from Uni;
      one dropped on a Red Cross shift is found only inside Red Cross. Move the subject's home into Red Cross:
      the file isn't found from Uni any more, at once.
- [ ] Settings › Files shows what the index is doing while it reads your files and finds meaning; Pause
      Indexing holds that back while search by words keeps finding what you type; Resume lets it go on. In Low
      Power Mode it says it is paused.
- [ ] With a large library, typing in search stays smooth and results come quickly, also with a very long note
      (a pasted transcript) in it; typing after "[[" in a note stays smooth.
- [ ] Quit right after typing: Elenath closes at once, and the last words are in the note.
- [ ] With your library in iCloud Drive and "Optimise Mac Storage" on, a PDF that is in iCloud only isn't
      downloaded by Elenath: it is read once you open it (or download it in Finder).
- [ ] VoiceOver: on an open note, VO-arrow reaches the title above the text and "Linked from" and Related below
      it; a search result says its kind ("Idea", "PDF").

## 6. Only a real Mac can tell

These are open questions from the brief. Version 0.1 has a diagnostics report (Settings → Files) that checks
them and can be copied.

- [ ] The on-device model answers from the sandboxed, ad-hoc-signed app.
- [ ] The embedding assets arrive without a network entitlement.
- [ ] The library folder is still remembered after updating to a new build.

## How a release is published

The **Release** workflow publishes by itself. On a push to `main` it reads the version from the Xcode
project; if `CHANGELOG.md` has a dated section for it and no release exists yet, it builds an arm64 Release,
zips it with `ditto`, adds the SHA-256, creates the tag `vX.Y.Z` on the commit it built, and publishes the
release with the changelog's notes.

- Versions below 1.0.0 are published as **prereleases**.
- **1.0.0 and later are never published automatically.** On GitHub: **Actions → Release → Run workflow**, type
  `publish` into the field, and run it on `main`.
- To publish nothing, leave the changelog section for the version undated ("Unreleased").

If the workflow can't create the tag, make the release by hand: **Releases → Draft a new release → Choose a
tag**, type `vX.Y.Z`, pick **Create new tag on publish** with `main` as the target, and publish (the title and
notes can stay empty). The workflow then builds that tag and adds the zip, the checksum and the notes.

## After publishing

- [ ] The release has `Elenath-X.Y.Z.zip` and `Elenath-X.Y.Z.zip.sha256`.
- [ ] `shasum -a 256 -c Elenath-X.Y.Z.zip.sha256` passes on the downloaded zip.
- [ ] The downloaded app shows version X.Y.Z in About Elenath.

## Signing

Releases are ad-hoc signed and not notarized, so each user allows the app once in Privacy & Security.
Notarization needs a paid Apple Developer Program membership; Ithil's release workflow shows how it would be
added.
