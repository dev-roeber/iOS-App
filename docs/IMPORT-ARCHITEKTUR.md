# Import 2.0 – Architektur, Grenzen, Abnahme

## Design

1. Appweiter ImportCoordinator, genau ein Nutzerjob, Utility-QoS, begrenzter AsyncStream (neuestes Ereignis, höchstens etwa 4 Updates/s plus Phasenwechsel). Navigation unabhängig vom Job; Abbruch.
2. Security-scoped Zugriff plus NSFileCoordinator, private stabile Kopie in 1-MiB-Blöcken. ZIP-Eintrag begrenzt/CRC-geprüft, JSON mmap mit elementweiser Dekodierung, GPX XMLParser(stream:) mit Segmenten und Wegpunkten. Keine externen XML-Entities. Nur ausgewählte lokale Dateien, keine Übermittlung an KI oder Importserver.
3. Geschützte temporäre Tagesablage mit längenpräfixierten Records und vorbereitetem PointCodec-Blob. Alle ausgewählten Dateien vor Datenbankmutation scannen. Ersetzen nur explizit bestätigt; Standard Merge mit SHA-256-Trackfingerprints und exakten Besuchsmerkmalen pro Tag. Geänderte oder nicht exakt gleiche Einträge sind keine garantierten Duplikate; keine räumlich/zeitlich unscharfe Zusammenführung. Untimed GPX am Importtag, erneut an einem anderen Tag importiert kann Duplikate erzeugen. GPX-Routen sind importierte Plangeometrie, kein Beweis einer GPS-Aufzeichnung.
4. Ein kurzlebiger ModelContext pro Tag, Autosave aus; Tagesersetzung/Distanz/Einfügungen in einem Save, Rollback bei Fehler. Keine neuen persistierten Modellfelder. GPX-Wegpunkte verwenden einen separaten Marker im bestehenden placeID-Feld. Batch-Abstand 15 ms, bei Stromsparmodus/serious 100 ms, critical 400 ms. Es ist keine feste RAM-Garantie: vorhandene sehr große Tagesbeziehungen, Parser-Elemente, SQLite und CloudKit können zusätzlichen Speicher brauchen. Einzelne lange Tracks werden ab 20.000 Punkten in Teile mit gemeinsamem Endpunkt zerlegt.
5. Kartenrenderer hält während Import vorhandene Anzeigegeometrie; Heatmap/Statistik werden nicht bei jedem Save komplett neu berechnet. Spotlight nach Schreibphase. UI bleibt nutzbar, manche Datenansichten bewusst nicht live aktualisiert. Gleichzeitige Löschaktionen in Hauptansichten und neue Aufnahmen während Import gesperrt; laufende Aufnahme zuerst beenden. Tagesdetail-Anreicherung pausiert. Vollständige Abnahme CloudKit-Schreibkonflikte und bereits begonnener Anreicherungen offen.
6. BGContinuedProcessingTask (iOS 26+), dynamische Kennung, .fail bei nicht sofort verfügbarer Systemzeit, Foreground-Fallback. Phasengewichteter Systemfortschritt und Ablaufhandler. System entscheidet über Laufzeit; kein Anspruch auf Ausführung nach Force-Quit. Temporäre Daten nach Ende entfernt, bei hartem Prozessende beim nächsten Import bereinigt; keine persistente Resume-Journalfunktion. Bereits gespeicherte Tage bleiben erhalten.

## Grenzen

| Größe | Limit |
|---|---:|
| Dateien pro Job | 128 |
| einzelne Eingabedatei / gepackter und entpackter ZIP-Eintrag | 2 GiB |
| JSON-Element | 32 MiB |
| Verschachtelung | 128 |
| Staging-Record | 16 MiB |
| Staging pro Tag | 64 MiB / 20.000 Records |
| Staging gesamt | 4 GiB |
| Datentage | 50.000 |

