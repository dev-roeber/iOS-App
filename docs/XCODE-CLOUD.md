# LH2GPX 2.0 – Build und TestFlight über GitHub + Xcode Cloud

Aufteilung:
- **GitHub Actions** (`.github/workflows/ci.yml`): bei Push auf `main` und `claude/*-wip` sowie PRs Core-Tests (Linux, Swift 6.2), separater synthetischer 2-Mio.-Punkte-Benchmark, statische Release-/Intent-Prüfungen und Simulator-Build (Xcode 27.2). WIP ist keine TestFlight-Auslieferung.
- **Xcode Cloud**: archiviert, signiert, lädt nach TestFlight hoch.

Im Repo sind beide Shared Schemes `LH2GPX` und `LH2GPXWrapper` sowie `ci_scripts/` neben `LH2GPX.xcodeproj` vorhanden (Build-Nummer, Intent-Prüfung, „Was testen?“-Text aus den Commits), Export-Compliance (`ITSAppUsesNonExemptEncryption = NO`), keine externen Pakete.

## 1. GitHub-Zugriff prüfen (einmalig, Web)

1. https://github.com/settings/installations → „Xcode Cloud“ → Configure → Repository access: `dev-roeber/iOS-App` muss enthalten sein.
2. App Store Connect → Apps → LH2GPX → Xcode Cloud → Settings → Repositories: Repo erscheint als verbunden. Wenn nicht: dort neu verbinden. (Das Repo wurde umbenannt bzw. verschoben, daher kann die alte Verbindung hängen.)

## 2. Workflow anlegen (Web, App Store Connect)

App Store Connect → Apps → LH2GPX → Xcode Cloud → Manage Workflows → „+“.
Das geht im Web, weil das Xcode-Cloud-Produkt von der 1.x schon existiert. Ist „Create Workflow“ ausgegraut oder fehlt das Produkt, muss der erste Workflow einmalig in Xcode auf einem Mac angelegt werden (Product → Xcode Cloud → Create Workflow), danach geht alles im Web.

| Bereich | Einstellung |
|---|---|
| General | Name „LH2GPX 2.0 TestFlight“ (dokumentierter Workflow), Projekt `LH2GPX.xcodeproj` (nicht mehr `wrapper/…`) |
| Environment | Xcode: Latest Release (27.2 laut aktueller CI), macOS: Latest. |
| Start Conditions | Branch Changes, Branch `claude/lh2gpx-v2`; Umstellung auf `main` erst nach separater Merge-/Release-Freigabe |
| Actions | Archive, Plattform iOS, Scheme `LH2GPXWrapper` (Hilfsschema, siehe unten), Deployment Preparation „TestFlight (Internal Testing Only)“ |
| Post-Actions | TestFlight Internal Testing → Gruppe aus 3. |

Hinweis Schema: Die Auswahl im Web zeigt nur Schemata aus `main` (noch 1.x). Darum enthält das neue Projekt ein gleichnamiges Schema `LH2GPXWrapper`, das die neue App baut. Beide Schemata sind aktuell vorhanden. Eine spätere Umstellung und Entfernung des Hilfsschemas erst nach Prüfung des tatsächlich verwendeten Workflows und gesonderter Freigabe.

Der alte 1.x-Workflow wurde laut dokumentierter Browserprüfung am 13.12. deaktiviert, nicht gelöscht. In 2.0 gibt es kein `wrapper/` mehr. Aktuelle Workflow-Konfiguration separat prüfen; keine Änderung allein aufgrund dieser Doku.

## 3. TestFlight-Gruppe (Web)

App Store Connect → LH2GPX → TestFlight → Internal Testing → vorhandene Gruppe `Interne_Tests` verwenden (historisch bestätigt; aktuelle Mitgliedschaft separat prüfen), Tester hinzufügen, „Automatic Distribution“ an. Auf dem iPhone die TestFlight-App installieren.

## 4. CloudKit-Schema nach Production (einmalig, MacBook)

TestFlight-Builds nutzen Production; dort gibt es das Schema erst nach dem Deploy, sonst kein Sync.
Ein TestFlight-Build kann das Schema nicht selbst anlegen (Production erlaubt das nicht, und ein umgeschaltetes Entitlement bricht den Export in Xcode Cloud).

1. Auf dem MacBook: Branch auschecken, `LH2GPX.xcodeproj` öffnen, iPhone anschließen, ⌘R (Debug = Development-Umgebung).
2. In der App: Mehr → „CloudKit-Schema anlegen“ → warten auf „Schema angelegt“.
3. https://icloud.developer.apple.com → CloudKit Database → `iCloud.de.roeber.LH2GPXWrapper` → Development → Record Types: `CD_Day`, `CD_Track`, `CD_Visit` vorhanden.
4. „Deploy Schema Changes…“ → Deploy.

