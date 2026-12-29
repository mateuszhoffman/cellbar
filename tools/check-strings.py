#!/usr/bin/env python3
"""Fails when a text in the app has no translation, or a translation has no text. Run by check.sh after the build.

Usage: check-strings.py CATALOGUE FOLDER_WITH_STRINGSDATA
"""
import json, pathlib, re, subprocess, sys, tempfile

catalogue, built = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
data = [str(path) for path in built.rglob("*.stringsdata")]
known = json.loads(catalogue.read_text())["strings"]
languages = sorted({language for text in known.values() for language in text.get("localizations", {})} - {"en"})

# Xcode's own tool adds what the compiler found in the code to an empty catalogue: exactly the texts in use.
with tempfile.TemporaryDirectory() as folder:
    copy = pathlib.Path(folder) / catalogue.name
    copy.write_text(json.dumps({"sourceLanguage": "en", "strings": {}, "version": "1.0"}))
    subprocess.run(["xcrun", "xcstringstool", "sync", str(copy), "--stringsdata", *data], check=True)
    used = json.loads(copy.read_text())["strings"]

def arguments(text):
    return sorted(re.findall(r"%(?:\d+\$)?(@|lld)", text))

problems = [] if len(used) > 50 else [f"only {len(used)} texts found in {built}: was the app built?"]
problems += [f"not in the catalogue: {key!r}" for key in used if key not in known]
problems += [f"no longer used: {key!r}" for key in known if key not in used]
for key, text in known.items():
    for language in languages:
        entry = text["localizations"].get(language, {})
        unit = entry.get("stringUnit", {})
        if unit.get("state") != "translated" or not unit.get("value"):
            problems.append(f"no {language}: {key!r}")
        elif "substitutions" not in entry and arguments(unit["value"]) != arguments(key):
            problems.append(f"{language} has other values in it: {key!r}")
for problem in problems:
    print("error:", problem)
print(f"{len(used)} texts, languages: en {' '.join(languages)}")
sys.exit(bool(problems))
