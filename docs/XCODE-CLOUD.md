# LH2GPX 2.0 – Build und TestFlight über GitHub + Xcode Cloud

Aufteilung:
- **GitHub Actions** (`.github/workflows/ci.yml`): bei Push auf `main` und `claude/*-wip` sowie PRs Core-Tests (Linux, Swift 6.2) und Simulator-Build (Xcode 27.2). WIP ist keine TestFlight-Auslieferung.
- **Xcode Cloud**: archiviert, signiert, lädt nach TestFlight hoch.

Im Repo ist alles vorbereitet: Shared Scheme `LH2GPX`, `ci_scripts/` neben `LH2GPX.xcodeproj` (Build-Nummer, CloudKit-Umschalter, „Was testen?“-Text aus den Commits), Export-Compliance (`ITSAppUsesNonExemptEncryption = NO`), keine externen Pakete.

## 1. GitHub-Zugriff prüfen (einmalig, Web)

1. https://github.com/settings/installations → „Xcode Cloud“ → Configure → Repository access: `dev-roeber/iOS-App` muss enthalten sein.
2. App Store Connect → Apps → LH2GPX → Xcode Cloud → Settings → Repositories: Repo erscheint als verbunden. Wenn nicht: dort neu verbinden. (Das Repo wurde umbenannt bzw. verschoben, daher kann die alte Verbindung hängen.)

## 2. Workflow anlegen (Web, App Store Connect)

App Store Connect → Apps → LH2GPX → Xcode Cloud → Manage Workflows → „+“.
Das geht im Web, weil das Xcode-Cloud-Produkt von der 1.x schon existiert. Ist „Create Workflow“ ausgegraut oder fehlt das Produkt, muss der erste Workflow einmalig in Xcode auf einem Mac angelegt werden (Product → Xcode Cloud → Create Workflow), danach geht alles im Web.

| Bereich | Einstellung |
|---|---|
| General | Name „TestFlight“, Projekt `LH2GPX.xcodeproj` (nicht mehr `wrapper/…`) |
| Environment | Xcode: Latest Release (27.2 laut aktueller CI), macOS: Latest. |
| Start Conditions | Branch Changes, Branch `claude/lh2gpx-v2` (nach dem Merge: `main`) |
| Actions | Archive, Plattform iOS, Scheme `LH2GPXWrapper` (Hilfsschema, siehe unten), Deployment Preparation „TestFlight (Internal Testing Only)“ |
| Post-Actions | TestFlight Internal Testing → Gruppe aus 3. |

Hinweis Schema: Die Auswahl im Web zeigt nur Schemata aus `main` (noch 1.x). Darum enthält das neue Projekt ein gleichnamiges Schema `LH2GPXWrapper`, das die neue App baut. Nach dem Merge von PR #49 auf `LH2GPX` umstellen und das Hilfsschema löschen.

Den alten 1.x-Workflow deaktivieren oder löschen: Er zeigt auf `wrapper/`, das gibt es nicht mehr.

## 3. TestFlight-Gruppe (Web)

App Store Connect → LH2GPX → TestFlight → Internal Testing → „+“ → Gruppe „Intern“, dich hinzufügen, „Automatic Distribution“ an. Auf dem iPhone die TestFlight-App installieren.

## 4. CloudKit-Schema nach Production (einmalig, MacBook)

TestFlight-Builds nutzen Production; dort gibt es das Schema erst nach dem Deploy, sonst kein Sync.
Ein TestFlight-Build kann das Schema nicht selbst anlegen (Production erlaubt das nicht, und ein umgeschaltetes Entitlement bricht den Export in Xcode Cloud).

1. Auf dem MacBook: Branch auschecken, `LH2GPX.xcodeproj` öffnen, iPhone anschließen, ⌘R (Debug = Development-Umgebung).
2. In der App: Mehr → „CloudKit-Schema anlegen“ → warten auf „Schema angelegt“.
3. https://icloud.developer.apple.com → CloudKit Database → `iCloud.de.roeber.LH2GPXWrapper` → Development → Record Types: `CD_Day`, `CD_Track`, `CD_Visit` vorhanden.
4. „Deploy Schema Changes…“ → Deploy.

Später gilt: Modelländerungen nur additiv, vor jedem Release mit neuen Feldern Schritte 1–4 wiederholen.

## 5. Build-Nummern

`ci_pre_xcodebuild.sh` setzt `CURRENT_PROJECT_VERSION` auf die Xcode-Cloud-Buildnummer. Der Zähler läuft pro Produkt weiter, liegt also über den 1.x-Nummern. Die Version (2.0) steht als `MARKETING_VERSION` im Projekt; für 2.1 dort ändern.

