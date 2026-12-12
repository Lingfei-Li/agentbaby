#!/bin/sh
set -eu

commit_file=$2

# Source exports can be built without a Git checkout.
revision=$(/usr/bin/git -C "$1" show -s --no-show-signature --no-notes --format='%H%n%cI' HEAD 2>/dev/null) || revision=
printf '%s\n' "$revision" > "$commit_file"
