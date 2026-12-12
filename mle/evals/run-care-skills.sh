#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
artifacts="$PWD/app/LocalModel/Artifacts"
framework="$artifacts/llama.xcframework/macos-arm64_x86_64"
if [ "$#" -eq 1 ]; then
  resources=$1
  ln -s "$resources/SmolLM2-360M-Instruct-Q4_K_M.gguf" "$work/"
  cp "$resources/pip-tools.json" "$resources/pip-skills.json" "$resources/sample-care-week.json" "$work/"
else
  ln -s "$artifacts/SmolLM2-360M-Instruct-Q4_K_M.gguf" "$work/"
  cp app/AgentBaby/pip-tools.json mle/llm/skills/pip-skills.json app/AgentBaby/sample-care-week.json "$work/"
fi
test -f "$work/SmolLM2-360M-Instruct-Q4_K_M.gguf"
xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  -enable-bare-slash-regex -F "$framework" -framework llama -Xlinker -rpath -Xlinker "$framework" \
  app/AgentBaby/Care.swift app/AgentBaby/CareDatabase.swift app/AgentBaby/SampleCareWeek.swift \
  app/AgentBaby/PipReplyProvider.swift app/AgentBaby/PipConversation.swift \
  app/AgentBaby/PipCapabilityCatalog.swift app/AgentBaby/LocalPipModel.swift \
  app/AgentBaby/LLMInference.swift app/AgentBaby/PipToolAgent.swift \
  app/AgentBaby/PipAppHelp.swift app/AgentBaby/PipReminderCommand.swift \
  mle/evals/CareSkillChecks.swift mle/evals/CapabilityChecks.swift mle/evals/TrackSafetyChecks.swift \
  mle/evals/PipToolAgentChecks.swift \
  -o "$work/check"
"$work/check"
