#!/bin/bash
# Runs a part of the app's own code on Linux: the calendar's model and what goes with it, on the demo library, with
# stand-ins for what only a Mac has (README.md beside this file). CI on macOS is still the judge: it compiles the app
# and runs the crash check.
#
#   scripts/dev/app-steps/run.sh            builds, then runs every step
#   scripts/dev/app-steps/run.sh home       only the steps with "home" in their name
#
#   WORKTREE=DIR            another checkout of the repository; it is only read
#   OVERLAY=DIR             a file of the app in DIR is used instead of the checkout's at the same path
#   ELENATH_STEPS_DIR=DIR   where it builds
#   JOBS=2                  how many compilers run at once
#   PARTS=1                 how many processes share the steps, instead of 4
#
# Needs what scripts/dev/core-test.sh needs on Linux, and Python 3.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
worktree=$(cd "${WORKTREE:-$here/../../..}" && pwd)
overlay=${OVERLAY:+$(cd "$OVERLAY" && pwd)}
jobs=${JOBS:-$(nproc)}
work=${ELENATH_STEPS_DIR:-${TMPDIR:-/tmp}/elenath-app-steps}
mkdir -p "$work/core/Sources/SQLite3" "$work/os"

# Shows the errors in a log and ends.
failed() {
    grep -E 'error:' "$1" | sort -u | head -20 || cat "$1"
    exit 1
}

# The core, whole and real, as a throwaway Swift package (see core-test.sh). Only what changed is built again.
ln -sfn "$worktree/ElenathCore" "$work/core/Sources/ElenathCore"
if [[ ! -f $work/core/Package.swift ]]; then
    printf '#include <sqlite3.h>\n' > "$work/core/Sources/SQLite3/shim.h"
    printf 'module SQLite3 [system] {\n    header "shim.h"\n    link "sqlite3"\n    export *\n}\n' \
        > "$work/core/Sources/SQLite3/module.modulemap"
    cat > "$work/core/Package.swift" <<'PACKAGE'
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ElenathCoreForSteps",
    targets: [
        .systemLibrary(name: "SQLite3", path: "Sources/SQLite3"),
        .target(name: "ElenathCore", dependencies: ["SQLite3"], path: "Sources/ElenathCore"),
    ],
    swiftLanguageModes: [.v6]
)
PACKAGE
fi
swift build --package-path "$work/core" -j "$jobs" > "$work/core.log" 2>&1 || failed "$work/core.log"
products=$(swift build --package-path "$work/core" --show-bin-path)

# The stand-in for the `os` module, where only the app's files can see it.
if [[ ! -f $work/os/os.o || $here/standins/os.swift -nt $work/os/os.o ]]; then
    (cd "$work/os" && swiftc -swift-version 6 -parse-as-library -emit-module -emit-object -module-name os \
        "$here/standins/os.swift" -o os.o) > "$work/os.log" 2>&1 || failed "$work/os.log"
fi

# The app's own files, and the functions that are taken out of files which need a Mac.
files=()
while IFS= read -r file; do
    if [[ -n $overlay && -f $overlay/$file ]]; then file=$overlay/$file; else file=$worktree/$file; fi
    if [[ $file == */CalendarModel.swift ]]; then
        python3 -I "$here/watch.py" "$file" > "$work/CalendarModel.swift"
        file=$work/CalendarModel.swift
    fi
    files+=("$file")
done < <(cd "$worktree" &&
    ls Elenath/Calendar/Model/*.swift Elenath/App/{AlertQueue,LibraryMessages,RetryDelays}.swift | grep -v ClockMonitor)
python3 -I "$here/extract.py" "$worktree" "$overlay" > "$work/Extracted.swift"
swiftc -swift-version 6 -warnings-as-errors -parse-as-library -j "$jobs" -module-name Steps \
    -I "$products" -I "$work/core/Sources/SQLite3" -I "$work/os" \
    "${files[@]}" "$work/Extracted.swift" "$here"/standins/{Mac,App}.swift "$here"/steps/*.swift \
    "$products/ElenathCore.o" "$work/os/os.o" -lsqlite3 -o "$work/steps" > "$work/app.log" 2>&1 || failed "$work/app.log"

# Root may read every file. Without these two capabilities, a file that nobody may read can't be read here either.
as_a_user=()
if [[ $(id -u) == 0 ]]; then
    capabilities=-dac_override,-dac_read_search
    as_a_user=(setpriv "--bounding-set=$capabilities" "--inh-caps=$capabilities")
fi

# Most steps wait more than they work, so several processes share them.
parts=${PARTS:-4}
rm -rf "${work:?}/run"
running=()
for ((part = 0; part < parts; part++)); do
    mkdir -p "$work/run/$part"
    HOME=$work/run/$part "${as_a_user[@]}" "$work/steps" "$work/run/$part" "${1:-}" "$part" "$parts" \
        > "$work/run/$part.log" 2>&1 &
    running+=($!)
done
code=0
for process in "${running[@]}"; do wait "$process" || code=1; done
cat "$work"/run/*.log | grep -vE '^FAILED: |^[0-9]+ of [0-9]+ steps passed$' || true
cat "$work"/run/*.log | awk '/^[0-9]+ of [0-9]+ steps passed$/ { passed += $1; all += $3 }
    /^FAILED: / { failed = failed $0 "\n" }
    END { printf "%d of %d steps passed\n%s", passed, all, failed; exit !all }' || code=1
exit "$code"
