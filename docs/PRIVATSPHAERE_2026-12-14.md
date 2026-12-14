# LH2GPX · Übergabe nach Phase 1 und 2

Codex · 14.12.2026 · Branch `feat/lh2gpx-stability-privacy` ab `13719fd`. Vor Integration parallele Änderungen am Server abgleichen, besonders Übersichtskarte und Insights. Keine Veröffentlichung. Die Referenznummern stammen aus dem [Katalog](FUNKTIONSABGLEICH_650.md).

## Phase 1

[Import und Karten](STABILITAET_2026-12-14.md) in 2349d9f. Seit 65b5d55 lädt die SQLite-Liste absteigend je 90 Tage mit Datum und ID als Cursor. AppContentLoader begrenzt zusätzlich das kumulierte Lesen voll gepufferter Kandidaten samt Wiederholungen auf 256 MiB. Das ist keine Obergrenze für den Prozessspeicher. Die Speicherdiagnose lässt Dateinamen weg.

Linux-Vergleich mit privatem Import, nur Summen dokumentiert. ZIP und JSON ergeben im Standardpfad je 4.427 Tage, 20.739 Pfade und 250.126 Punkte. SQLite enthält zusätzlich 23.490 aus Aktivitäten erzeugte Pfade. Store bleibt standardmäßig aus. Frühere Verluste einzelner Punkte werden durch das Update allein nicht rekonstruiert.

## Phase 2 · 561–570 und 581–582

- Optionen → Privatsphäre. PrivacySettings verwaltet Gerätesperre via LocalAuthentication mit Systemcode als Rückfall, manuellen Sichtschutz, Ausblendung von Namen und Koordinaten sowie lokale Zonen per Dezimalkoordinaten und Radius von 25 bis 10.000 m.
- LH2GPXWrapperApp legt pro Szene ein Schutzfenster über offene Ansichten und Sheets bei Inaktivität oder erkannter Aufnahme. Einzelne Screenshots bleiben möglich. Kartenbeschriftungen des Anbieters können sichtbar sein. ActivityManager überträgt keinen Tracknamen mehr an neue Live Activities. Widgetansichten markieren sensible Inhalte.
- ExportPrivacy erzeugt eine Kopie für Vorschau und Ausgabe. Optional je Pfad 100, 200, 500 oder 1.000 m um beide Enden schützen. Bei aktivem Filter entfallen Wegpunkte, Aktivitäten und genaue Zeiten. Reine Wegpunktausgabe ist dann gesperrt. Unsichere Segmente werden getrennt, auch wenn nur eine mögliche Durchquerung erkannt wird. Dadurch kann mehr Strecke fehlen als strikt erforderlich.
- AppExportView verwendet ExportCopyCache für identische Auswahl und Schutzregeln. Vor GPX, KML, KMZ, CSV und GeoJSON Sichern oder Teilen eigens bestätigen. PrivateShareFile löscht die temporäre Datei bei Freigabe des Objekts. Restgeometrie und Tag können weiterhin Rückschlüsse erlauben. Originale, Sync und Upload bleiben außerhalb dieses Filters.
- PrivacyFile schreibt Zonen atomar mit vollständigem iOS-Dateischutz außerhalb des Backups. Unlesbare konfigurierte Zonen blockieren die Ausgabe. RecordedTrackStore und LocalTimelineStoreFactory verwenden iOS-Dateischutz bis auf bereits offene Dateien, einschließlich SQLite-Begleitdateien. Kein zusätzliches Archivpasswort.

## Vor Merge auf Apple-Hardware

[Runbook](XCODE_RUNBOOK.md) und [Checkliste](APPLE_VERIFICATION_CHECKLIST.md) verwenden. UI-Tests nur mit isolierten Daten starten, da sie Persistenz zurücksetzen können.

1. App und Widget in Xcode bauen. Upgrade mit bestehender Installation prüfen. ZIP und JSON separat mit Instruments messen, einschließlich Kartenzoom, Abbruch, erneutem Import und Seitenwechsel. Der frühere iPhone-Absturz beim 46-MB-Import bleibt bis zur Reproduktion und Gegenprobe offen.
2. Sperre aktivieren, Authentifizierung abbrechen und mit Gerätecode wiederholen. Offenes Sheet, App-Wechsler, Aufnahme, Hintergrundtracking bei gesperrtem Gerät, Widget und Live Activity prüfen.
3. Synthetische Strecke durch Zone legen, Vorschau und fünf Dateiformate vergleichen. Endpunktschutz wechseln, auf fehlende Brücken und Metadaten prüfen. Teilen abbrechen und temporäre Datei kontrollieren. Unlesbare Zonendatei simulieren.

Linux-Suite mit privatem Import am 14.12.2026 · 1.832 Tests, davon einer übersprungen, keine Fehler. iOS-Quellen mit swiftc für arm64 iOS 17 syntaktisch geprüft. Apple-SDK-Typprüfung und Gerätetests stehen aus.
