#!/bin/bash
# Xcode may launch a new simulator before it has installed the app.
set -eu
device=$1
bundle_id=$2
src=$(cd "$(dirname "$0")" && pwd)
for ((attempt=0; attempt<90; attempt++)); do
    if xcrun simctl get_app_container "$device" "$bundle_id" data >/dev/null 2>&1; then
        exec "$src/start.sh" "$device" "$bundle_id"
    fi
    sleep 1
done
