#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

if [[ $# != 2 ]]; then
    echo 'Usage: verify-bridge.sh <dedicated simulator UDID> <absolute DerivedData path>' >&2
    exit 2
fi
device=$1
derived=$2
work=$(mktemp -d "$derived/observability-bridge.XXXXXX")
echo "Synthetic bridge results: $work"
endpoint=
fixture=
bridge=
backup="$work/previous-endpoint"
cleanup() {
    if [[ -n $bridge ]]; then
        kill "$bridge" 2>/dev/null || true
        wait "$bridge" 2>/dev/null || true
    fi
    if [[ -n $endpoint && -f $fixture ]] && cmp -s "$fixture" "$endpoint"; then
        if [[ -f $backup ]]; then
            cp "$backup" "$endpoint"
        else
            rm -f "$endpoint"
        fi
    fi
    [[ -z $fixture ]] || rm -f "$fixture"
    rm -f "$backup"
}
trap cleanup EXIT

app="$derived/Build/Products/Debug-iphonesimulator/AgentBaby.app"
test -d "$app"
app_bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
test -n "$app_bundle_id"
echo "Testing built app: $app_bundle_id"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
container=$(xcrun simctl get_app_container "$device" "$app_bundle_id" data)
endpoint="$container/Library/Caches/simulator-capture.json"
mkdir -p "$(dirname "$endpoint")"
[[ ! -f $endpoint ]] || cp "$endpoint" "$backup"
fixture="$work/endpoint.json"
python3 app/ObservabilityTests/bridge-fixture.py "$fixture" > "$work/fixture.log" 2>&1 &
bridge=$!
for _ in {1..50}; do
    [[ ! -s $fixture ]] || break
    sleep 0.1
done
test -s "$fixture"
cp "$fixture" "$endpoint"

start=$(date '+%Y-%m-%d %H:%M:%S')
xcodebuild -project app/AgentBaby.xcodeproj -scheme AgentBaby -configuration Debug \
    -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$derived" -parallel-testing-enabled NO \
    -resultBundlePath "$work/capture.xcresult" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
    AGENTBABY_BUNDLE_ID="$app_bundle_id" ONLY_ACTIVE_ARCH=YES \
    -skipPackageUpdates -onlyUsePackageVersionsFromResolvedFile -skipPackagePluginValidation \
    -only-testing:AgentBabyUITests/ObservabilityTests/testSyntheticCaptureBridge test > "$work/xcode.log" 2>&1

predicate='subsystem == "com.agentbaby.ios.health" AND category == "event"'
xcrun simctl spawn "$device" log show --start "$start" --predicate "$predicate" --style compact > "$work/health.log"
grep 'op=camera .*stage=permission outcome=denied' "$work/health.log"
grep 'op=voice .*stage=audioPermission outcome=denied' "$work/health.log"
grep 'op=camera .*stage=ready outcome=success' "$work/health.log"
grep 'op=voice .*stage=ready outcome=success' "$work/health.log"
grep 'op=camera .*stage=firstResult outcome=success' "$work/health.log"
grep 'op=voice .*stage=firstResult outcome=success' "$work/health.log"
grep -E 'op=voice .*stage=connect outcome=failed .*error=transport(/-?[0-9]+)? ' "$work/health.log"
if grep 'OBS_PRIVATE_VOICE_SENTINEL' "$work/health.log"; then
    echo 'A synthetic transcript appeared in health diagnostics.' >&2
    exit 1
fi
python3 - "$fixture" "$work/health.log" <<'PY'
import json
import sys
from pathlib import Path
token = json.loads(Path(sys.argv[1]).read_text())["token"]
if token in Path(sys.argv[2]).read_text():
    sys.exit("A synthetic bridge credential appeared in health diagnostics.")
PY
echo "Passed synthetic bridge verification in $work"
