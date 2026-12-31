#!/usr/bin/env python3
"""Verify A.V.I.R.A. iOS localization completeness and consistency."""
import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXPECTED_LANGS = ["en", "es", "fr", "de", "ja", "zh-Hans"]

errors = []

# 1. Check Info.plist CFBundleLocalizations
plist_path = ROOT / "ios/AVIRA/Info.plist"
with open(plist_path, "rb") as f:
    plist = plistlib.load(f)
plist_langs = plist.get("CFBundleLocalizations", [])
if sorted(plist_langs) != sorted(EXPECTED_LANGS):
    errors.append(f"Info.plist CFBundleLocalizations mismatch: {plist_langs} != {EXPECTED_LANGS}")

# 2. Check project.pbxproj knownRegions
pbx_path = ROOT / "ios/AVIRA.xcodeproj/project.pbxproj"
pbx_text = pbx_path.read_text(encoding="utf-8")
m = re.search(r"knownRegions\s*=\s*\(([^)]+)\)", pbx_text)
if not m:
    errors.append("project.pbxproj missing knownRegions")
else:
    regions = [r.strip().strip(",").strip('"') for r in m.group(1).splitlines() if r.strip()]
    for lang in EXPECTED_LANGS:
        if lang not in regions:
            errors.append(f"project.pbxproj knownRegions missing '{lang}' (found: {regions})")

# 3. Check Localizable.xcstrings completeness
xcstrings_path = ROOT / "ios/AVIRA/Localizable.xcstrings"
catalog = json.loads(xcstrings_path.read_text(encoding="utf-8"))
if catalog.get("sourceLanguage") != "en":
    errors.append(f"Localizable.xcstrings sourceLanguage must be 'en', got {catalog.get('sourceLanguage')}")

strings = catalog.get("strings", {})
if not strings:
    errors.append("Localizable.xcstrings has no string entries")

for key, entry in strings.items():
    locs = entry.get("localizations", {})
    for lang in EXPECTED_LANGS:
        if lang not in locs:
            errors.append(f"Key '{key}' missing localization for '{lang}'")
            continue
        loc = locs[lang]
        if "stringUnit" in loc:
            val = loc["stringUnit"].get("value", "")
            if not isinstance(val, str) or not val.strip():
                errors.append(f"Key '{key}' has empty translation for '{lang}'")
        elif "variations" in loc and "plural" in loc["variations"]:
            plural = loc["variations"]["plural"]
            other_val = plural.get("other", {}).get("stringUnit", {}).get("value", "")
            if not other_val.strip():
                errors.append(f"Plural key '{key}' missing 'other' value for '{lang}'")
        else:
            errors.append(f"Key '{key}' has invalid localization structure for '{lang}'")

# 4. Scan ios/AVIRA/*.swift for unlocalized custom button/header titles or toast literals
swift_dir = ROOT / "ios/AVIRA"
unlocalized_patterns = [
    (r'(?:AVIRASectionHeader|AVIRAPrimaryButton|AVIRAGhostButton|AVIRAPrimaryButtonLabel|AVIRAGhostButtonLabel)\(title:\s*"[^"]+"', "custom UI title literal"),
    (r'showToast\("[^"]+"\)', "unlocalized showToast literal"),
]
for swift_file in sorted(swift_dir.glob("*.swift")):
    text = swift_file.read_text(encoding="utf-8")
    for idx, line in enumerate(text.splitlines(), 1):
        for pat, desc in unlocalized_patterns:
            if re.search(pat, line):
                errors.append(f"{swift_file.name}:{idx}: {desc}: {line.strip()}")

if errors:
    print(f"Localization check FAILED with {len(errors)} error(s):")
    for e in errors[:50]:
        print("  -", e)
    sys.exit(1)

print(f"Localization check PASSED: {len(strings)} keys x {len(EXPECTED_LANGS)} languages ({', '.join(EXPECTED_LANGS)}), 0 unlocalized custom UI literals.")
