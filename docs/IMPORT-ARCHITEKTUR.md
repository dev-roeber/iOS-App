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
