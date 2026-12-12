#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo 'Usage: verify.sh <dedicated simulator UDID> <absolute DerivedData path> [bundle ID]' >&2
    exit 2
fi
device=$1
derived=$2
app_bundle_id=${3:-agentbaby.cslilingfei.gmail.com}
mkdir -p "$derived"
work=$(mktemp -d "$derived/observability.XXXXXX")
echo "Observability results: $work"

if [[ ! -f app/LocalModel/Artifacts/SmolLM2-360M-Instruct-Q4_K_M.gguf || ! -d app/LocalModel/Artifacts/llama.xcframework ]]; then
    app/LocalModel/prepare.sh
fi
sources=app/AgentBaby
framework="$PWD/app/LocalModel/Artifacts/llama.xcframework/macos-arm64_x86_64"
cp "$sources/sample-care-week.json" "$work/"
xcrun --sdk macosx swiftc -O -D DEBUG -enable-bare-slash-regex \
    -F "$framework" -framework llama -Xlinker -rpath -Xlinker "$framework" \
    "$sources"/{HealthDiagnostics,Care,CareDatabase,Localization,LocalizedCareInput,SampleCareWeek,DataInspector,DebugActivityLog}.swift \
    "$sources"/{LocalPipModel,PipCapabilityCatalog,PipReplyProvider,PipTrace,DevPipAPI,DevAPITestRequest,GuestPipSession}.swift \
    app/ObservabilityTests/HealthChecks.swift -o "$work/health-checks"
"$work/health-checks" | tee "$work/host-health.log"
xcrun --sdk macosx swiftc -O -enable-bare-slash-regex \
    "$sources"/{Care,CareDatabase,HealthDiagnostics,Localization,LocalizedCareInput,PipReplyProvider,SampleCareWeek}.swift \
    app/CareStoreTests/MessageEditChecks.swift -o "$work/store-checks"
"$work/store-checks" | tee "$work/host-store.log"
xcrun --sdk macosx swiftc -O -D DEBUG "$sources"/{DevPipAPI,DevAPITestRequest,GuestPipSession,DebugActivityLog,HealthDiagnostics,Localization}.swift \
    app/DevAPITests/{ContractChecks,GuestChecks}.swift -o "$work/api-checks"
"$work/api-checks" | tee "$work/host-api.log"
xcrun --sdk macosx swiftc -D DEBUG "$sources"/{DebugActivityLog,HealthDiagnostics}.swift \
    app/DevAPITests/DebugLogChecks.swift -o "$work/debug-log-checks"
"$work/debug-log-checks" | tee "$work/host-debug-log.log"

xcrun simctl bootstatus "$device" -b
options=(-project app/AgentBaby.xcodeproj -scheme AgentBaby -destination "platform=iOS Simulator,id=$device"
    -derivedDataPath "$derived" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
    AGENTBABY_BUNDLE_ID="$app_bundle_id" ONLY_ACTIVE_ARCH=YES
    -skipPackageUpdates -onlyUsePackageVersionsFromResolvedFile -skipPackagePluginValidation)
debug_start=$(date '+%Y-%m-%d %H:%M:%S')
debug_status=0
xcodebuild "${options[@]}" -configuration Debug -resultBundlePath "$work/debug.xcresult" \
    -only-testing:AgentBabyUITests/ObservabilityTests/testSampleResetClearsBothDetailedLogs \
    -only-testing:AgentBabyUITests/ObservabilityTests/testCorrelatedSyntheticTurns \
    -only-testing:AgentBabyUITests/ObservabilityTests/testLocalTrackingReplayKeepsValidationBeforeCommit \
    -only-testing:AgentBabyUITests/PipTraceTests/testFailedProviderRetainsInputAndError \
    -only-testing:AgentBabyUITests/PipTraceTests/testDeveloperLogFilterCombinationsAndCareReset \
    -only-testing:AgentBabyUITests/DebugCenterTests/testLogsDatabaseWriteAndLiveHealthRequest \
    -only-testing:AgentBabyUITests/DataInspectorTests/testListsLedgerFileAndReadsConfirmedCare \
    -only-testing:AgentBabyUITests/AccountTests/testAccountEntryAndSignUpForm \
    -only-testing:AgentBabyUITests/AccountTests/testGoogleSignInCanBeCancelled \
    -only-testing:AgentBabyUITests/CareFlowTests/testCaptureRecoveryKeepsDetailsAndStopsSensors \
    -only-testing:AgentBabyUITests/LocalPipModelTests/testBundledModelCanLogCareOnSend \
    test > "$work/debug-xcode.log" 2>&1 || debug_status=$?