Die Limits sind Schutzgrenzen, keine getesteten Geräteleistungsversprechen. Disk-Reserve beim Kopieren und Staging; ZIP-Entpacken prüft freien Platz. Mehrdeutige Mehrfach-JSON-ZIPs weiterhin ablehnen; entpackte Monatsdateien gemeinsam wählen. Legacy timelineObjects: Besuch und Aktivitätsendpunkte, keine inferierten waypointPath-Strecken als GPS. JSON-Einträge ohne erkannte Daten werden gezählt; ungültige Einzelfelder können weiterhin fehlen. GPX XML-Scan nutzt den Dateistream-Offset, falls geliefert (gelesene Bytes, ggf. vorausgelesen), sonst unbestimmt; exakter Bytefortschritt für Kopie, ZIP, JSON und tageweiser Commit. PointCodec dekodiert direkt aus dem Rohpuffer statt einer zusätzlichen Byte-Array-Kopie. Schonmodus bei Thermal-/Stromsparstatus sichtbar. iCloud-Sync nicht Teil des lokalen Fortschritts.

## Apple-Quellen (geprüft 15.12.2026)

- WWDC26 SwiftData Group Lab: kleine Batches, kurzlebige Kontexte: https://developer.apple.com/videos/play/wwdc2026/8017/
- SwiftData ModelContext/ModelActor: https://developer.apple.com/documentation/swiftdata/modelcontext und https://developer.apple.com/documentation/swiftdata/modelactor
- WWDC25 Finish tasks in the background: https://developer.apple.com/videos/play/wwdc2025/227/
- Continued processing: https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados
- Koordinierter Dateizugriff: https://developer.apple.com/documentation/foundation/improving-performance-and-stability-when-accessing-the-file-system
- XMLParser stream: https://developer.apple.com/documentation/foundation/xmlparser/init(stream:)
- Disk-Space Required Reason API: https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons

## Abnahme

CI-Core mit synthetischen Eingaben und Simulator-Kompilierung. Noch nötig: echte große Dateien auf iPhone/iPad, Instruments Allocations/Time Profiler/Core Animation/Disk Writes, Energie/Thermal, System-Hintergrundlauf, iCloud-Abgleich, Datenbank-Abbruch und Reimport. Kein behaupteter Benchmark ohne Gerät.

## Zusätzliche Integritätsprüfung und Fortschritt
Vor dem ersten Save werden alle Tagesbatches erneut recordweise gelesen, PointCodec-Punktzahl und gültige Koordinaten geprüft. Beschädigte Staging-Daten führen vor der ersten Datenbankmutation zum Abbruch. Die Prüfung benötigt zusätzliche I/O und Dekodierzeit, vermeidet aber eine teilweise Speicherung bei bereits erkennbarer Staging-Korruption. Kein globaler Rollback bei späteren Datenbankfehlern. Gesamtfortschritt ist ein monotoner Arbeitsphasen-Schätzwert (45 % Datei-Verarbeitung, 10 % Staging-Prüfung, 44 % lokale Saves, 1 % Nachbearbeitung), keine Zeitprognose. Der exakte jeweilige Phasenfortschritt bleibt separat. Systemtask endet nach lokalen Saves; Suchindex ist nachgelagerte Arbeit und nicht Teil der garantierten Hintergrundlaufzeit. Quellen: Apple https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados und https://developer.apple.com/documentation/xcode/responding-to-power-notifications.

## Ausbau: Wiederaufnahme, Vorschau, Ressourcen und Diagnose (15.12.2026)

