# LH2GPX · Stabilitätsupdate 1A–1C

Codex, 14.12.2026 · Basis a33e47b auf work · Anschluss an [Analyse](REVIEW_2026-12-14.md) und [Funktionsabgleich](FUNKTIONSABGLEICH_650.md). Der App-Store-Stand bleibt unverändert. Historischer Stand vor Push. Siehe [aktuelle Übergabe](PRIVATSPHAERE_2026-12-14.md). Mindestversion iOS 17 und Standardpfad bleiben erhalten.

## 1A · Import und Datenbestand

- AppContentLoader klassifiziert ZIP-Einträge per Präfix. Zuerst gültige app_export.json, dann sonstige gültige LH2GPX-Objekte, dann Timeline, GPX und TCX. Die erste gültige gleichnamige bevorzugte Datei behält Vorrang. Bei möglicher Mehrdeutigkeit merkt sich der Loader den Eintrag und dekodiert ihn gegebenenfalls erneut. Das spart parallele Vollpuffer und kostet einen zusätzlichen Lesevorgang.
- Die 64-MiB-Grenze für vollständige Speicherladungen gilt nun auch für gepufferte ZIP-Einträge. Größenangabe und tatsächliche Bytes vor append prüfen. Bei Grenzverletzung bricht die Auswahl mit Fehler ab, damit keine andere Datenquelle unbemerkt einspringt. Damit können vormals akzeptierte große gepufferte Formate betroffen sein. Ein Gesamtlimit für die Arbeit über alle ZIP-Einträge bleibt offen. Streambare Google-Arrays nutzen weiter den separaten Pfad mit 256 MiB Eintragslimit. Länge und CRC werden vor Abschluss verglichen.
- Der optionale LocalTimelineStore bekommt entpackte Blöcke direkt über GoogleTimelineStoreImporter.importChunks. Der Parser schreibt innerhalb der bestehenden SQLite-Transaktion. Fehler oder Abbruch vor finalize führen zum Rollback. Der Fortschritt enthält die verarbeiteten Bytes, sobald Blöcke abgeschlossen sind. Die erste Session verwendet SQL-Zählungen für Tage und Aktivitäten. LazyVStack erstellt Tageszeilen bedarfsgerecht. Die Zusammenfassungen werden weiter komplett geladen, SQL-Paginierung bleibt offen.
- Einpunktspuren aus Google Timeline bleiben bei neuen Importen im Store erhalten. Der normale addPath-Vertrag fordert weiter zwei Punkte. KML und GeoJSON schreiben einzelne Beobachtungen als Point. Vorhandene Datenbanken bleiben unverändert. Bereits ausgelassene Punkte können nur aus der Quelle wiederhergestellt werden. Keine automatische Neueinspielung, da Importe additiv sind.
- PathDistanceCalculator nutzt für flache Koordinaten direkt den vorhandenen Iterator über Zahlenpaare. Keine zusätzliche Tupelliste.

## Vergleich mit einer lokal bereitgestellten ZIP

Linux x86_64, Swift 6.3.3, Debug. Jeweils ein separater XCTest-Prozess, Messung der Laufzeit und des maximalen RSS des Prozesses über getrusage. Kein iOS-Speicherprofil. Keine privaten Quelldateien oder Standortwerte im Repo.

| Pfad | Sekunden inkl. Prozessstart | Peak RSS |
|---|---:|---:|
| Standard nach ZIP-Umbau | 12,88 | 75,7 MiB |
| SQLite mit vollständigem ZIP-Puffer | 18,47 | 92,8 MiB |
| SQLite nach Streaming | 18,07 | 45,9 MiB |
| SQLite mit Streaming, Einpunktspuren und SQL-Aggregaten | 18,44 | 45,2 MiB |

