#!/bin/bash
# Takes the screenshots from the -demo build: each scene is a fresh launch with throwaway settings (your
# own notes and settings are never touched), in British English (24-hour times, weeks from Monday).
#
#   scripts/screenshots/capture.sh path/to/Elenath.app docs/images
set -euo pipefail

app="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
out="$2"
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$out" build/screenshot-logs
swiftc -O "$here/window-bounds.swift" -o build/window-bounds
swiftc -O "$here/icon-as-shown.swift" -o build/icon-as-shown

debug_dump() {
    local name="$1"
    local pid="$2"
    echo "::group::Debug for $name"
    build/window-bounds --list | grep -v -e "^Window Server" -e "^Dock" -e "^Control Center" || true
    screencapture -x "build/screenshot-logs/$name-screen.png" || true
    # shellcheck disable=SC2012 # a listing to read in the log, never parsed
    ls -la ~/Library/Logs/DiagnosticReports 2> /dev/null | tail -n 5 || true
    tail -n 40 "build/screenshot-logs/$name.log" 2> /dev/null || true
    if [[ -n "$pid" ]]; then
        ps -o pid,stat,etime,command -p "$pid" || true
        lsappinfo info "$pid" || true
        sample "$pid" 2 -file "build/screenshot-logs/$name-sample.txt" > /dev/null 2>&1 || true
        sed -n '1,/^Total number in stack/p' "build/screenshot-logs/$name-sample.txt" 2> /dev/null | head -n 120 || true
    fi
    log show --last 2m --style compact --predicate 'process == "Elenath"' 2> /dev/null | tail -n 60 || true
    echo "::endgroup::"
}

shot() {
    local name="$1"
    shift
    pkill -x Elenath 2> /dev/null || true
    sleep 1
    open -n -F -a "$app" --stdout "$PWD/build/screenshot-logs/$name.log" --stderr "$PWD/build/screenshot-logs/$name.log" \
        --args -demo -demoWindowSize 1280x800 -ApplePersistenceIgnoreState YES \
        -AppleLocale en_GB -AppleLanguages '(en)' "$@"
    local pid=""
    local bounds=""
    for attempt in $(seq 1 60); do
        sleep 0.5
        pid=$(pgrep -n -x Elenath || true)
        [[ -n "$pid" ]] || continue
        bounds=$(build/window-bounds "$pid" 2> /dev/null || true)
        [[ -n "$bounds" ]] && break
        if [[ $attempt -eq 10 ]]; then
            # On the CI runner SwiftUI doesn't open the main window at launch. Reopening the app (what
            # clicking its Dock icon does) makes it open one.
            echo "$name: no window after 5 s, reopening"
            open -a "$app"
        fi
    done
    if [[ -z "$bounds" ]]; then
        echo "::error::No window for $name (pid ${pid:-none})"
        debug_dump "$name" "$pid"
        pkill -x Elenath 2> /dev/null || true
        return 1
    fi
    sleep 4  # let the scene settle (the window is resized once it is on screen)
    bounds=$(build/window-bounds "$pid")
    screencapture -x -R"$bounds" "$out/$name.png"
    echo "$name: $bounds"
    if [[ "$name" == "$whole_screen" ]]; then
        # The whole screen once, with Elenath's icon in the Dock (uploaded with the logs, not committed).
        screencapture -x "build/screenshot-logs/whole-screen.png" || true
    fi
    pkill -x Elenath 2> /dev/null || true
    sleep 1
}

# The demo's clock is pinned, so the dates in the shots don't change from one run to the next.
now=(-demoNow 2026-11-10T14:30)
whole_screen=today-dawn
# Every scene in both looks, Night and Dawn, as name:scene.
scenes=(today:today note:note inbox:inbox space:space search:search sealed:sealed capture:capture
    onboarding:onboarding week:week month:month event:event sealed-event:sealedEvent
    capture-event:captureEvent settings:settings)
for entry in "${scenes[@]}"; do
    for look in night dawn; do
        shot "${entry%%:*}-$look" -demoAppearance "$look" -demoScene "${entry#*:}" "${now[@]}"
    done
done

# The icon as macOS draws it in Finder and the Dock, to see whether it is boxed (docs/DESIGN.md, App icon).
build/icon-as-shown "$app" "$out/icon-shown-night.png" "$out/icon-shown-dawn.png"
