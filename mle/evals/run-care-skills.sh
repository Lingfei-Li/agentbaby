#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
artifacts="$PWD/app/LocalModel/Artifacts"
framework="$artifacts/llama.xcframework/macos-arm64_x86_64"
ln -s "$artifacts/SmolLM2-360M-Instruct-Q4_K_M.gguf" "$work/"
cp app/AgentBaby/pip-tools.json mle/llm/skills/pip-skills.json "$work/"
swiftc -enable-bare-slash-regex -F "$framework" -framework llama -Xlinker -rpath -Xlinker "$framework" \
  app/AgentBaby/Care.swift app/AgentBaby/SampleCareWeek.swift app/AgentBaby/PipReplyProvider.swift \
  app/AgentBaby/PipCapabilityCatalog.swift app/AgentBaby/LocalPipModel.swift mle/evals/CareSkillChecks.swift \
  -o "$work/check"
"$work/check"