Projektwerte: Debug = Development, Release = Production. Der tatsächliche signierte Build und eine mögliche Workflow-Überschreibung müssen separat geprüft werden. Der frühere CloudKit-Umschalter ist historisch; das aktuelle Prebuild-Skript setzt die Buildnummer und prüft Intent-Beschreibungen, nicht die CloudKit-Umgebung.

Später gilt: Modelländerungen nur additiv, vor jedem Release mit neuen Feldern Schritte 1–4 wiederholen.

## 5. Build-Nummern

`ci_pre_xcodebuild.sh` setzt `CURRENT_PROJECT_VERSION` auf die Xcode-Cloud-Buildnummer. Der Zähler läuft pro Produkt weiter, liegt also über den 1.x-Nummern. Die Version (2.0) steht als `MARKETING_VERSION` im Projekt; für 2.1 dort ändern.

## 6. LH2GPX 2.0 · historische Release-Vorbereitung 14.12.2026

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
- Phase 1 aus 1.x nur fachlich übernehmen. 2.0 hat inzwischen direkten begrenzten ZIP-Import mit CRC, JSON- und GPX-Streaming, geschützte Tagesablage, Vorschau und Merge-Recovery sowie adaptive Kartenrenderer. Siehe IMPORT-ARCHITEKTUR.md und KARTEN-ARCHITEKTUR.md. Keine Übernahme der alten SQLite-Paginierung. Physische Geräte- und Lastabnahme offen.
- Phase 2 ist in 2.0 teilweise umgesetzt: App-Sperre, Szenensichtschutz, lokale Privatzonen, Endpunktschutz und getrennte GPX-Exportaktionen sind im Code vorhanden (PrivacyAnchor, PrivacySettings, GPXExportButton, ExportMask). LocationRecorder schützt die lokale Aufzeichnungsdatei bis zur ersten Entsperrung. Abnahme von Authentifizierung, Hintergrund, Siri/Spotlight, Exportmaskierung und Capture bleibt offen. Keine vollständigen Store-Datenschutzversprechen.
- Website, Datenschutz, Screenshots, Altersfreigabe und China-Hinweis laut Übergabe separat offen.

## 7. KI Engine 2.0 – Abnahmegrenze
Entwicklung zunächst auf `claude/lh2gpx-v2-wip`. GitHub-CI (Core und Simulator) ist keine physische Geräteprüfung. Erst nach geprüften CI-Ergebnissen, Nutzer-Go und Abgleich fremder Änderungen den TestFlight-Branch vorziehen. Kein automatischer Store-Release, kein CloudKit-Schema-Deploy für die lokale Diagnostik. Datenschutzangaben zu freiwilliger externer KI-Verarbeitung vor öffentlicher Freigabe neu prüfen. Siehe [KI-Architektur](AI-ARCHITECTURE.md) und [Gerätetests](TESTEN-UND-TESTFLIGHT.md).

## 8. Verifizierter Release-Stand (15.12.2026, 17:18 CET)

| Referenz | Nachweis |
|---|---|
| `58b5e06` | Apple-Commitstatus success, Kartenrenderer; Geräte-Screenshots zeigen Kartenaktionen/Heatmap/Cluster, keine vollständige Abnahme |
| `718a3ca` | TestFlight-Trigger 16:59:13 CET; [Apple-Build](https://appstoreconnect.apple.com/teams/d68809e7-8ec5-4f2e-bbfc-9cc22d7794f6/apps/6762186477/ci/builds/e4bc827b-8f1f-4552-8ba3-21bf77ab502a) success bei Prüfung; CI 49580470840 Core/static success, Simulator cancelled |
| `9ceaccb` | TestFlight-Trigger 17:08:49 CET erfolgreich gepusht; kein Apple-Commitstatus bei Prüfung. [CI 49584888633](https://github.com/dev-roeber/iOS-App/actions/runs/49584888633) vollständig erfolgreich (94 Tests, Benchmark, Simulator, static) |

2.0-TestFlight-Branch bei `9ceaccb`, `main` weiterhin `13719fd`. Die Angaben sind datierte Momentaufnahmen, keine laufende Statusanzeige. Ein Push belegt nur den Trigger, pending nur Annahme, success allein nicht die Installation oder Buildnummer. Die zuletzt vom Nutzer gezeigte TestFlight-Nummer 342 ist nicht unabhängig einem Commit zugeordnet. CloudKit Production-Schema, tatsächliche signierte Entitlements, Verteilungsgruppe und aktueller öffentlicher Store-Status wurden bei diesem Dokuabgleich nicht erneut in ASC geprüft. Kein neuer TestFlight-Trigger, kein Workflow-/Schemawechsel und keine Einreichung im Rahmen der Dokumentationspflege. Neue Builds erfordern Nutzer-Go.
