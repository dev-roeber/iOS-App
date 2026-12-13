# LH2GPX 2.0 – Build und TestFlight über GitHub + Xcode Cloud (ohne Mac)

Aufteilung:
- **GitHub Actions** (`.github/workflows/ci.yml`): bei jedem Push Core-Tests (Linux) und App-Build (macOS 26). Läuft schon.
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
| Environment | Xcode: Latest Release (26.x), macOS: Latest. Umgebungsvariable `LH2GPX_CLOUDKIT_ENV` = `Development` (nur für den ersten Build, siehe 4.) |
| Start Conditions | Branch Changes, Branch `claude/lh2gpx-v2` (nach dem Merge: `main`) |
| Actions | Archive, Plattform iOS, Scheme `LH2GPXWrapper` (Hilfsschema, siehe unten), Deployment Preparation „TestFlight (Internal Testing Only)“ |
| Post-Actions | TestFlight Internal Testing → Gruppe aus 3. |

Hinweis Schema: Die Auswahl im Web zeigt nur Schemata aus `main` (noch 1.x). Darum enthält das neue Projekt ein gleichnamiges Schema `LH2GPXWrapper`, das die neue App baut. Nach dem Merge von PR #49 auf `LH2GPX` umstellen und das Hilfsschema löschen.

Den alten 1.x-Workflow deaktivieren oder löschen: Er zeigt auf `wrapper/`, das gibt es nicht mehr.

## 3. TestFlight-Gruppe (Web)

App Store Connect → LH2GPX → TestFlight → Internal Testing → „+“ → Gruppe „Intern“, dich hinzufügen, „Automatic Distribution“ an. Auf dem iPhone die TestFlight-App installieren.

## 4. CloudKit-Schema ohne Mac nach Production

TestFlight-Builds nutzen sonst Production, dort gibt es das Schema noch nicht, also kein Sync. Ablauf:

1. Workflow mit `LH2GPX_CLOUDKIT_ENV = Development` starten (Start Build oder Push).
2. Build aus TestFlight installieren, mit iCloud angemeldet. In der App: Mehr → „CloudKit-Schema anlegen“ → warten auf „Schema angelegt“.
3. https://icloud.developer.apple.com → CloudKit Database → `iCloud.de.roeber.LH2GPXWrapper` → Development → Record Types: `CD_Day`, `CD_Track`, `CD_Visit` vorhanden.
4. „Deploy Schema Changes…“ → Deploy.
5. Im Workflow die Variable löschen (oder auf `Production` setzen) und neu bauen. Ab jetzt laufen alle TestFlight-Builds auf Production.

Daten aus dem Development-Build wandern nicht nach Production; nach dem Umschalten einmal neu importieren.
Später gilt: Modelländerungen nur additiv, und vor jedem Release mit neuen Feldern Schritte 1–5 wiederholen.

## 5. Build-Nummern

`ci_pre_xcodebuild.sh` setzt `CURRENT_PROJECT_VERSION` auf die Xcode-Cloud-Buildnummer. Der Zähler läuft pro Produkt weiter, liegt also über den 1.x-Nummern. Die Version (2.0) steht als `MARKETING_VERSION` im Projekt; für 2.1 dort ändern.
