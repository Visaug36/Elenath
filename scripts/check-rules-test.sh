#!/bin/bash
# Proves that check-rules.sh catches what it is for, on a small made-up project with a violation of each kind
# planted in it: a Retrieval query in an extension that no leak test asks, a CalendarReach query in an
# extension likewise, log lines that make a passage or a question public, the Private Cloud Compute and network
# entitlements, another language model provider, Core Spotlight and network code. Run by CI beside
# check-rules.sh.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tree=$(mktemp -d)
trap 'rm -rf "$tree"' EXIT

mkdir -p "$tree/ElenathCore/Index" "$tree/ElenathCore/Calendar/Library" "$tree/ElenathCoreTests/Index" \
    "$tree/Elenath" "$tree/Elenath.xcodeproj"
touch "$tree/Elenath.xcodeproj/project.pbxproj"
# The real entitlements and workflows, which pass: only the planted violations may fail.
cp -R "$here/../Config" "$tree/Config"
cp -R "$here/../.github" "$tree/.github"
cat > "$tree/ElenathCore/Index/Retrieval.swift" << 'SWIFT'
public actor Retrieval {
    public func search(_ query: String) {}
}
SWIFT
cat > "$tree/ElenathCore/Index/Retrieval+Planted.swift" << 'SWIFT'
extension Retrieval {
    public func planted(in space: String) {}
}
SWIFT
cat > "$tree/ElenathCore/Calendar/Library/CalendarReach.swift" << 'SWIFT'
public struct CalendarReach {
    public func title(of event: String) {}
}
SWIFT
cat > "$tree/ElenathCore/Calendar/Library/CalendarReach+Planted.swift" << 'SWIFT'
extension CalendarReach {
    public func plantedHomes(of events: String) {}
}
SWIFT
cat > "$tree/ElenathCoreTests/Index/SealingLeakTests.swift" << 'SWIFT'
func asked() { retrieval.search(x); calendarReach.title(of: y) }
SWIFT
# The entitlements that would let notes leave the Mac, added to the real ones.
awk '/^<\/dict>$/ {
    print "\t<key>com.apple.developer.private-cloud-compute</key>\n\t<true/>"
    print "\t<key>com.apple.security.network.client</key>\n\t<true/>"
} { print }' "$here/../Config/Elenath.entitlements" > "$tree/Config/Elenath.entitlements"
cat > "$tree/Elenath/PlantedModels.swift" << 'SWIFT'
import FoundationModels
struct Planted: LanguageModel {}
let cloud = PrivateCloudComputeLanguageModel()
extension Other: Sendable, FoundationModels.LanguageModel {}
let local = SystemLanguageModel.default
let session = LanguageModelSession()
// Never PrivateCloudComputeLanguageModel, never URLSession.
import CoreSpotlight
let task = URLSession.shared.dataTask(with: url)
SWIFT
cat > "$tree/Elenath/Planted.swift" << 'SWIFT'
func planted() {
    log.notice("\(snippet, privacy: .public)")
    log.notice("\(hit.passage.text, privacy: .public)")
    log.notice("\(question, privacy: .public)")
    log.notice("\(description, privacy: .public) \(count, privacy: .public)")
}
SWIFT

output=$(CHECK_RULES_ROOT="$tree" bash "$here/check-rules.sh" 2>&1 || true)
failed=0
expect() {
    if ! grep -qF -- "$1" <<< "$output"; then
        echo "check-rules.sh missed: $1"
        failed=1
    fi
}
reject() {
    if grep -qF -- "$1" <<< "$output"; then
        echo "check-rules.sh flagged what is allowed: $1"
        failed=1
    fi
}
expect "Retrieval.planted(in:) is not in"
expect "CalendarReach.plantedHomes(of:) is not in"
expect 'Planted.swift:2:'
expect 'Planted.swift:3:'
expect 'Planted.swift:4:'
reject 'Planted.swift:5:'
expect "has the Private Cloud Compute entitlement"
expect "has a network entitlement"
expect 'PlantedModels.swift:2:'
expect 'PlantedModels.swift:3:'
expect 'PlantedModels.swift:4:'
reject 'PlantedModels.swift:5:'
reject 'PlantedModels.swift:6:'
reject 'PlantedModels.swift:7:'
expect 'PlantedModels.swift:8:'
expect 'PlantedModels.swift:9:'
reject "Retrieval.search(_:) is not in"
reject "CalendarReach.title(of:) is not in"
if [[ $failed -ne 0 ]]; then
    echo "$output"
    exit 1
fi
echo "check-rules.sh catches every planted violation."
