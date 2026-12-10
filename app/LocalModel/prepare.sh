#!/bin/bash
# Fetch public build inputs once. The app reads both artifacts from its bundle.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Artifacts
cache="${PIP_ARTIFACT_CACHE:-$HOME/Library/Caches/agentbaby-model}"
mkdir -p "$cache"
tmp=$(mktemp -d "$cache/prepare.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fetch() {
    local file=$1 url=$2 expected=$3
    if [[ -f "$cache/$file" && "$(shasum -a 256 "$cache/$file" | cut -d' ' -f1)" == "$expected" ]]; then return; fi
    curl --fail --location --retry 3 "$url" --output "$tmp/$file"
    test "$(shasum -a 256 "$tmp/$file" | cut -d' ' -f1)" = "$expected" || { echo "Checksum mismatch: $file" >&2; exit 1; }
    mv "$tmp/$file" "$cache/$file"
}
runtime=llama-b5046-xcframework.zip
model=SmolLM2-360M-Instruct-Q4_K_M.gguf
fetch "$runtime" "https://github.com/ggml-org/llama.cpp/releases/download/b5046/$runtime" c19be78b5f00d8d29a25da41042cb7afa094cbf6280a225abe614b03b20029ab
fetch "$model" "https://huggingface.co/bartowski/SmolLM2-360M-Instruct-GGUF/resolve/7be6f65f1db715fe5dc5a4634c0d459b4eed42ec/$model" 2fa3f013dcdd7b99f9b237717fa0b12d75bbb89984cc1274be1471a465bac9c2
ditto -x -k "$cache/$runtime" "$tmp/runtime"
ditto "$tmp/runtime/build-apple/llama.xcframework" Artifacts/llama.xcframework
cp -p "$cache/$model" "Artifacts/$model"
echo "Local inference runtime and weights are ready for Xcode."
