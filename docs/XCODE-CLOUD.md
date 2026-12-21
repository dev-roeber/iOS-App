# GitHub → Xcode Cloud · LH2GPX Tracker

## W3 · Buildauftrag vom 20.12.2026

[Tracker CI 50587717576](https://github.com/dev-roeber/iOS-App/actions/runs/50587717576) hat für `cace9c1` alle 34 Swift-Tests und den Simulator-Build bestanden. Für den internen Build wird derselbe Code mit aktualisierter Dokumentation auf `feat/gps-tracker-v0.1` gepusht. Die bestehende Signing-Konfiguration bleibt erhalten.

Der GitHub-Simulator-Build, das Xcode-Cloud-Archiv und die Verfügbarkeit für die interne Testgruppe sind getrennt zu prüfen. Die zugehörigen Checks stehen beim Commit auf dem [Buildzweig](https://github.com/dev-roeber/iOS-App/commits/feat/gps-tracker-v0.1). Eine Veröffentlichung im App Store ist nicht Teil dieses Auftrags.

## Früherer Nachweis vom 20.12.2026

`652cdc9` auf `feat/gps-tracker-v0.1` hat die [GitHub-CI](https://github.com/dev-roeber/iOS-App/actions/runs/50553535899) bestanden. Für genau diesen Stand fehlen in dieser Prüfung Belege zu Apple-Archiv, signierten Berechtigungen, TestFlight und Gerätetest. Die folgenden Workflow-Angaben stammen vom 16.12.2026. Vor einem Push auf den Tracker-Branch die mögliche Auslösung von Xcode Cloud berücksichtigen.

**Verbindliche Signing-Vorgabe (16.12.2026):** Bestehende Zertifikate, Kennungen (einschließlich App-ID/Bundle-ID), Provisioning-Profile und Developer-Team weiterverwenden. Keine vorhandenen Zertifikate oder Profile widerrufen, löschen, ersetzen oder ohne ausdrückliche Abstimmung neu erzeugen; keine Änderung der Identität im Apple-Portal. Automatisches Signing wie im archivierten Projekt, bestehender iCloud-Container `iCloud.de.roeber.LH2GPXWrapper`, bisherige CloudKit-, Push- und WeatherKit-Entitlements. Tatsächlicher Gültigkeits-/Zuordnungsstatus im Apple-Portal nicht live überprüft. Falls das geplante watchOS-Target eine eigene Kennung oder zusätzliche Profile benötigt, zuerst vorhandene Ressourcen prüfen und die nötige Ergänzung mit Sebastian abstimmen; iOS-Ressourcen bleiben unverändert.

Nutzerentscheidung 16.12.2026: Die bestehende Pipeline bleibt erhalten. Der neue Tracker bewahrt Repository, Projektpfad LH2GPX.xcodeproj, Target LH2GPX mit bisheriger Target-ID, Shared Schemes LH2GPX und LH2GPXWrapper, Bundle-ID de.roeber.LH2GPXWrapper und Team XAGR3K7XDJ. Die Apple-Marketingversion 2.0 bleibt vorläufig erhalten, während die neue Codebasis als Entwicklungsstufe 0.1.0 bezeichnet wird. ci_scripts/ci_pre_xcodebuild.sh übernimmt CI_BUILD_NUMBER. Die bisherigen CloudKit-/Push-/WeatherKit-Entitlements wurden wieder in die Projektkonfiguration aufgenommen. Provisioning und tatsächliche signierte Entitlements in Xcode Cloud prüfen. Keine Schemaänderung oder CloudKit-Datenmigration.

**Live in App Store Connect verifiziert am 16.12.2026:** Bestehendes Xcode-Cloud-Produkt LH2GPXWrapper, Workflow LH2GPX 2.0 TestFlight (ID 9d28969a-77a2-49c6-8bf5-080a6ff2f74f). Primär-Repository https://github.com/dev-roeber/iOS-App.git, Projekt LH2GPX.xcodeproj, Xcode/macOS Latest Release (angezeigt 27.3), Clean aktiviert, iOS Archive mit Scheme LH2GPXWrapper und TestFlight (Internal Testing Only), Post-Action für bestehende Gruppe Interne_Tests. Auf ausdrücklichen ersten Tracker-TestFlight-Auftrag ausschließlich Branch-Changes-Trigger von claude/lh2gpx-v2 auf feat/gps-tracker-v0.1 umgestellt und gespeichert; alle anderen Workflow-Einstellungen beibehalten, alte Branches nicht verschoben. Start bei beliebiger Dateiänderung auf diesem Zweig. Dieser Doku-Push soll den ersten Tracker-Build auslösen; Apple-Auftragsbestätigung, Archivierung, Verarbeitung und Verfügbarkeit gesondert prüfen. Kein Store-Submit und keine Apple-Signing-Ressourcen geändert.

GitHub Actions prüfen unabhängig vom Apple-Archiv Core und Simulator. Xcode Cloud Archiv/Signing/TestFlight und physische Geräteprüfung sind gesonderte Nachweise. Eine aktualisierte App mit identischer Bundle-ID kann die alte Installation ersetzen; Alt-Daten nicht durch den Tracker löschen, Migration und Nutzerkommunikation vor produktiver Freigabe prüfen.

## Interner Buildauftrag 21.12.2026

Main `95db6e20f08925a0f10f312422cdbb12bc96623b` (PR #62) hat Tracker CI 50789999814 bestanden. Das Web-Backend und Frontend `acd4200b5375af012e10af0738776a28a3670ca0` mit Schema 29 sind produktiv und geprüft. Der bereits konfigurierte Branch-Changes-Trigger auf `feat/gps-tracker-v0.1` wird mit dem integrierten Main-Code ausgelöst. Keine Änderung der Signing-Ressourcen; Apple-Archiv, Verarbeitung und TestFlight-Verfügbarkeit bleiben bis zum Nachweis offen.
