#!/bin/bash
# Run after installing the Debug app on the selected simulator.
set -euo pipefail
device=${1:-booted}
src=$(cd "$(dirname "$0")" && pwd)
container=$(xcrun simctl get_app_container "$device" com.agentbaby.ios data)
cache="$container/Library/Caches/simulator-capture.json"
bundle="$HOME/Library/Application Support/agentbaby/SimulatorCapture.app"
exe="$bundle/Contents/MacOS/SimulatorCapture"
mkdir -p "$bundle/Contents/MacOS" "$(dirname "$cache")"
sources=("$src/main.swift" "$src/Microphone.swift" "$src/../AgentBaby/SimulatorVoiceUpdate.swift")
for source in "${sources[@]}" "$src/Info.plist"; do
    if [[ ! -x "$exe" || "$source" -nt "$exe" ]]; then
        MACOSX_DEPLOYMENT_TARGET=26.0 xcrun --sdk macosx swiftc "${sources[@]}" -o "$exe"
        cp "$src/Info.plist" "$bundle/Contents/"
        codesign --force --sign - "$bundle"
        break
    fi
done
rm -f "$cache"
simroot=${container%/data/Containers/*}
marker="$(dirname "$bundle")/capture-${simroot##*/}.token"
open -n -g "$bundle" --args "$cache" "$marker"
for ((i=0; i<50; i++)); do
    [[ -s "$cache" ]] && break
    sleep .1
done
[[ -s "$cache" ]] || { echo "Capture bridge failed to start." >&2; exit 1; }
echo "Capture bridge ready. Tap the star in Track."
