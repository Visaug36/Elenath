"""Prints CalendarModel.swift as steps/RandomOrders.swift needs it: with a disk that can be slow or fail, with every message
and every recovery written down, and with three private values that can be read. What it does stays as it is.
"""
import sys

text = open(sys.argv[1], encoding="utf-8").read()
CHANGES = [
    ("fileSystem: LocalFileSystem(),", "fileSystem: orderDisk,"),
    ("    private var calendarSaveError: String? = nil\n",
     "    var calendarSaveError: String? = nil {\n        didSet { orderDisk.log.add(.said(calendarSaveError)) }\n    }\n"),
    ("    var recoveryNotice: RecoveryReport? = nil\n",
     "    var recoveryNotice: RecoveryReport? = nil {\n"
     "        didSet { if recoveryNotice != nil { orderDisk.log.add(.restored) } }\n    }\n"),
    ("private var changeStands = false", "var changeStands = false"),
    ("private var reading: CalendarReading?", "var reading: CalendarReading?"),
    ("private final class CalendarReading {", "final class CalendarReading {"),
    ("private var isSavingCalendar: Bool", "var isSavingCalendar: Bool"),
]
for old, new in CHANGES:
    if text.count(old) != 1:
        sys.exit(f"watch.py: {old.strip()!r} is {text.count(old)} times in {sys.argv[1]}, not once")
    text = text.replace(old, new)
print(text, end="")
