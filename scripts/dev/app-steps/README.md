# The app's steps, on Linux

`scripts/dev/app-steps/run.sh` runs app code that otherwise only a Mac runs: the calendar's model and what goes with it, on the
demo library, in about a minute once the core is built. It ends with 0 when every step passed. The settings it knows are at
the top of the script.

- **Real:** all of `ElenathCore`; `Elenath/Calendar/Model/*.swift` without `ClockMonitor.swift`; `AlertQueue.swift`,
  `LibraryMessages.swift` and `RetryDelays.swift`; and what `extract.py` takes word for word out of `AppModel`, its
  extensions, `NotificationsController` and `DemoSelfCheck` (its lists `TAKEN` and `TYPES`): what follows a report of
  the watcher, a change to a space, a move of the library and some of the crash check's steps, among others. `watch.py`
  gives the calendar's model a disk that can be slow or fail, and lets the random orders see what it does. Its logic
  stays as it is.
- **Stand-ins:** `standins/os.swift` (logs are printed), `standins/Mac.swift` (AppKit, localized strings, an undo manager that
  only counts), `standins/App.swift` (the rest of `AppModel`, a watcher that looks at events.json and the spaces' settings
  five times a second, the editor's session). `MainWindow` in there shows what is in the alert queue as SwiftUI would,
  and a step fails when one of its alerts is never seen. An error of the calendar opens a sheet that stays open until it
  is closed.
- **It can't tell** whether Xcode compiles the app, or what SwiftUI, a real alert, Undo or macOS's file events do. CI does.

**To add a step:** `steps/Steps.swift`, `steps/HomeSteps.swift` for a subject's home, or `steps/AlertSteps.swift` for
the main window's alerts. Each step gets a new demo library.
`os.onError` runs code between a save that was refused and what comes after it, `aroundSaves` while a home is being saved.

**To run more of the app:** a whole file goes into `files` in `run.sh`, a function into `TAKEN`, a type into `TYPES`, and
what they use into `standins/App.swift`.

**Random orders** (`steps/RandomOrders.swift`): changes, versions from outside, saves and readings that take a while or fail,
in an order nobody chose, against a simple model of what must be true. A failure names its seed and tells all that happened.
To look for more, raise the count in `Steps.swift` or change the first seed: 1,500 orders take about a minute.

**To see a step fail without a change:** copy the file to `DIR/Elenath/…`, take the change out there, and run with `OVERLAY=DIR`.
