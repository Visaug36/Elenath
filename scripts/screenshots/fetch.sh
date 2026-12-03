#!/bin/bash
# Copies the screenshots of the newest successful Screenshots run on a branch into docs/images, to be committed
# by hand. The workflow never pushes (see .github/workflows/screenshots.yml), so the commit that carries the
# images gets a CI run of its own like any other.
#
#   scripts/screenshots/fetch.sh [branch]
#
# Needs the GitHub CLI (`gh`), signed in. It says which commit the images were taken on, and warns when the
# app has changed since then; commit docs/images afterwards.
set -euo pipefail
cd "$(dirname "$0")/../.."

branch="${1:-$(git branch --show-current)}"
# owner/name from the remote, whatever its scheme or host.
repo=$(git remote get-url origin | sed -E 's#\.git$##; s#^.*[/:]([^/:]+/[^/]+)$#\1#')

run=$(gh api "repos/$repo/actions/workflows/screenshots.yml/runs?branch=$branch&status=success&per_page=1" \
    --jq '.workflow_runs[0] | "\(.id) \(.head_sha)"')
if [[ -z "$run" || "$run" == "null null" ]]; then
    echo "No successful Screenshots run on $branch." >&2
    exit 1
fi
read -r run_id sha <<< "$run"
artifact=$(gh api "repos/$repo/actions/runs/$run_id/artifacts" \
    --jq '.artifacts[] | select(.name == "screenshots" and (.expired | not)) | .id' | head -n 1)
if [[ -z "$artifact" ]]; then
    echo "Run $run_id has no screenshots to download (or they expired)." >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/download"
gh api "repos/$repo/actions/artifacts/$artifact/zip" > "$work/download/screenshots.zip"
# Only PNG files, by their own names, straight into docs/images: nothing else in the archive is used.
python3 -I - "$work/download/screenshots.zip" docs/images << 'PY'
import os
import re
import sys
import zipfile

archive, target = sys.argv[1], sys.argv[2]
names = re.compile(r"^[a-z0-9-]+-(night|dawn)\.png$")
copied = 0
with zipfile.ZipFile(archive) as images:
    for entry in images.infolist():
        name = os.path.basename(entry.filename)
        if entry.is_dir() or not names.match(name) or entry.file_size > 20_000_000:
            continue
        with images.open(entry) as source, open(os.path.join(target, name), "wb") as copy:
            copy.write(source.read())
        copied += 1
print(f"Copied {copied} screenshots.")
PY

echo "Taken on $sha by run $run_id."
if ! git merge-base --is-ancestor "$sha" HEAD 2> /dev/null; then
    echo "warning: that commit isn't in this branch's history." >&2
elif ! git diff --quiet "$sha" HEAD -- Elenath scripts/screenshots; then
    echo "warning: the app has changed since then; these images may be out of date." >&2
fi
git status --short -- docs/images
