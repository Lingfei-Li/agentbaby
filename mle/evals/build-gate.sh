#!/bin/bash
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/../.."

resources=$1
stamp=$2
extraction=$3
python3 app/BuildTools/check-localizations.py --swift-extraction "$extraction"
fingerprint() {
    {
        printf '%s\n' "$(uname -m)" "$(xcodebuild -version)" "${TOOLCHAINS:-default}"
        shasum -a 256 app/AgentBaby.xcodeproj/project.pbxproj app/LocalModel/prepare.sh \
            app/AgentBaby/{AgentBabyApp,Care,CareDatabase,HealthDiagnostics,Localization,LocalizedCareInput,SampleCareWeek}.swift \
            app/AgentBaby/{Localizable,InfoPlist}.xcstrings app/BuildTools/check-localizations.py app/AgentBaby/Pip*.swift app/AgentBaby/DevPip*.swift \
            mle/evals/*.swift mle/evals/*.sh \
            "$resources"/{SmolLM2-360M-Instruct-Q4_K_M.gguf,pip-tools.json,pip-skills.json,sample-care-week.json}
        find app/LocalModel/Artifacts/llama.xcframework -type f -print | sort | while IFS= read -r file; do
            shasum -a 256 "$file"
        done
    } | shasum -a 256 | cut -d ' ' -f 1
}

current=$(fingerprint)
if [[ -f "$stamp" && "$(cat "$stamp")" == "$current" ]]; then
    echo 'Pip build gates already passed for these exact inputs.'
    exit 0
fi

echo 'Running required Pip model and Track write-safety gates.'
if ! bash mle/evals/run-care-skills.sh "$resources"; then
    echo 'error: Pip regression gate failed. See the failed checks above.' >&2
    exit 1
fi
if [[ "$(fingerprint)" != "$current" ]]; then
    echo 'error: Pip build inputs changed while the regression gate was running. Build again.' >&2
    exit 1
fi
mkdir -p "$(dirname "$stamp")"
pending=$(mktemp "$stamp.XXXXXX")
printf '%s\n' "$current" > "$pending"
mv -f "$pending" "$stamp"