## 6. LH2GPX 2.0 · Release-Vorbereitung 14.12.2026

Build 322 laut Übergabe intern verarbeitet. Bei „Internal Testing Only“ ist ein neues Archiv erforderlich. In Xcode Cloud einen separaten manuellen Workflow für `claude/lh2gpx-v2` vorbereiten. Scheme LH2GPXWrapper, Archive Release, Deployment Preparation „App Store Connect“, automatischen Uploadstatus kontrollieren. Keine automatische Einreichung. Bestehenden internen Workflow erhalten. Buildnummer vom CI-Skript vergeben lassen. Nach Verarbeitung in App Store Connect Commit, Version 2.0, Bundle-ID, auswählbaren Build und manuelle Veröffentlichung prüfen.

### Prüfung vor Freigabe

- Aus dem Projektverzeichnis `python3 ci_scripts/check_release.py` ausführen. Das prüft Projektwerte, Scheme, Entitlements und Modellreferenzen. Im signierten Export zusätzlich CloudKit Production und Push production verifizieren.
- Aktuellen Development-Stand gemäß Abschnitt 4 zunächst nur bis Schritt 3 prüfen. Vor einem Deploy Änderungen in der Konsole einzeln prüfen. Für einen lesenden Vergleich auf dem autorisierten Mac in einem privaten temporären Ordner beide Schemata exportieren. Team und Container vorher bestätigen.

```sh
ROOT=$(git rev-parse --show-toplevel)
DIR=$(mktemp -d)
for ENVIRONMENT in development production; do
  xcrun cktool export-schema --team-id XAGR3K7XDJ --container-id iCloud.de.roeber.LH2GPXWrapper --environment "$ENVIRONMENT" --output-file "$DIR/$ENVIRONMENT.ckdb" || exit 1
done
python3 "$ROOT/ci_scripts/check_release.py" "$DIR/development.ckdb" "$DIR/production.ckdb"
```

Der Textvergleich prüft CD-Feldnamen und Basistypen der drei Modelle. Zusätzliche Production-Felder sind erlaubt. Indizes, Berechtigungen und tatsächlicher Sync erfordern separate Kontrolle. Kein automatischer Deploy. Mit Testdaten auf zwei Geräten Erstellen, Ändern und Löschen mit privatem iCloud-Sync prüfen. Upgrade von 1.0.1 separat absichern.

### Übergabe an die nächste KI

- PhotoService erhält die Display-Skalierung aus SwiftUI für Vorschaubilder und Vollbild. Auf 2× und 3× prüfen, auch mit eingeschränktem Fotozugriff und iCloud-Fotos.
- Phase 1 aus 1.x nur fachlich übernehmen. ImportService liest Google-Einträge schrittweise, GPX vollständig. ImportSection fordert manuelles Entpacken. Direkter ZIP-Import mit Größen- und CRC-Prüfung fehlt. TerrainMapView vereinfacht ab über 3.000 Punkten. Einzelpunkte, Linienbudget, 500.000 Punkte und Speicher auf Hardware nachprüfen. SwiftData mit PointCodec statt Übernahme der alten SQLite-Paginierung.
- Phase 2 bleibt offen. LocationRecorder schützt die lokale Aufzeichnungsdatei bis zur ersten Entsperrung. GPXExport übergibt Tracks und Aufenthalte. Vor Freigabe Schutzbedarf für Namen, Koordinaten, Zeiten und Endpunkte prüfen. App-Sperre, Sichtschutz, Zonen und getrennte Exportbestätigung aus 1.x sind für 2.0 nicht nachgewiesen. Keine entsprechenden Store-Versprechen.
- Website, Datenschutz, Screenshots, Altersfreigabe und China-Hinweis laut Übergabe separat offen.

## 7. KI Engine 2.0 – Abnahmegrenze
Entwicklung zunächst auf `claude/lh2gpx-v2-wip`. GitHub-CI (Core und Simulator) ist keine physische Geräteprüfung. Erst nach geprüften CI-Ergebnissen, Nutzer-Go und Abgleich fremder Änderungen den TestFlight-Branch vorziehen. Kein automatischer Store-Release, kein CloudKit-Schema-Deploy für die lokale Diagnostik. Datenschutzangaben zu freiwilliger externer KI-Verarbeitung vor öffentlicher Freigabe neu prüfen. Siehe [KI-Architektur](AI-ARCHITECTURE.md) und [Gerätetests](TESTEN-UND-TESTFLIGHT.md).
