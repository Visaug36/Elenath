#!/bin/bash
# Prints the newest stable Xcode of one major version on a GitHub runner, for `xcode-select --switch`.
#
#   xcode=$(scripts/ci/select-xcode.sh 27)
#
# Betas and release candidates are left out. The runner images install them under names such as
# "Xcode_27.3_Release_Candidate.app" or "Xcode_27.4_beta_2.app", with links such as "Xcode_27.3.app" and
# "Xcode_27.3.0.app" pointing at them, so each Xcode is judged by the folder it really is: only "Xcode_27.app"
# or "Xcode_27.<n>[.<n>].app" counts as a release. What was found and why each was left out goes to standard
# error, so the log shows the choice.
#
# `XCODE_APPLICATIONS` names another folder to look in (scripts/ci/select-xcode-test.sh uses it).
set -euo pipefail

major=${1:?"usage: select-xcode.sh <major version>"}
if [[ ! "$major" =~ ^[0-9]+$ ]]; then
    echo "The major version must be a number, not \"$major\"." >&2
    exit 2
fi
root=${XCODE_APPLICATIONS:-/Applications}

releases=""
shopt -s nullglob
for app in "$root"/Xcode_"$major"*.app; do
    [[ -d "$app" ]] || continue
    real=$(cd -P "$app" && pwd -P)
    version=$(basename "$real" .app)
    version=${version#Xcode_}
    if [[ ! "$version" =~ ^${major}(\.[0-9]+)*$ ]]; then
        if [[ "$(basename "$app")" == "$(basename "$real")" ]]; then
            echo "Left out $(basename "$app"): not a release." >&2
        else
            echo "Left out $(basename "$app"): it is $(basename "$real"), not a release." >&2
        fi
        continue
    fi
    releases+="$version $real"$'\n'
done

# Links make one Xcode appear under several names; each real folder counts once.
chosen=$(printf '%s' "$releases" | sort -u | sort -V -k1,1 | tail -n 1 | cut -d' ' -f2-)
if [[ -z "$chosen" ]]; then
    echo "Found no stable Xcode $major in $root." >&2
    exit 1
fi
echo "Chose $(basename "$chosen") from: $(printf '%s' "$releases" | sort -u | cut -d' ' -f1 | sort -V | tr '\n' ' ')" >&2
echo "$chosen"
