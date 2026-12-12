#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

if [[ $(uname -s) != Darwin ]]; then
    echo 'The bundled iOS model requires macOS with Xcode.' >&2
    exit 1
fi
command -v python3 >/dev/null
sdk=$(xcrun --sdk macosx --show-sdk-path)
version=$(xcrun xcodebuild -version)
artifacts="$PWD/app/LocalModel/Artifacts"
framework="$artifacts/llama.xcframework/macos-arm64_x86_64"
weights="$artifacts/SmolLM2-360M-Instruct-Q4_K_M.gguf"
if [[ ! -d "$framework/llama.framework" || ! -f "$weights" ]]; then
    app/LocalModel/prepare.sh
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ln -s "$weights" "$work/"
cp app/AgentBaby/{pip-tools.json,sample-care-week.json} mle/llm/skills/pip-skills.json "$work/"
ruby -ryaml -rjson -e '
  spec = YAML.safe_load(File.read(ARGV.fetch(0)))
  path = "/v1/agent/turns"
  operation = spec.fetch("paths").fetch(path).fetch("post")
  schema_ref = operation.fetch("requestBody").fetch("content").fetch("application/json").fetch("schema").fetch("$ref")
  schema = schema_ref.delete_prefix("#/").split("/").reduce(spec) { |node, key| node.fetch(key) }
  models = schema.fetch("properties").fetch("model").fetch("enum")
  server = operation.fetch("servers").map { |entry| entry.fetch("url") }.find { |url| !url.include?("{") }
  abort "The buffered Dev API endpoint is missing" unless server
  puts JSON.generate(endpoint: server + path, models: models)
' doc/engineering/openapi.yaml > "$work/dev-turn-api.json"
sources=(
    app/AgentBaby/{Care,CareDatabase,HealthDiagnostics,SampleCareWeek}.swift
    app/AgentBaby/{PipReplyProvider,PipConversation,PipCapabilityCatalog,LocalPipModel,PipTrace}.swift
    tools/agent-playground/{Playground,DevGateway}.swift
)
printf '%s\n' "$version"
xcrun --sdk macosx swiftc -sdk "$sdk" -D PIP_PLAYGROUND -enable-bare-slash-regex \
    -F "$framework" -framework llama -Xlinker -rpath -Xlinker "$framework" \
    "${sources[@]}" -o "$work/playground"
python3 -u tools/agent-playground/server.py "$work/playground" "$work/state" "$@"
