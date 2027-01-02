"""Takes functions, word for word, out of app files that can't be compiled here as a whole.

To run more of the app, add its functions to TAKEN, or a type to TYPES. What they use has to be real (a whole file in
run.sh, or another function here) or in standins/. `private` is dropped, so that steps/ can call them too.
"""
import pathlib
import re
import sys

worktree, overlay = pathlib.Path(sys.argv[1]), sys.argv[2]
TAKEN = [
    ("Elenath/App/AppModel.swift", "AppModel", [
        "space", "report", "changeFailed", "reloadSpaces", "closeLibrary", "startWatching", "folderChanged",
        "handlePendingChangeSoon", "pauseWatching", "resumeWatching", "stepsFinished", "processPendingChange"]),
    ("Elenath/App/AppModel+Calendar.swift", "AppModel", ["calendarSnapshotChanged"]),
    ("Elenath/App/AppModel+Notes.swift", "AppModel", ["run", "updateSpace", "updateSpaceStep"]),
    ("Elenath/App/AppModel+Files.swift", "AppModel", ["moveLibrary"]),
    ("Elenath/Calendar/Notifications/NotificationsController.swift", "NotificationsController", [
        "handleResponse", "calendarDidChange", "handlePendingResponse"]),
    ("Elenath/App/DemoSelfCheck.swift", "DemoSelfCheck", ["step", "settle", "waitFor", "check", "say"]),
    ("Elenath/App/DemoSelfCheck+Calendar.swift", "DemoSelfCheck", [
        "calendarChangesOutside", "calendarChangeIsTriedAgain", "libraryChangesOutside", "spaceChangesOutside",
        "spaceIsSealedWhileUnreadable", "newerCalendarArrives", "jsonObject", "homeInFile", "setReadable",
        "setWritable", "holdWatcher", "releaseWatcher", "closeAlerts"]),
    ("Elenath/App/DemoSelfCheck+Alerts.swift", "DemoSelfCheck", [
        "alertsComeOneAfterAnother", "alertSays", "click", "noAlertComes", "openSheet", "openAlert", "alertViews",
        "describeAlert"]),
]
TYPES = [
    ("Elenath/App/AppModel+Notes.swift", "struct UndoableStep"),
    ("Elenath/App/AppModel+Files.swift", "enum LibraryFolderChoice"),
    ("Elenath/App/AppModel+Files.swift", "enum LibraryMoveError"),
    ("Elenath/App/LibraryWatcher.swift", "struct WatchedChange"),
    ("Elenath/Calendar/Notifications/NotificationDelegate.swift", "struct NotificationResponse"),
    ("Elenath/App/DemoSelfCheck+Calendar.swift", "extension CalendarModel"),
]


def lines_of(path):
    file = pathlib.Path(overlay) / path if overlay else None
    file = file if file and file.is_file() else worktree / path
    return file.read_text(encoding="utf-8").splitlines()


def block(lines, start, closing):
    return lines[start:next(i for i in range(start, len(lines)) if lines[i] == closing) + 1]


def index(lines, text, where):
    found = [i for i, line in enumerate(lines) if text in line]
    if not found:
        sys.exit(f"extract.py: {text!r} isn't in {where} any more")
    return found[0]


out = ["import ElenathCore", "import Foundation"]
for path, type_name, names in TAKEN:
    lines = lines_of(path)
    out.append(f"extension {type_name} {{")
    for name in names:
        starts = [i for i, line in enumerate(lines) if re.match(rf"    (private )?(static )?func {name}\(", line)]
        if not starts:
            sys.exit(f"extract.py: {name}() isn't in {path} any more")
        for start in starts:
            function = block(lines, start, "    }")
            out += [function[0].replace("private ", "", 1)] + function[1:]
    out.append("}")

for path, start in TYPES:
    out += block(lines_of(path), index(lines_of(path), start, path), "}")

# Of AppModel.connectCalendar(), what the calendar asks the library for.
calendar = "Elenath/App/AppModel+Calendar.swift"
lines = lines_of(calendar)
first = index(lines, "calendar.saveSettings", calendar)
last = index(lines, "calendar.showCalendar", calendar)
out += ["extension AppModel {", "    func connectCalendar() {"] + lines[first:last] + ["    }", "}"]
print("\n".join(out))
