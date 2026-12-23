#!/usr/bin/env python3
"""Catches App Intent texts that App Store Connect rejects after the upload.

Apple refuses an iOS build while processing it (ITMS-90626 "Invalid Siri Support") when an
App Intent's metadata – title, description, parameter texts, display representations, App
Shortcut phrases – contains the word "Apple" (e.g. "Apple Health"). The upload itself
succeeds, so without this check the build silently never reaches TestFlight.

Scans the Swift files that import AppIntents, plus AppShortcuts.xcstrings and the
translations of those texts in Localizable.xcstrings. Exit 1 lists every offending text.

  python3 scripts/ci/intent_lint.py
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ["App/Sources", "Shared", "Watch/Sources", "Widgets", "WatchWidgets"]
CATALOGS = ["App/Resources/Localizable.xcstrings", "App/Resources/AppShortcuts.xcstrings"]
FORBIDDEN = re.compile(r"\bapple\b", re.IGNORECASE)

# Lines that carry intent metadata (the literal on the line is what Siri and Shortcuts show).
METADATA = re.compile(
    r"IntentDescription\(|LocalizedStringResource|DisplayRepresentation|@Parameter\(|"
    r"\b(title|description|phrases|shortTitle|categoryName|searchKeywords|requestValueDialog)\s*[:=]|"
    r"AppShortcut\(|Summary\(|\"\s*\(\s*\.applicationName\s*\)|\.applicationName"
)
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')


def strip_comment(line: str) -> str:
    """Drops a // comment that is not inside a string literal."""
    in_string = False
    i = 0
    while i < len(line):
        c = line[i]
        if c == "\\" and in_string:
            i += 2
            continue
        if c == '"':
            in_string = not in_string
        elif not in_string and line.startswith("//", i):
            return line[:i]
        i += 1
    return line


def intent_literals():
    found = []
    for folder in SOURCES:
        for path in sorted((ROOT / folder).rglob("*.swift")):
            text = path.read_text(encoding="utf-8")
            if "import AppIntents" not in text:
                continue
            for number, raw in enumerate(text.splitlines(), 1):
                line = strip_comment(raw)
                if line.lstrip().startswith(("///", "*")) or not METADATA.search(line):
                    continue
                for literal in LITERAL.findall(line):
                    found.append((path.relative_to(ROOT), number, literal))
    return found


def catalog_values(catalog: dict, key: str):
    entry = catalog.get("strings", {}).get(key) or {}
    for language, loc in (entry.get("localizations") or {}).items():
        unit = (loc.get("stringUnit") or {}).get("value")
        if unit:
            yield language, unit
        for variation in json.dumps(loc.get("variations") or {}, ensure_ascii=False).split('"value": "')[1:]:
            yield language, variation.split('"')[0]


def main() -> int:
    problems = []
    literals = intent_literals()
    catalogs = {}
    for name in CATALOGS:
        path = ROOT / name
        if path.exists():
            catalogs[name] = json.loads(path.read_text(encoding="utf-8"))

    for path, number, literal in literals:
        if FORBIDDEN.search(literal):
            problems.append(f"{path}:{number}: \"{literal}\"")
        for name, catalog in catalogs.items():
            for language, value in catalog_values(catalog, literal):
                if FORBIDDEN.search(value):
                    problems.append(f"{name} [{language}] for \"{literal}\": \"{value}\"")

    shortcuts = catalogs.get("App/Resources/AppShortcuts.xcstrings", {})
    for key in shortcuts.get("strings", {}):
        if FORBIDDEN.search(key):
            problems.append(f"AppShortcuts.xcstrings phrase: \"{key}\"")
        for language, value in catalog_values(shortcuts, key):
            if FORBIDDEN.search(value):
                problems.append(f"AppShortcuts.xcstrings [{language}] \"{key}\": \"{value}\"")

    if problems:
        print("App Intent texts must not contain \"Apple\" – App Store Connect rejects the iOS build (ITMS-90626):")
        for problem in sorted(set(problems)):
            print(f"  {problem}")
        print("Say e.g. \"the Health app\" instead of \"Apple Health\".")
        return 1
    print(f"App Intent texts OK ({len(literals)} texts checked).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
