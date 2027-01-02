# Changelog

All notable changes to Elenath are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- **macOS 27 only.** Elenath is built and tested for macOS 27, and no longer opens on macOS 26.
- **Search by meaning is measured on a larger benchmark.** Settings › Files › Run Diagnostics asks 103 invented
  questions, easy, medium and hard, and 20 about nothing in the library, and reports how often the right note
  comes first or among the first five, and how many results the unrelated questions get. This is what will
  choose the model for search by meaning. It also reports what each model costs on your Mac: the time to read
  1,000 passages, and Elenath's memory while it indexes and while it searches.

### Fixed

- **A settings file or your calendar that can't be read for a moment is left alone.** Elenath used to take it for a
  damaged one and put an older copy in its place. Now it says that it couldn't read it, changes nothing, and reads it
  once it can. A space whose settings can't be read stays sealed meanwhile, and keeps its color, description and
  keywords when you decide.
- **Nothing is saved over a settings file or a calendar that changed outside Elenath** before Elenath has read it. Elenath
  looks at the file before every save, so a space sealed on another Mac stays sealed, also when you rename it here a moment
  later. Until macOS had reported such a change, or while the file couldn't be read, your next change used to go over it.
- **When your calendar or a settings file changed outside Elenath** and your change couldn't be saved over it, Elenath shows
  you what is there now and asks you to make your change again. It used to show a technical error, and the old state.
- **A change to your calendar that couldn't be saved is never replaced without a word.** It stays on your screen until it is
  saved. When your calendar was changed outside Elenath meanwhile, Elenath shows what is there now and asks you to make your
  change again. So it does with a change you make while Elenath is reading the new calendar: that one used to go over it.
- **When your calendar's file can't be read for a moment, Elenath reads it again by itself**, after a few seconds at first and
  every half minute later on. It used to show the old calendar until the file changed once more. A change of yours that couldn't
  be saved meanwhile is saved then. And a version from outside that arrives while your own change is being saved isn't missed.
- **A calendar that couldn't be opened opens by itself as soon as it can.** When its file couldn't be read for a moment as
  Elenath started, it stayed closed until you quit Elenath and opened it again. So it did when you had put a good file in a
  damaged one's place.
- **A settings folder that comes back as a whole is noticed**, from a backup for example, and so is a space called "Calendar"
  that is moved in while Elenath is open: Rename Space… works for it at once.
- **A space you seal is sealed in the calendar at once**, also while the library's own file can't be read for a moment. The
  sidebar and the calendar used to show it open until that file could be read again.
- **Done in a space's sheet never does nothing without a word.** When the space's settings could be read only after its sheet
  had opened, your change is made all the same. When the space is gone, Elenath says so.
- **A change that still waits when you open another library is never made in that one.**
- **What goes wrong while a message is open gets a message of its own**, once you have closed the first one. You never heard
  of it before: OK cleared both. When something can't be done for many notes, one message tells you why.
- **The calendar's messages wait their turn, too, and close by themselves when they are over.** When your calendar changed
  outside Elenath while "Elenath couldn't save your calendar" was open, nobody told you that your change was gone. Now that
  message closes, and the next one asks you to make your change again. It also closes when your change was saved after all.
- **Changes in Finder are noticed after you open another library.** When something had changed right before, Elenath noticed
  nothing any more until you quit it.
- **Moving the library waits until the calendar's file has been read**, so no empty calendar can stay behind in the old folder.
- **If the calendar's file and all its backups vanish while Elenath is open**, the calendar on your screen is saved again. An
  empty one used to stay in its place.
- **A copy of a sealed space, made in Finder, stays sealed when its settings are lost, and never takes the original's place.**
  They used to come back from the original's, which may be open by now, and the original's subjects could end up at the copy.
- **A new space that can't be finished never shows up.** Its folder used to stay when only its settings couldn't be saved, and
  it came back as a space that mixes, even when you had asked for a sealed one. Now nothing is left behind, and you can make
  the space again under the same name.
- **Two changes to your library at the same moment are both kept.** One of them could be lost: a new space's place in the
  sidebar, or a subject's home, and with it the seal on that subject's events. A space renamed while the library was being
  read no longer gets its old name back.
- **Quitting, and moving the library, wait until a subject's new home is saved.**
- **A subject's home that can't be saved stays as you chose it.** Elenath tells you once, tries again by itself, and Try Again
  saves it. It used to go back to the old home later without a word, which could take the subject's events out of a sealed
  space again. When the library file changed outside Elenath meanwhile, both changes are kept.
- **An older backup no longer takes the place of a newer copy** that can't be read for a moment.
- **A space brought back from a backup is sealed on the disk at once**, not a moment later, so it can't open by itself
  if something goes wrong in between.
