# GitHub → Xcode Cloud · LH2GPX Tracker

## Stand 02.01.2027

- **Auslöser:** Jeder Push auf `feat/gps-tracker-v0.1` startet den Workflow „LH2GPX 2.0 TestFlight“ meist von selbst. `gh api repos/dev-roeber/iOS-App/commits/SHA/statuses` zeigt ihn nach ein bis zwei Minuten. Bei `840427a` und `3af0ca9` startete nichts, die Ursache ist unbekannt. Hilfe: erneut pushen.
- **Erfolgreich** laut Commitstatus: `9b75fa1` (2.0, Build 374, im App Store), `35b158b` (2.1, 01.01.2027, 22:18 MEZ), `7674c4e` (2.1, Build 376, 02.01.2027, 01:26 MEZ, eingereicht), `cb37a55` (2.2, 14:36 MEZ), `fa3e8a3` (2.2, 17:38 MEZ).
- **Verteilung:** Der Workflow muss auf „TestFlight and App Store“ stehen, sonst lässt sich ein Build nicht einreichen.
- **Signierung:** Widget-Kennung und App-Gruppe sind dabei, an den bestehenden Ressourcen ändert nur Sebastian etwas.

Die Nachweise darunter sind historisch, auch die Angabe „Internal Testing Only“.

## Build-Nachweis 21.12.2026, 12:42 MEZ (historisch)

Main `95db6e20f08925a0f10f312422cdbb12bc96623b` erfolgreich in GitHub CI. Interner Trigger `94966f63796533b93d80cd3645da3b1eec56ef1e` auf `feat/gps-tracker-v0.1`, unveränderter App-Code gegenüber Main. Web-Release `acd4200`/Schema 29 produktiv. [Apple Xcode Cloud](https://appstoreconnect.apple.com/teams/d68809e7-8ec5-4f2e-bbfc-9cc22d7794f6/apps/6762186477/ci/builds/8ccb94f7-0687-4d60-8ef2-b372adf9e241): iOS-Archiv und Gesamtworkflow erfolgreich laut GitHub Check/Commitstatus (12:45 MEZ). Tatsächliche TestFlight-Verfügbarkeit und signierte Entitlements nicht unabhängig bestätigt, kein App Store Release. [GitHub Trigger-CI](https://github.com/dev-roeber/iOS-App/actions/runs/50792051007) erfolgreich (Core und Simulator). Signing-Ressourcen unverändert. Diese Doku wird auf einem separaten Docs-Branch gepflegt, um keinen weiteren TestFlight-Build auszulösen.

## Nachweis vom 20.12.2026

`652cdc9` auf `feat/gps-tracker-v0.1` hat die [GitHub-CI](https://github.com/dev-roeber/iOS-App/actions/runs/50553535899) bestanden. Für genau diesen Stand fehlen in dieser Prüfung Belege zu Apple-Archiv, signierten Berechtigungen, TestFlight und Gerätetest. Die folgenden Workflow-Angaben stammen vom 16.12.2026. Vor einem Push auf den Tracker-Branch die mögliche Auslösung von Xcode Cloud berücksichtigen.

**Verbindliche Signing-Vorgabe (16.12.2026):** Bestehende Zertifikate, Kennungen (einschließlich App-ID/Bundle-ID), Provisioning-Profile und Developer-Team weiterverwenden. Keine vorhandenen Zertifikate oder Profile widerrufen, löschen, ersetzen oder ohne ausdrückliche Abstimmung neu erzeugen; keine Änderung der Identität im Apple-Portal. Automatisches Signing wie im archivierten Projekt, bestehender iCloud-Container `iCloud.de.roeber.LH2GPXWrapper`, bisherige CloudKit-, Push- und WeatherKit-Entitlements. Tatsächlicher Gültigkeits-/Zuordnungsstatus im Apple-Portal nicht live überprüft. Falls das geplante watchOS-Target eine eigene Kennung oder zusätzliche Profile benötigt, zuerst vorhandene Ressourcen prüfen und die nötige Ergänzung mit Sebastian abstimmen; iOS-Ressourcen bleiben unverändert.

Nutzerentscheidung 16.12.2026: Die bestehende Pipeline bleibt erhalten. Der neue Tracker bewahrt Repository, Projektpfad LH2GPX.xcodeproj, Target LH2GPX mit bisheriger Target-ID, Shared Schemes LH2GPX und LH2GPXWrapper, Bundle-ID de.roeber.LH2GPXWrapper und Team XAGR3K7XDJ. Die Apple-Marketingversion 2.0 bleibt vorläufig erhalten, während die neue Codebasis als Entwicklungsstufe 0.1.0 bezeichnet wird. ci_scripts/ci_pre_xcodebuild.sh übernimmt CI_BUILD_NUMBER. Die bisherigen CloudKit-/Push-/WeatherKit-Entitlements wurden wieder in die Projektkonfiguration aufgenommen. Provisioning und tatsächliche signierte Entitlements in Xcode Cloud prüfen. Keine Schemaänderung oder CloudKit-Datenmigration.

**Live in App Store Connect verifiziert am 16.12.2026:** Bestehendes Xcode-Cloud-Produkt LH2GPXWrapper, Workflow LH2GPX 2.0 TestFlight (ID 9d28969a-77a2-49c6-8bf5-080a6ff2f74f). Primär-Repository https://github.com/dev-roeber/iOS-App.git, Projekt LH2GPX.xcodeproj, Xcode/macOS Latest Release (angezeigt 27.3), Clean aktiviert, iOS Archive mit Scheme LH2GPXWrapper und TestFlight (Internal Testing Only), Post-Action für bestehende Gruppe Interne_Tests. Auf ausdrücklichen ersten Tracker-TestFlight-Auftrag ausschließlich Branch-Changes-Trigger von claude/lh2gpx-v2 auf feat/gps-tracker-v0.1 umgestellt und gespeichert; alle anderen Workflow-Einstellungen beibehalten, alte Branches nicht verschoben. Start bei beliebiger Dateiänderung auf diesem Zweig. Dieser Doku-Push soll den ersten Tracker-Build auslösen; Apple-Auftragsbestätigung, Archivierung, Verarbeitung und Verfügbarkeit gesondert prüfen. Kein Store-Submit und keine Apple-Signing-Ressourcen geändert.

GitHub Actions prüfen unabhängig vom Apple-Archiv Core und Simulator. Xcode Cloud Archiv/Signing/TestFlight und physische Geräteprüfung sind gesonderte Nachweise. Eine aktualisierte App mit identischer Bundle-ID kann die alte Installation ersetzen; Alt-Daten nicht durch den Tracker löschen, Migration und Nutzerkommunikation vor produktiver Freigabe prüfen.
