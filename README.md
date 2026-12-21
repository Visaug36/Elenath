<p align="center">
  <img src="docs/images/icon-256.png" width="128" height="128" alt="Elenath's app icon: an open notebook glowing under a constellation">
</p>

<h1 align="center">Elenath</h1>

<p align="center">
  <strong>One private, offline home for your notes and your calendar on the Mac: plain Markdown files in real
  Finder folders, with a small on-device assistant that files what you dump on it and shows how things
  connect.</strong>
</p>

<p align="center">
  <a href="https://github.com/Visaug36/Elenath/releases">Download</a> ·
  <a href="#how-your-files-are-stored">How files are stored</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#faq">FAQ</a>
</p>

<p align="center">
  <img src="docs/images/note-night.png" alt="Elenath's window in the Night appearance: the sidebar with Today, the Inbox and three spaces, and a lecture note open in the editor, with its links and tasks styled as typed">
</p>

Elenath grew out of [Ithil](https://github.com/Visaug36/Ithil), a calendar for students, and since 0.2 it does
everything Ithil does: the same look, the same principles, the same folders. Every note is a star, and links
are the lines between them.

## Status

Elenath is being built in the open, one phase at a time. **Version 0.3 adds search by meaning** and the text
inside PDFs and pictures: everything below under "What it does" works. Nano bot, the assistant, arrives in
0.4.

| Version | What it adds |
|---|---|
| 0.0.1 | The themed window, Settings with the appearance choice, the folder format |
| 0.1 | The library, spaces and sealing, the editor, Inbox and Quick Capture, links, tags, tasks, keyword search, import, Today |
| 0.1.1 | A review for errors and security problems, with every finding fixed and tested, and a crash check on every build |
| 0.2 | The calendar: everything Ithil does, in the same library folder, so Elenath is the only app to open |
| 0.3 | Search by meaning, related notes, and the text in PDFs and pictures |
| 0.4 | Nano bot: filing the Inbox, links, tidying, summaries, answers from your notes |
| later | Boards and charts, goals and the Sky, frames |

## What it does

- **Spaces.** A space is a folder for one part of your life: university, volunteering, ideas. Spaces connect by
  default, so a link or a search can reach from an idea to a course. A space can be **sealed**: then its notes
  stay out of search, links and Today everywhere else, and nothing from other spaces shows up inside it. The
  calendar is the one exception: a sealed space's events show on the calendar with everything else, by title,
  time, place and file count, while their notes and files stay inside.
- **An editor that stays out of the way.** One pane of Markdown, styled as you type: headings, lists, quotes,
  code, tables, links between notes (`[[Title]]`, with completion as you type `[[`), `#tags`, and tasks you can
  tick. Pictures and PDFs you drop on a note are copied next to it and shown in it. The notes that link to this
  one are listed under it. Any language, right to left included.
- **The calendar.** Week, Day and Month, with every field an event needs: a time or all day, its own time
  zone, a subject, a place, an alert, repeats ("this event or all future ones") and notes. Drag an event to
  move it, or its edge to resize it. Each event has a Finder folder for its files: drop them on the event,
  look at them with Quick Look. Alerts arrive while Elenath is closed ("Physics Lecture in 10 min · Room B204
  · 2 files", with Open Files).
- **Each subject has a home**, the space and folder its notes go to: "New Note for This Event" makes a note
  for one lecture there, and the event lists its notes.
- **Coming from Ithil?** Settings › Calendar › Bring In Ithil Calendar… copies your events, subjects and every
  event's files into Elenath, checks that everything arrived, and leaves your Ithil folder as it is.
- **Inbox and Quick Capture.** Press <kbd>⌥</kbd><kbd>Space</kbd> in any app, type or paste, and it's in the
  Inbox. Start with a space's name ("uni: …") and it goes straight there. Type an event ("physics quiz
  thursday 10am") and <kbd>⌥</kbd><kbd>↩</kbd> puts it on the calendar instead. File Inbox items to a space or
  folder from the Inbox or the note itself.
- **Today**: what's up next, what waits in the Inbox, open tasks and the notes you edited lately. The menu bar
  shows today and the next event, with Open Files and Quick Capture.
- **Search** across titles, text, tags, attachments and event files as you type, with filters for space,
  folder, tag and kind. It looks for what you mean, too, with the language model built into macOS, on your Mac:
  "why does a skater spin faster" can find the lecture on angular momentum. That model is small, so it finds a
  share of what is phrased differently, below what matches your words. <kbd>⌘</kbd><kbd>O</kbd> jumps to a note
  by its title.
- **The text inside files**: PDFs (page by page, scans too), pictures such as a photo of the whiteboard, and
  text files are read on your Mac, so search finds them by what they say, and a PDF's result names its page.
- **Related**, under each note: the notes and files about the same things, also those it doesn't link to.
- **Import**: drop Markdown, text, Word and rich-text documents, PDFs, pictures, whole folders or a WhatsApp chat
  on a space or the Inbox. Everything is copied; your originals stay where they were.
- **Plain files, live.** Rename or move a note and the links to it follow; rename one in Finder and Elenath
  offers to update its links. Edit a note in another app and Elenath shows the change at once. If a note changes on disk while you have unsaved edits, you keep both.
- **Undo for everything**: typing, ticking a task, renaming, moving, filing, trashing, and every change to an
  event.
- **Night and Dawn**, or matching the system.

<p align="center">
  <img src="docs/images/week-night.png" alt="The calendar's week: lectures, labs and a Red Cross shift in their subjects' colors, the line marking now, and the mini month and subjects in the sidebar">
</p>
<p align="center">
  <img src="docs/images/event-night.png" width="49%" alt="An event's details: time, place, alert and repeat, its home in Uni, its notes and its two files">
  <img src="docs/images/sealed-event-night.png" width="49%" alt="A Red Cross shift seen from outside its sealed space: the time, place and file count, with Open Files, and a card saying its notes and files are kept in Red Cross">
</p>
<p align="center">
  <img src="docs/images/month-night.png" width="49%" alt="The calendar's month, with all-day events as bars">
  <img src="docs/images/capture-event-night.png" width="49%" alt="Quick Capture reading “physics quiz thursday 10am” as an event on Thursday at 10:00, with ⌥↩ to add it to the calendar">
</p>
<p align="center">
  <img src="docs/images/today-night.png" width="49%" alt="Today: the Inbox's waiting items, open tasks from every space that mixes, and recently edited notes">
  <img src="docs/images/inbox-night.png" width="49%" alt="The Inbox, with a menu on each item to file it to a space or folder">
</p>
<p align="center">
  <img src="docs/images/search-night.png" width="49%" alt="Search results with the matching words highlighted, and filters for space, tag and kind">
  <img src="docs/images/capture-night.png" width="49%" alt="The Quick Capture panel over the window">
</p>
<p align="center">
  <img src="docs/images/sealed-night.png" width="49%" alt="A sealed space's page: a Sealed badge, its open tasks and its notes, with the sidebar showing only its own tags">
  <img src="docs/images/settings-night.png" width="34%" alt="Settings: the appearance, the Quick Capture shortcut and launch at login">
</p>
<p align="center">
  <img src="docs/images/note-dawn.png" width="49%" alt="The lecture note in the Dawn appearance">
  <img src="docs/images/week-dawn.png" width="49%" alt="The calendar's week in the Dawn appearance">
</p>

### Coming later

- **Nano bot** (0.4), a small assistant that runs on the Mac: it proposes where an Inbox item belongs, which
  notes to link, a tidier version of a messy dump, and answers questions from your notes. It never changes
  anything by itself.
- **Boards, charts, goals and the Sky**, a map of your notes as stars.

## Download

1. Download **Elenath-x.y.z.zip** from the [releases page](https://github.com/Visaug36/Elenath/releases), the
   first file under **Assets**. (Not "Source code": that's the project's code, which you only need to build
   Elenath yourself.)
2. Double-click the zip to unzip it, and drag **Elenath** to your **Applications** folder.
3. Open it. Elenath isn't notarized by Apple (that needs a paid developer account), so the first time macOS says
   it can't verify the developer:
   - Open **System Settings → Privacy & Security**.
   - Scroll to the message about Elenath and click **Open Anyway**, then confirm.

   You only need to do this once per version. To check the download, compare its SHA-256 with the `.sha256` file
   on the release page: `shasum -a 256 Elenath-x.y.z.zip`.
4. On first launch Elenath asks for a folder for your notes. It suggests `Documents/Elenath`; any folder you
   choose works, also one that already holds Markdown files. Then it suggests a few spaces to start with (Uni,
   Red Cross, which is sealed, Ideas and Personal). Change them there or later in Settings.

Requires macOS 27 or later on a Mac with Apple silicon.

To bring in the notes you have elsewhere, see [docs/IMPORT.md](docs/IMPORT.md).

### Keyboard

| Keys | What they do |
|---|---|
| <kbd>⌥</kbd><kbd>Space</kbd> | Quick Capture, from any app (change it in Settings) |
| <kbd>⌘</kbd><kbd>N</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>N</kbd> | New note (a new event while the calendar is open) / new folder |
| <kbd>⌘</kbd><kbd>O</kbd> | Jump to a note by its title |
| <kbd>⌘</kbd><kbd>F</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>F</kbd> | Find in the note / search everywhere |
| <kbd>⌘</kbd><kbd>T</kbd> / <kbd>⌥</kbd><kbd>⌘</kbd><kbd>I</kbd> | Today (today's date while the calendar is open) / the Inbox |
| <kbd>⌘</kbd><kbd>1</kbd> / <kbd>⌘</kbd><kbd>2</kbd> / <kbd>⌘</kbd><kbd>3</kbd> | The calendar's Day, Week and Month, from anywhere |
| <kbd>⌘</kbd><kbd>←</kbd> / <kbd>⌘</kbd><kbd>→</kbd> | The previous and next day, week or month |
| <kbd>⌫</kbd> | Delete the selected event |
| <kbd>⌘</kbd><kbd>[</kbd> / <kbd>⌘</kbd><kbd>]</kbd> | Back / forward |
| <kbd>⌘</kbd>-click or <kbd>⌘</kbd><kbd>↩</kbd> on a link | Follow it |
| <kbd>⇧</kbd><kbd>⌘</kbd><kbd>I</kbd> | Import files or folders |
| <kbd>⌘</kbd><kbd>Z</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>Z</kbd> | Undo / redo, for edits and for changes to notes, folders and events |

## How your files are stored

Everything lives in one folder you choose. It's plain files, so copying the folder is a full backup:

```
Elenath/
├── .elenath/
│   ├── library.json                  the library's id, the order of your spaces
│   └── backups/                      earlier versions of the settings files
├── Inbox/                            everything you dump, until it's filed
├── Uni/                              a space
│   ├── .space/
│   │   ├── space.json                its color, symbol, keywords, and whether it's sealed
│   │   └── backups/
│   └── Physics/
│       ├── Lecture 7 notes.md        a note: Markdown that any editor can open
│       └── Attachments/              files dropped on notes in this folder
├── Red Cross/                        another space
└── Calendar/                         the calendar, in Ithil's format
    ├── .ithil/
    │   ├── events.json               your subjects and events
    │   └── backups/
    └── 2026-11-16/
        └── 14.00 Physics Lecture/    one event's files, in a folder made when the first one arrives
```

- Notes are UTF-8 Markdown. A note's title is its file name. Elenath never reformats a note, and keeps
  anything in it that it doesn't understand. Notes it makes start with a few lines of front matter (an `id`
  and the date), which lets it repair links when you rename a note in Finder.
- You can work in Finder too: new folders, renames and edits in other apps show up in Elenath at once. A new
  folder at the top of the library becomes a space.
- The `Calendar` folder keeps Ithil's format, so it stays a valid Ithil folder. Which space and folder each
  subject's notes go to is in `library.json`.
- Files you drop are **copied**; the originals stay where they were.
- Deleting moves to the **Trash**. Elenath never deletes anything permanently.
- The full contract is in [docs/FORMAT.md](docs/FORMAT.md), so another app could read the same folder.

## Nano bot (from version 0.4)

Nano bot will use the language model that Apple builds into macOS, on the Mac itself. Until then there's no
assistant: you file the Inbox by hand.

- **What it needs:** a Mac with Apple silicon, macOS 27 or later, and Apple Intelligence turned on. If any of
  that is missing, everything else in Elenath works as usual.
- **What it can't do:** go online, see anything outside your library, read a sealed space from outside it, or
  change a note without you accepting the change. It is a small model: it files and suggests, it doesn't know
  facts about the world.

## Privacy

- **No network.** Elenath runs in the App Sandbox without the network entitlement, so macOS itself stops it
  from going online. "Check for Updates…" and "Report an Issue…" just open GitHub in your browser.
- **No accounts, no analytics, no tracking**, and no third-party code.
- **Everything stays in your folder**, plus a search index and safety copies in Elenath's own container in
  `~/Library/Containers/io.github.visaug36.Elenath/`.
- **Reading files and finding meaning happen on your Mac**, with the frameworks built into macOS (PDFKit,
  Vision and Natural Language). Nothing is uploaded. The first time your notes hold text in a script that
  has no meaning model on the Mac yet (Cyrillic, say), Elenath asks macOS for that script's model, and macOS
  downloads it from Apple, as it does dictionaries; the request names the script, never anything you wrote.
  Until it arrives, that text is found by its words, and Settings › Files shows what is waiting.
- **Sealed spaces stay sealed.** Elenath checks it with tests that plant a word in a sealed space and make sure
  it never shows up in another space's search, search by meaning, related notes, links, tags, tasks or Today, not
  even from the text of its files. The calendar shows a sealed
  space's events everywhere by title, time, place and file count, on purpose; the tests check that their
  notes, file names and linked notes stay inside.
- **Links in notes open safely.** ⌘-click opens web pages and e-mail at once. A link that would open another
  app, or a file in your notes that could run as a program, asks first.

## Backup and moving to a new Mac

- **Backup:** copy your Elenath folder, or let Time Machine do it. It's a complete backup, the calendar and
  every event's files included.
- **New Mac:** copy the folder over, install Elenath, and choose the folder on first launch. The search index
  rebuilds itself.

## Uninstall

1. Quit Elenath.
2. Drag `/Applications/Elenath.app` to the Trash.
3. Optional: delete `~/Library/Containers/io.github.visaug36.Elenath` (settings, the index and safety copies).

Your Elenath folder with your notes stays where it is until you delete it yourself.

## FAQ

**macOS says it can't verify Elenath.**
That's the step under [Download](#download): System Settings → Privacy & Security → Open Anyway.

**Does it run on an Intel Mac, or on macOS 26?**
No. Elenath needs Apple silicon and macOS 27. Version 0.3.0 was the last for macOS 26.

**Something went wrong with a note. Where are my words?**
Elenath saves as you type, and a save never half-writes a file. If a note changed on disk while you were
editing it, your version is kept as "Title (conflict date time)" next to it. If a save fails, the window says
so and keeps your text; a copy also goes to `Recovery` in Elenath's container
(`~/Library/Containers/io.github.visaug36.Elenath/Data/Library/Application Support/Elenath/Recovery`).

**Where did a deleted note go?**
To the Trash, like a file deleted in Finder. <kbd>⌘</kbd><kbd>Z</kbd> brings it back, or put it back from the
Trash.

**I use Ithil. Do I need both?**
No. Settings › Calendar › Bring In Ithil Calendar… copies your events, subjects and their files into Elenath
and leaves your Ithil folder as it is; running it again brings in nothing twice. Then stop Ithil's own alerts
so they don't arrive twice: System Settings › Notifications › Ithil, turn off Allow Notifications, quit Ithil
and turn off its Open at Login.

**Search by meaning missed a note I expected.**
Search by meaning uses the small models built into macOS, so it finds a share of what is phrased differently,
not everything. Elenath measures itself with 103 questions, asked in other words than those of the notes they
should find, among about 300 notes. It shows the right note in the first five for about a third of them,
where search by words alone finds almost none. A question about nothing in your notes can still get a few
results by meaning, below any found by words. Search by words always works and always comes first.
Settings › Files › Run Diagnostics measures it on your Mac.

**Does Elenath sync between Macs?**
Not by itself. It's a folder of plain files, so a folder sync you already trust works. Use it on one Mac at a
time.

**Can I use my notes in another app?**
Yes. They're Markdown files. Links, tags and tasks follow the same conventions as Obsidian where they overlap,
so you can even open the same folder in Obsidian.

## Build from source

You need Xcode 27 on macOS 27. There are no dependencies.

```sh
git clone https://github.com/Visaug36/Elenath.git
cd Elenath
open Elenath.xcodeproj        # then ⌘R to run, ⌘U to test
scripts/install.sh            # or build Release and install it in /Applications
```

The logic lives in `ElenathCore` with Swift Testing tests. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
[docs/DESIGN.md](docs/DESIGN.md) and [docs/FORMAT.md](docs/FORMAT.md).

## Contributing

Elenath is a personal project, built for one person's notes. Issues are welcome; please read
[CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md) first. Security problems go
through [private vulnerability reporting](SECURITY.md).

## License

[MIT](LICENSE) © 2026 Visaug36.

"Elenath" is a Sindarin word from J.R.R. Tolkien's writings, meaning all the stars together. This project isn't
affiliated with or endorsed by the Tolkien Estate.