- **In a library opened read-only, a calendar that can't be read** no longer looks empty, which would have cancelled its
  alerts.
- **Small print on scanned pages and in pictures is read.** macOS skips text smaller than 1/32 of a picture's
  height unless asked to look for it, and that is most of a scanned page's body text. Elenath now looks for
  text down to 1/200.
- **Settings › General** no longer says that Quick Capture's shortcut and Ithil's don't collide: both have
  been ⌥Space since 0.2. VoiceOver's hint for Reset names ⌥Space too, not the old ⌥⇧Space.

## [0.3.0] - 2026-12-01

Search by meaning, and the text inside PDFs and pictures. Before this release, three independent reviewers
checked everything again (security and sealing, every feature against the plan, performance, accessibility).
Of their 39 findings, 37 are fixed, nearly all with a test that fails without the fix; two are planned for a
later version (reading PDFs and pictures in a process of their own, and keeping meaning's vectors in one block
of memory).

### Added

- **Search by meaning**: search finds notes about what you asked, also without its words ("why does a
  skater spin faster" can find the lecture on angular momentum). Results by words show at once and always come
  first; those found by meaning alone join them a moment later, and open at the passage that matched. It uses
  the language model built into macOS, on this Mac. It finds a share of what is phrased differently, not
  everything: on the questions Elenath measures itself with, the right note is among the first five for 5 of
  12. Where macOS has no model for a language yet, macOS downloads it, and until then search finds words.
- **The text inside files**: PDFs (page by page, and scanned pages too), pictures (photos of a whiteboard,
  screenshots) and text files are read on your Mac, and search finds them by what they say. A PDF's result
  says which page matched.
- **Attachments are searched**: files dropped on a note are found by their name and their text. Before,
  search didn't look in Attachments folders at all.
- **Event files are searched** in the space their subject's home is in, so a sealed space's event files are
  found only inside it. Events without a home keep their files out of search; give their subject a home.
- **Related**, under a note: up to five notes and files about the same things, from what the note's space
  may read, leaving out the notes it already links to.
- **Settings › Files** says what the index is doing (reading files, finding meaning, waiting for macOS to
  download a language model) and whether search by meaning is ready on this Mac, with Pause Indexing. Low
  Power Mode pauses it too. Search by words never waits: notes are indexed as you save them.
- **The diagnostics report** names the language models for meaning, counts the files read and those that
  couldn't be, and measures how well search by meaning works on this Mac with both of the system's models
  (questions about the demo library, asked on a copy of it).

### Changed

- **The index is rebuilt once** when 0.3 first opens your library, to read your files' text. Search by words
  works from the first moment; reading files and finding meaning carry on in the background, below what you
  are doing.
- **Search results** show each note's kind (note, idea, goal) and the selected result in the app's own soft
  amber, which keeps its text readable; VoiceOver names the kind and what opening a result does.
- **A document package** (a Keynote file, an RTFD) is one file, also inside a folder or Attachments.

### Fixed

- **Search stays fast over big notes and files.** Typing two letters over a 1 MB note, or a few-MB text file,
  took seconds per keystroke; now it takes the same time as over small ones.
- **Indexing a line with thousands of links** took minutes; now it takes moments.
- **Typing after "[["** no longer stutters in a big library.
- **Saving a long note** makes new meaning only for the passages that changed, and never waits for it.
- **Quitting** waits only for your words to reach the disk, never for the index.
- **An event file whose subject's home moves into a sealed space** is found nowhere outside it from that
  moment, not only once the index has caught up.
- **A file that takes too long to read** is tried again later, up to three times, instead of being given up
  for good; quitting while a file is read doesn't count against it; a file whose contents are in iCloud only
  waits until it is downloaded.
- **A folder Elenath can't read** no longer stops the rest of its space from being indexed.
- **A heading as long as a pasted page** no longer makes oversized passages.
- **VoiceOver** reaches a note's title and "Linked from", and names the colors and symbols in the space sheet;
  code block fences meet contrast guidelines in both looks.
- **The diagnostics report** names an error by its kind and code only, never by a message that could hold the
  name of a folder.

## [0.2.0] - 2026-11-21

The calendar moves in: everything Ithil 1.0.0 does, inside Elenath, so Elenath is the only app to open.
Ithil's code, tests and screens came across as they were, fitted into Elenath's window.

### Added

- **The calendar** (Calendar in the sidebar): Ithil's Week, Day and Month views with the mini month and the
  subjects in the sidebar, events with every field (time or all-day, the event's own time zone, subject,
  location, alert, repeat with "this event or all future ones", notes), drag to move and resize, the
  calendar's own search, a Finder folder per event with drop, Quick Look and Show in Finder, notifications
  that arrive while Elenath is closed ("Physics Lecture in 10 min", with Open Files), and Undo for all of it.
- **The calendar lives in your library**, in a `Calendar` folder in Ithil's format, so one folder is still
  your whole backup and the `Calendar` folder stays a valid Ithil folder.
- **Bring in my Ithil calendar** (Settings › Calendar, onboarding, or the empty calendar): copies your
  events, subjects and every event's files, checks that everything arrived, and leaves your Ithil folder as
  it is. Running it again brings in nothing twice. It also says how to stop the alerts Ithil scheduled.
- **Each subject has a home**: the space and folder its notes go to. "New Note for This Event" makes a note
  there for one lecture, and the event shows its notes.
- **Sealed spaces and the calendar**: events from every space show on the calendar, Today, notifications and
  the menu bar, sealed ones too, by title, time, location and file count. Their notes, files' names and
  linked notes stay in their space: outside it, an event says where they are kept, with Open Files and
  "Open in Red Cross". A subject whose events are sealed can't be deleted while that would bring them out
  of the seal: give them another subject first. Quick Capture's "red cross: …" makes an event sealed there.
- **Up next** on Today.
- **Quick Capture adds events**: when the text names a date or a time ("physics quiz thursday 10am"), the
  panel shows what it understood ("Thu 10:00 · Physics Quiz · Physics"); ⌥↩ adds it to the calendar, ⌥⌘↩ adds
  it and opens it. ↩ still saves a note.
- **The menu bar extra**: today and the next event with Open Files, Capture, the Inbox, Settings and Quit.
- **Settings › Calendar and Subjects**, and onboarding pages for notifications and your Ithil calendar.

### Changed

- **Quick Capture's shortcut is ⌥Space** (it was ⌥⇧Space while Ithil had ⌥Space). A shortcut you recorded
  stays. If ⌥Space is taken, perhaps by Ithil still running, Settings says so.
- **Shortcuts**: ⌘1, ⌘2 and ⌘3 open Day, Week and Month from anywhere; ⌘T shows today in the calendar and
  opens Today elsewhere; ⌘← and ⌘→ step the calendar; ⌘N makes a new event while the calendar is open and a
  note elsewhere; the Inbox is ⌥⌘I.
- **A space called "Calendar"** made by Elenath 0.1 stays a space; the calendar asks you to rename it.

### Fixed

- **Undo takes back one change at a time**, also a change that finishes without a key press or click.
  Before, several such changes could share one Undo.
- Before this release, two independent reviewers went through the whole app and repository again for errors
  and security problems, and everything they found is fixed.

## [0.1.1] - 2026-11-16

A review for errors and security problems before the calendar arrives, by a reviewer independent of the
code. Every finding is fixed, each with a test. Nothing about how Elenath looks or works changes, except
where it was unsafe.

### Security

- **⌘-click asks before it opens anything but a web page or an e-mail.** A link to another app
  (`file://`, `zotero://` and the like) says which app it opens first. A file in a note that could run as a
  program (an app, a script, an installer, a `.webloc`) asks too, and offers to show it in Finder instead.
  Documents, pictures, sound and video open as before.
- **Sealed spaces hold in more places.** Every question asked of the index now says where it is asked from,
  so even a question about one note can't reach across a seal; the tests ask each one from everywhere.
  Unsaved edits to a sealed note whose file vanished stay in that space instead of going to the Inbox, and
  so do edits kept in Recovery.
- **Nothing outside the library is read or copied by accident.** Aliases and symbolic links in imported
  folders are skipped, a copied folder never holds one, a WhatsApp export can't name a file outside itself,
  and a `.space` or `.elenath` folder that is a link is refused.
- **Saved web pages are read as text**, without WebKit: they run no script and load nothing from the web.
- **Logs** never show the description of a login-item error, which can contain a path. A check in CI now
  fails on any log line that would show a title, a text, a file name or a path.
- **The project's workflows** use actions pinned to exact versions, read-only tokens by default, and no job
  that runs the project's code holds a token that can push or publish.

### Fixed

- A note full of brackets, backticks or `*` could take minutes to open: the Markdown reader now takes time
  in step with a note's length, whatever is in it.
- A named pipe in a folder (an unusual kind of file) could make Elenath wait forever when indexing or
  importing it. It is now skipped.
- A settings file nested thousands of levels deep could crash Elenath; such a file is now treated as damaged.
- A damaged search index made every search fail; it is now rebuilt from your notes, and the other spaces keep
  working meanwhile.
- A search with a thousand words failed, a note with a NUL character in it was only partly searchable, and
  typing a single letter in search read every note.
- A note with hundreds of pictures could use gigabytes of memory; pictures are now decoded once, at the size
  they are shown, and only the recent ones are kept. A picture that claims to be enormous isn't decoded.
- Very large notes: over 2 MB a note is shown as plain text so typing stays smooth; over 16 MB it isn't opened
  and a banner offers another app. Search reads the first 4 MB of any note.
- Recovery copies of a note with a long title could replace each other. Each now keeps a name of its own.
- Importing an Obsidian vault failed on its own `Attachments` folder; it is now merged into Elenath's.
- Undo could fail with "That file isn't there any more" when several changes were undone together or ⌘Z was
  pressed again quickly: changes now run one after another, each is undone on its own, and an undo that
  fails no longer leads to more errors.
- Renaming or moving a note while its title was being edited could rename it back when the title lost focus.
- Undoing a move to the Trash now explains how to use Finder's Put Back if Elenath can't take the item back
  itself.

### Added

- **A crash check on CI**: the demo app walks through its screens and actions, imports a folder of hostile
  files, and fails the build if it crashes, hangs or reports an error.
- docs/RELEASE_CHECKLIST.md starts with this review, repeated before every release.

## [0.1.0] - 2026-11-15

The notes. Elenath now keeps your notes as Markdown files in a folder you choose. Nano bot, the assistant,
arrives in 0.2; until then you file the Inbox by hand.

### Added

- **The library.** On first launch Elenath asks for a folder (it suggests Documents/Elenath; a folder that
  already holds Markdown files works too) and suggests a few spaces to start with. It finds a folder that was
  moved, says so when it is missing instead of starting empty, and can move the library to another folder or
  open another one (Settings › Files).
- **Spaces**, each with a color, a symbol, a description and keywords. A **sealed** space keeps its notes out
  of search, links, tags, tasks and Today everywhere else, and nothing from other spaces shows inside it.
  Tests plant a word in a sealed space and check that it never reaches anything outside.
- **The editor**: one pane of Markdown, styled as you type, with headings, emphasis, lists, quotes, code,
  tables, task boxes you can tick, `[[links]]` with completion (⌘-click or ⌘↩ follows one), `#tags`, and the
  pictures and PDFs you drop on a note shown in it. Above the text: the title, the place, the kind and the
  tags. Below it: the notes that link here. It saves as you type. Any language, right to left included.
- **Plain files, live.** Renaming or moving a note rewrites the links to it. When a note is renamed or moved
  in Finder, a banner offers to update the links that still point to where it was. Edits made in Finder or
  another app show up at once. If a note changes on disk while you have unsaved edits, both versions are kept, as
  "Title (conflict date time)". A save that fails keeps your text and a recovery copy. Deleting moves to the
  Trash.
- **Inbox and Quick Capture** (⌥⇧Space from any app; change it in Settings): type, paste text, a picture or a
  link, or drop files. ↩ saves to the Inbox, ⌘↩ saves and opens, and "uni: …" files it in that space. File
  Inbox items from the Inbox, from the note, or by dragging them onto a space or folder.
- **Today**: what waits in the Inbox, open tasks and recently edited notes.
- **Search** as you type across titles, text, tags and file names, with filters for the space, the folder,
  the kind, the tag and the time. ⌘O jumps to a note by its title.
- **Import** by dropping files or folders, or File › Import…: Markdown, text, Word and rich-text documents,
  PDFs, pictures, whole folders and WhatsApp chat exports. Everything is copied; the originals stay put.
- **Undo and redo** for every change to notes, folders and spaces, as well as for typing.
- **Settings**: General (appearance, the Quick Capture shortcut, opening at login), Spaces (sealing, colors,
  symbols, order) and Files (the library folder, Rebuild Index, a diagnostics report to copy).
- docs/IMPORT.md: how to bring notes in from other places.

## [0.0.1] - 2026-11-11

The foundation. This version is only the window: there are no notes yet.

### Added

- The app icon: an open notebook under a constellation.
- The themed main window with a starry sidebar and an empty state, in Night and Dawn or matching the system,
  with stronger colors when Increase Contrast is on.
- Settings with the appearance choice.
- A Help menu that opens the project's GitHub pages in your browser. Elenath itself has no network access.
- The folder format (docs/FORMAT.md), the design of the first screens (docs/DESIGN.md) and the architecture for
  version 0.1 (docs/ARCHITECTURE.md).
- A `-demo` launch argument with throwaway settings, for screenshots.

[Unreleased]: https://github.com/Visaug36/Elenath/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/Visaug36/Elenath/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/Visaug36/Elenath/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/Visaug36/Elenath/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/Visaug36/Elenath/releases/tag/v0.1.0
[0.0.1]: https://github.com/Visaug36/Elenath/releases/tag/v0.0.1
