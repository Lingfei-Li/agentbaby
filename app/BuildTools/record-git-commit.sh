#!/bin/sh
set -eu

commit_file=$2

# Source exports can be built without a Git checkout.
if revision=$(/usr/bin/git -C "$1" show -s --no-show-signature --no-notes --format='%H%n%cI' HEAD 2>/dev/null); then
    branch=$(/usr/bin/git -C "$1" branch --show-current 2>/dev/null) || branch=
    printf '%s\n%s\n' "$revision" "${branch:-HEAD}" > "$commit_file"
else
    : > "$commit_file"
fi
