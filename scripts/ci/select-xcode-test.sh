#!/bin/bash
# Proves that select-xcode.sh picks the newest stable Xcode, on made-up Applications folders shaped like the
# runner images': releases with their links, a release candidate behind the links of its version, a beta,
# another major version and Xcode.app. Run by CI beside the rules' own test.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
failed=0

# $1: what is checked; $2: the folder name expected, or "none" when the script must fail.
expect() {
    local chosen status=0
    chosen=$(XCODE_APPLICATIONS="$root" bash "$here/select-xcode.sh" 27 2> /dev/null) || status=$?
    if [[ "$2" == "none" ]]; then
        if [[ $status -eq 0 ]]; then
            echo "select-xcode.sh chose $chosen for $1; it should have found none."
            failed=1
        fi
    elif [[ $status -ne 0 || "$(basename "$chosen")" != "$2" || ! -d "$chosen" ]]; then
        echo "select-xcode.sh chose \"${chosen:-nothing}\" for $1; expected $2."
        failed=1
    fi
}

expect "an empty folder" none

# As on the xcode-27 image of 2026-12-16: 27.3 is a release candidate.
mkdir "$root/Xcode_27.app" "$root/Xcode_27.1.app" "$root/Xcode_27.2.app" "$root/Xcode_27.3_Release_Candidate.app" \
    "$root/Xcode_27.4_beta_1.app" "$root/Xcode_28.0_beta.app" "$root/Xcode_26.6.app"
ln -s Xcode_27.app "$root/Xcode_27.0.app"
ln -s Xcode_27.app "$root/Xcode_27.0.0.app"
ln -s Xcode_27.1.app "$root/Xcode_27.1.0.app"
ln -s Xcode_27.1.app "$root/Xcode.app"
ln -s Xcode_27.2.app "$root/Xcode_27.2.0.app"
ln -s Xcode_27.3_Release_Candidate.app "$root/Xcode_27.3.app"
ln -s Xcode_27.3_Release_Candidate.app "$root/Xcode_27.3.0.app"
touch "$root/Xcode_27.9.app.zip"
expect "a release candidate behind Xcode_27.3.app" Xcode_27.2.app

# When 27.3 is released, it is the one.
rm "$root/Xcode_27.3.app" "$root/Xcode_27.3.0.app"
mv "$root/Xcode_27.3_Release_Candidate.app" "$root/Xcode_27.3.app"
ln -s Xcode_27.3.app "$root/Xcode_27.3.0.app"
expect "27.3 released" Xcode_27.3.app

# Versions are compared as numbers: 27.10 comes after 27.9.
mkdir "$root/Xcode_27.9.app" "$root/Xcode_27.10.app"
expect "27.10 beside 27.9" Xcode_27.10.app

# Only betas and candidates: nothing stable to build with.
rm -rf "${root:?}"/*
mkdir "$root/Xcode_27.0_beta_3.app" "$root/Xcode_27.0_Release_Candidate.app"
expect "betas and candidates only" none

if [[ $failed -ne 0 ]]; then
    exit 1
fi
echo "select-xcode.sh picks the newest stable Xcode."