- Nach vollständiger Prüfung zeigt das Cockpit eine Vorschau und verlangt eine explizite Speicherfreigabe. Bis dahin keine DB-Mutation. Abbruch während Scan/Validierung/Vorschau erfordert erneuten Dateieinlesevorgang.
- Nur freigegebene Merge-Jobs erhalten ein lokales Recovery-Journal in Application Support (Dateischutz bis erste Entsperrung, von Backup ausgeschlossen): unveränderliches versioniertes Manifest mit relativen UUID-Batchnamen und atomar ersetzter kleiner Cursor. Erst DB-Save, dann Cursor, dann Batch löschen. Crash im Fenster zwischen Save und Cursor führt zur Wiederholung höchstens eines Tages; bestehende exakte Fingerprints verhindern erneutes Einfügen bei unverändertem DB-Stand. Kein Exactly-once-Nachweis über SQLite/CloudKit und Dateisystem; Summen können beim Replay unterzählen bzw. Duplikate überzählen. Beschädigtes Manifest/Cursor oder fehlende Restbatches: fail closed. Kein Wiederholen destruktiver Replace-Jobs. Nach einem expliziten Pause-/Fehlerabbruch manuell fortsetzen; optionaler automatischer Start nach ungeplantem Prozessende ist standardmäßig aus und setzt zuvor genehmigten, nicht als pausiert markierten Merge-Job voraus. iOS startet keine App nach Force-Quit garantiert selbst. Neue Importe bei vorhandener Recovery-Ablage blockiert, Verwerfen löscht keine bereits gespeicherten Daten. Gesamtdatenlöschung entfernt auch Recovery und Historie. Kein CloudKit-Schemawechsel.
- Prozessreserve via os_proc_available_memory (echtes iOS-Gerät; Simulator unbekannt). <512 MiB/LowPower/serious: 150 ms, <256 MiB/critical: 600 ms, sonst 15 ms zwischen Saves. <128 MiB vor Validierungs-/Speicherbatch: bis 30 s auf Reserve warten, dann sicher abbrechen; beim Scan alle 128 Staging-Records prüfen und bei zu niedriger Reserve abbrechen. Keine harte RAM-Garantie innerhalb einer Parser-/DB-Operation. Grenzen müssen am Gerät kalibriert werden.
- Lokale Historie maximal 30 Läufe (Datum, Status, Summen, Laufzeit, Dateienanzahl, Resume-Flag; keine Dateinamen oder Koordinaten), löschbar. Kandidatenerkennung ähnlicher Aufenthalte: gleiche stabile Google-Place-ID, beide Intervallgrenzen innerhalb 60 s und Abstand <=15 m, max. 128 Kandidaten je Place-ID pro Tag. Nur zählen, keine automatische Verschmelzung; keine unscharfe Track-Deduplikation.
- Beobachtung appweiter NSPersistentCloudKitContainer-Exportereignisse (Start/Erfolg/Fehler), kein pro-Import-Fortschritt und kein Nachweis vollständiger Synchronisierung; SwiftData-Ereignislieferung am Gerät prüfen.
- OSSignposter CopyFile/CommitDay für Instruments, zusätzlicher opt-in Core-Benchmark mit 2 Mio. synthetischen Punkten (20k-Chunk, Stage, Validierung, Lesen). CI führt Benchmark separat aus. Kein End-to-End-Gerätebenchmark; kein gemessener Energie-/RAM-Wert behauptet.
- Quellen: https://developer.apple.com/documentation/os/os_proc_available_memory ; https://developer.apple.com/documentation/xcode/responding-to-low-memory-warnings ; https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer ; https://developer.apple.com/documentation/xctest/performance-tests ; https://developer.apple.com/documentation/metrickit/monitoring-app-performance-with-metrickit ; https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados .

### Geräteabnahme Recovery
1. Scan abbrechen: keine DB-Mutation. Vorschau ablehnen: keine DB-Mutation. Merge freigeben, nach mehreren Saves pausieren und erneut öffnen: verbleibende Batches prüfen und fortsetzen. App während Save per Debugger beenden; Replay des unbestätigten Tages ohne exakte Dublette nachweisen; Summen als eingeschränkt kennzeichnen. Auto-Resume an/aus, manuelle Pause, BG-Ablauf, Speicherwarnung, geschützter Gerätespeicher und niedriger Diskspace prüfen.
2. Ersetzen nur explizit, kein Recovery-Journal. Beschädigte Manifest-/Cursor-/Batch-Datei: kein weiterer Save. Verwerfen behält gespeicherte Tage. Datenlöschung entfernt Journal und Historie. iCloud-Sync ein/aus und konkurrierende Geräteänderungen separat testen.
3. Instruments Allocations, Time Profiler, Points of Interest, Animation Hitches, Disk Writes und Energy: 100k/1m/2m/5m Punkte bei paralleler Kartenbedienung und Hintergrundlauf. Messwerte je Gerät, Build und Datenform dokumentieren; keine pauschalen FPS-/RAM-Zusagen. XCTest-Metriken und MetricKit-Geräterapporte später ergänzen.

Geräte-Benchmark ist im Import-Cockpit auch im Release verfügbar (100k/1m/2m/5m synthetische Punkte, expliziter Start, Utility-Task, Abbruch, keine SwiftData-Schreibvorgänge; parallele Importe/Aufnahmen gesperrt, App-Hintergrund bricht Benchmark ab). Reale Dauer, Stagingbytes und Core-Punktdurchsatz werden angezeigt. Der Benchmark ersetzt nicht die End-to-End-Abnahme des realen Parsers, der Datenbank, iCloud oder FPS/Energie.