Der unabhängige Vergleich der Eingabe mit beiden Importen erklärte die abweichenden Summen. Der Store verlor vorher Tage, deren einzige Beobachtung ein einzelner Punkt war. Die Tageszahlen stimmen nach dem Fix überein. Der Store erzeugt weiterhin zusätzliche Pfade aus Start und Ende von Aktivitäten. Diese Linien sind abgeleitet. Sie dürfen beim Vergleichen nicht als gemessene Timeline-Spuren gezählt werden. Übereinstimmende Tageszahlen belegen keine vollständige inhaltliche Gleichheit.

## 1B · Karte

AppOverviewTracksMapView berechnet die Segmente für kompakte und große Übersicht vor dem Rendern. OverviewSpeedPlan reserviert je Route einen Halo und teilt das Restbudget gleichmäßig auf. Benachbarte Segmente derselben Farbstufe werden verbunden. Passt eine Strecke nicht hinein, greift die bisherige einfarbige Darstellung für die ganze Strecke. Die Grenze von 600 Linien entspricht zwei Linien für maximal 300 Routen und ist eine vorläufige technische Wahl. Bei engem Ausschnitt sinkt die Vereinfachungstoleranz bis 2 m. Originalkoordinaten, Export und Statistik bleiben davon unabhängig. Live- und Tageskarten haben eigene Renderer.

## 1C · Nachprüfung

- Mit Swift 6.3.3 und SQLite-Entwicklungsdateien im lokalen Umfeld `swift test -j 4` ausführen. Für die beiden optionalen Tests den Pfad zur privaten Timeline-ZIP nur lokal über `LH2GPX_TEST_ARCHIVE` setzen. Der SQLite-Test verwendet ein temporäres Verzeichnis. Keine Datei oder individuellen Pfade einchecken.
- Neue Tests prüfen ZIP-Grenzen, gemischte Archive, einen komprimierten Import mit 500.000 Punkten, vollständige Distanz trotz Renderlimit, Linienbudget, Rollback, isolierte Punkte samt Export sowie erneutes Öffnen einer synthetischen v1-Aufnahme ohne Höhenfelder.
- Apple-Prüfung gemäß [Runbook](XCODE_RUNBOOK.md) und [Checkliste](APPLE_VERIFICATION_CHECKLIST.md). Neue MapKit-Tests und den strengeren testLargeImportSyntheticFile im isolierten Simulator ausführen. Dieser UI-Test setzt Persistenz zurück. Keinesfalls mit produktivem Datenbestand starten.
- Separat eine Installation mit Testdaten aktualisieren, Tracks, Favoriten, Bookmarks und Einstellungen vor und nach dem Update kontrollieren. Kamerafahrt und schnellen Filterwechsel in Instruments prüfen. Erst danach Archiv und TestFlight beurteilen.
- Der historische 46-MB-Gerätefall bleibt FAILED bis zum belegten Retest auf dem betroffenen iPhone mit der damaligen Eingabe. Die neu bereitgestellte ZIP ist ein zusätzlicher Testfall.

## Testprotokoll vom 14.12.2026

SwiftPM-Vollsuite mit konfigurierter ZIP auf Linux in 110,777 Sekunden. 1.825 Tests, 2 übersprungen, 0 Fehler. Der synthetische Deflate-Test importierte 500.000 Punkte auf 500 Pfaden in 3,476 Sekunden. Die übersprungenen Tests betrafen die separate Desktop-JSON und die Backup-Markierung auf Darwin. Anschließend wurde für den JSON-Test der optionale lokale Pfad LH2GPX_TEST_JSON ergänzt. Syntaxprüfung aller geänderten Swift-Dateien einschließlich der Apple-Zweige mit swiftc -frontend -parse. Kein Xcode-Build, keine UI- oder Apple-Hardware-Abnahme.

Der separate JSON-Test wurde mit der temporär entpackten Hauptdatei nachgeholt und bestand in 12,18 s bei 74,5 MiB Peak RSS. Gleiche Anzahl Tage, Pfade und Punkte wie beim Standard-ZIP-Import. Temporäre Datei nach dem Test entfernt. Die Prüfung der Backup-Markierung bleibt auf Darwin offen.
