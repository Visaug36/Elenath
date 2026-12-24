# The app's steps, on Linux

`scripts/dev/app-steps/run.sh` runs app code that otherwise only a Mac runs: the calendar's model and what goes with it, on the
demo library, in well under a minute once the core is built. It ends with 0 when every step passed. The settings it knows
are at the top of the script.

- **Real:** all of `ElenathCore`; `Elenath/Calendar/Model/*.swift` without `ClockMonitor.swift`; `LibraryMessages.swift`; and
  the functions that `extract.py` takes word for word out of `AppModel`, `AppModel+Notes`, `AppModel+Calendar` and
  `DemoSelfCheck` (its list `TAKEN`), some of the crash check's calendar steps among them.
- **Stand-ins:** `standins/os.swift` (logs are printed), `standins/Mac.swift` (AppKit, localized strings, an undo manager that
  only counts), `standins/App.swift` (the rest of `AppModel`, a watcher that looks at events.json and the spaces' settings
  five times a second, the editor's session). An error opens a sheet that stays open until it is closed.
- **It can't tell** whether Xcode compiles the app, or what SwiftUI, a real alert, Undo or macOS's file events do. CI does.

**To add a step:** `steps/Steps.swift`, or `steps/HomeSteps.swift` for a subject's home. Each step gets a new demo library.
`os.onError` runs code between a save that was refused and what comes after it, `aroundSaves` while a home is being saved.

**To run more of the app:** a whole file goes into `files` in `run.sh`, a function into `TAKEN`, and what they use into
`standins/App.swift`.

**To see a step fail without a change:** copy the file to `DIR/Elenath/…`, take the change out there, and run with `OVERLAY=DIR`.