if [[ $debug_status != 0 ]]; then
    echo "Debug UI verification failed. See $work/debug-xcode.log" >&2
    exit "$debug_status"
fi

actual_bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$derived/Build/Products/Debug-iphonesimulator/AgentBaby.app/Info.plist")
if [[ $actual_bundle_id != "$app_bundle_id" ]]; then
    echo "Debug build bundle ID mismatch: expected $app_bundle_id, got $actual_bundle_id" >&2
    exit 1
fi

predicate='subsystem == "com.agentbaby.ios.health" AND category == "event"'
xcrun simctl spawn "$device" log show --start "$debug_start" --predicate "$predicate" --style compact > "$work/debug-health.log"
grep 'op=accountSignIn .*stage=finished outcome=cancelled' "$work/debug-health.log"
timing_status=0
python3 - "$work/debug-health.log" <<'PYTHON' || timing_status=$?
import csv
import re
import sys
from pathlib import Path

events = {}
sequences = {}
for line in Path(sys.argv[1]).read_text().splitlines():
    match = re.search(r'AgentBaby\[(\d+):\S+\].*op=(turn|replay) id=(\d+) stage=(\S+) outcome=(\S+) ms=([\d.]+)', line)
    if match:
        pid, operation, turn, stage, outcome, milliseconds = match.groups()
        key = (pid, operation, turn)
        events.setdefault(key, {})[(stage, outcome)] = float(milliseconds)
        sequences.setdefault(key, []).append((stage, outcome))
stages = [
    ("submit", "started"), ("feedbackRow", "success"), ("provider", "success"), ("validation", "success"),
    ("write", "committed"), ("applied", "success"), ("replyRow", "success"), ("finished", "success"),
]
matched = [event for event in events.values() if all(stage in event for stage in stages)
           and not any(stage in ("generation", "modelLoad") for stage, outcome in event)]
if len(matched) < 3:
    sys.exit(f"Expected three correlated successful turns. Found {len(matched)}.")
replays = [sequence for (_, operation, _), sequence in sequences.items()
           if operation == "replay" and ("finished", "success") in sequence]
if not replays or any(("validation", "success") not in sequence or ("write", "committed") not in sequence
                      or sequence.index(("validation", "success")) >= sequence.index(("write", "committed"))
                      for sequence in replays):
    sys.exit("Expected successful replay validation before its committed write.")
print(f"Verified validation before commit for {len(replays)} replay(s).", file=sys.stderr)
writer = csv.writer(sys.stdout, lineterminator="\n")
writer.writerow(["submit-to-feedback ms", "provider ms", "validation ms", "write ms", "apply ms", "submit-to-reply ms"])
for event in matched:
    writer.writerow([event[stage] for stage in stages[1:-1]])
PYTHON

release_start=$(date '+%Y-%m-%d %H:%M:%S')
xcodebuild "${options[@]}" -configuration Release -resultBundlePath "$work/release.xcresult" \
    -only-testing:AgentBabyUITests/ObservabilityTests/testReleasePrivacy test > "$work/release-xcode.log" 2>&1
actual_bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$derived/Build/Products/Release-iphonesimulator/AgentBaby.app/Info.plist")
if [[ $actual_bundle_id != "$app_bundle_id" ]]; then
    echo "Release build bundle ID mismatch: expected $app_bundle_id, got $actual_bundle_id" >&2
    exit 1
fi
release_executable="$derived/Build/Products/Release-iphonesimulator/AgentBaby.app/AgentBaby"
if nm "$release_executable" | grep -E 'DebugActivity|PipTraceLog' > "$work/unexpected-release-symbols.log"; then
    echo 'Detailed diagnostic symbols were present in Release.' >&2
    exit 1
fi
xcrun simctl spawn "$device" log show --start "$release_start" --predicate "$predicate" --style compact \
    > "$work/release-health.log"
grep 'op=app .*stage=launch ' "$work/release-health.log"
grep 'op=turn .*stage=submit ' "$work/release-health.log"
grep 'op=turn .*stage=write outcome=committed ' "$work/release-health.log"
if grep -E 'OBS_PRIVATE_PROMPT_SENTINEL|PRIVATE_SQL_ERROR_MARKER' "$work/release-health.log"; then
    echo 'A synthetic private marker leaked to Release health events.' >&2
    exit 1
fi
if [[ $debug_status != 0 || $timing_status != 0 ]]; then
    echo "Debug UI status $debug_status, correlated timing status $timing_status. See $work." >&2
    exit 1
fi
echo "Passed observability verification in $work"
