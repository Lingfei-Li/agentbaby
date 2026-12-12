#!/usr/bin/env python3
"""Verify bundled copy and Swift compiler extraction across supported languages."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "app" / "AgentBaby"
LANGUAGES = {"en", "es", "zh-Hans", "zh-Hant"}
BUNDLE_LABELS = {"CFBundleDisplayName"}
PERMISSIONS = {"NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"}
PLACEHOLDER = re.compile(r"%(?:([1-9][0-9]*)\$)?(?:[-+ #0']*)(?:[0-9]+)?(?:\.[0-9]+)?(hh|h|ll|l|L|z|t|j)?([@diuoxXfFeEgGaAcsp])|%%")


def placeholders(value):
    result = Counter()
    next_index = 1
    for match in PLACEHOLDER.finditer(value):
        if match[0] == "%%":
            continue
        index, size, kind = match.groups()
        result[(int(index) if index else next_index, (size or "") + kind)] += 1
        next_index += 1
    return result


def localized_values(localization):
    if "stringUnit" in localization:
        return [localization["stringUnit"]]
    variants = localization["variations"]["plural"]
    if "other" not in variants:
        raise KeyError("plural variants require other")
    return [item["stringUnit"] for item in variants.values()]


def keys_from_catalog(path, errors):
    catalog = json.loads(path.read_text())["strings"]
    for key, entry in catalog.items():
        locations = entry.get("localizations", {})
        if set(locations) != LANGUAGES:
            errors.append(f"{path.name}: {key!r} must cover {', '.join(sorted(LANGUAGES))}")
            continue
        for language, location in locations.items():
            try:
                values = localized_values(location)
            except KeyError as error:
                errors.append(f"{language} {key!r}: {error}")
                continue
            for unit in values:
                value = unit.get("value", "")
                if unit.get("state") != "translated" or not value.strip():
                    errors.append(f"{language} {key!r}: empty or unreviewed catalog entry")
                if placeholders(value) != placeholders(key):
                    errors.append(f"{language} {key!r}: mismatched format arguments in {value!r}")
    return catalog.keys()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--swift-extraction", type=Path, help="Xcode target Objects-normal directory")
    args = parser.parse_args()
    errors = []
    keys = keys_from_catalog(APP / "Localizable.xcstrings", errors)
    permissions = keys_from_catalog(APP / "InfoPlist.xcstrings", errors)
    if not PERMISSIONS <= permissions:
        errors.append(f"Missing permission descriptions: {sorted(PERMISSIONS - permissions)}")
    if not BUNDLE_LABELS <= permissions:
        errors.append(f"Missing bundle labels: {sorted(BUNDLE_LABELS - permissions)}")

    dynamic = set()
    for path in (APP / "pip-tools.json", ROOT / "mle/llm/skills/pip-skills.json"):
        for capability in json.loads(path.read_text()):
            dynamic.update((capability["name"], capability["description"]))
            dynamic.update(example["message"] for example in capability.get("examples", ()))
    if dynamic - keys:
        errors.append(f"Missing bundled capability copy: {sorted(dynamic - keys)}")

    extracted = set()
    if args.swift_extraction:
        for path in args.swift_extraction.rglob("*.stringsdata"):
            data = json.loads(path.read_text())
            extracted.update(item["key"] for item in data["tables"].get("Localizable", []))
        if not extracted:
            errors.append(f"Swift emitted no localization metadata in {args.swift_extraction}")
        if extracted - keys:
            errors.append(f"Missing compiler-extracted copy: {sorted(extracted - keys)}")

    if errors:
        raise SystemExit("\n".join(errors))
    print(f"Localization coverage passed for {len(keys)} catalog keys, {len(PERMISSIONS)} permissions, {len(BUNDLE_LABELS)} bundle labels, "
          f"{len(dynamic)} bundled labels, and {len(extracted)} compiler-extracted keys in all four languages.")


if __name__ == "__main__":
    main()
