"""Check static Siri descriptions and translations before archiving (ASC 90626)."""
import json
import re
from pathlib import Path

app = Path(__file__).resolve().parents[1] / "LH2GPX"
catalog = json.loads((app / "Localizable.xcstrings").read_text())["strings"]
count = 0
for source in app.rglob("*.swift"):
    for key in re.findall(r'IntentDescription\s*\(\s*"([^"]+)"', source.read_text()):
        count += 1
        translations = catalog.get(key, {}).get("localizations", {})
        texts = {lang: entry.get("stringUnit", {}).get("value", "")
                 for lang, entry in translations.items()}
        texts["source"] = key
        for lang, text in texts.items():
            if "apple" in text.casefold():
                raise SystemExit(f"ASC 90626 in {source.name} ({lang}): {text}")
if not count:
    raise SystemExit("Keine statischen Intent-Beschreibungen gefunden")
print(f"{count} Intent-Beschreibungen samt Übersetzungen geprüft")
