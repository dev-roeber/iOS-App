"""Read-only LH2GPX 2.0 preflight. Optional cktool text exports: development production."""
import plistlib
import re
import sys
from pathlib import Path
from xml.etree import ElementTree

root = Path(__file__).resolve().parents[1]
app = root / "LH2GPX"
project = root / "LH2GPX.xcodeproj"
bundle = "de.roeber.LH2GPXWrapper"
container = "iCloud." + bundle
models = ("Day", "Track", "Visit")


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def fields(path):
    text = Path(path).read_text().replace('"', '')
    result = {}
    for model in models:
        record = "CD_" + model
        block = re.search(r'RECORD\s+TYPE\s+' + record + r'\s*\((.*?)\)\s*;', text, re.S)
        require(block, f"{path}: {record} fehlt oder Format unbekannt")
        entries = re.findall(r'(?m)^\s*(CD_\w+)\s+((?:LIST\s+OF\s+)?\w+)', block[1])
        require(entries, f"{path}: {record} ohne erkennbare Felder")
        for key, kind in entries:
            result[record + "." + key] = " ".join(kind.split())
    return result


settings = (project / "project.pbxproj").read_text()
release = [s for s in settings.split("buildSettings = {")[1:]
           if "name = Release;" in s.split("};", 2)[1] and ("PRODUCT_BUNDLE_IDENTIFIER = " + bundle + ";") in s.split("};")[0]]
require(len(release) == 1, "Release-Konfiguration nicht eindeutig")
for item in ("PRODUCT_BUNDLE_IDENTIFIER = " + bundle, "MARKETING_VERSION = 2.0",
             "CLOUDKIT_ENVIRONMENT = Production", "CODE_SIGN_ENTITLEMENTS = LH2GPX/LH2GPX.entitlements"):
    require(item + ";" in release[0].split("};")[0], "Release prüfen: " + item)
scheme = ElementTree.parse(project / "xcshareddata/xcschemes/LH2GPXWrapper.xcscheme")
require(scheme.find("ArchiveAction").get("buildConfiguration") == "Release", "Archive-Konfiguration")
ent = plistlib.loads((app / "LH2GPX.entitlements").read_bytes())
require(container in ent["com.apple.developer.icloud-container-identifiers"]
        and "CloudKit" in ent["com.apple.developer.icloud-services"], "CloudKit-Entitlements")
store = (app / "Services/DataStore.swift").read_text()
require(f'cloudKitContainerID = "{container}"' in store, "Container-ID")
for file in ("DataStore", "CloudKitSchema"):
    code = (app / f"Services/{file}.swift").read_text()
    require(all(model + ".self" in code for model in models), file + ": Modell fehlt")
print("2.0 Release-Konfiguration und CloudKit-Referenzen geprüft")
if len(sys.argv) == 1:
    print("Production-Schema ungeprüft. Optional zwei cktool-Textdateien angeben.")
elif len(sys.argv) == 3:
    dev, prod = map(fields, sys.argv[1:])
    missing = [k for k in dev if dev[k] != prod.get(k)]
    require(not missing, "Fehlende oder abweichende Production-Felder: " + ", ".join(missing))
    print(f"{len(dev)} Development-Felder mit gleichem Basistyp in Production gefunden")
else:
    raise SystemExit("check_release.py [development.ckdb production.ckdb]")
