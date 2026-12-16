# LH2GPX 2.0 – iPhone-Test und TestFlight

Ohne Mac: App über TestFlight installieren (siehe XCODE-CLOUD.md) und direkt mit der Testliste in Abschnitt 2 starten.

Mit Mac: Xcode 27.2 (entsprechend aktueller CI), iPhone mit iOS 26, gleiche Apple-ID wie im Team XAGR3K7XDJ.
Apple Intelligence (Tagesrückblick, Frage-Suche) braucht ein iPhone 15 Pro oder neuer mit eingeschaltetem Apple Intelligence.

## 1. Auf dem iPhone starten

1. `git fetch && git switch claude/lh2gpx-v2`
2. `LH2GPX.xcodeproj` öffnen (nicht mehr den alten Ordner `wrapper/`).
3. Ziel „LH2GPX“, Signing & Capabilities: Team XAGR3K7XDJ, „Automatically manage signing“ an.
   Sichtbar sein müssen: iCloud (CloudKit, Container `iCloud.de.roeber.LH2GPXWrapper`), Push Notifications, WeatherKit, Background Modes (Location, Remote notifications).
4. iPhone per Kabel verbinden, als Ziel wählen, ⌘R.
   Erster Start auf einem neuen Gerät: Einstellungen → Allgemein → VPN & Geräteverwaltung → Entwickler vertrauen.

## 2. Testliste

| # | Was | Erwartung |
|---|-----|-----------|
| 1 | Mehr → Google-Zeitachse importieren (Timeline.json vom iPhone) | Vorbereitung, Integritätsprüfung, Vorschau, explizite Freigabe, lokaler Abschluss mit gezählten Tagen/Tracks/Orten |
| 2 | Gleiche Datei nochmal importieren | Bei unverändertem DB-Stand exakte Duplikate pro Tag übersprungen; keine Garantie für semantische/verschiedene Quellen |
| 3 | GPX importieren | Weg erscheint im passenden Tag |
| 4 | Karte | Wege der letzten 30 Tage, Gelände-Stil, orange Höhenlinien ab Zoom ~11 (Mehr → Höhenlinien schaltet sie aus) |
| 5 | Tage → Tag öffnen | Karte, Strecke, Wetter (Temperatur), Ortsnamen statt Koordinaten |
| 6 | Tag-Detail → Tagesrückblick erstellen | Kurzer Text von Apple Intelligence |
| 7 | Tage → Suche „Wo war ich im Mai?“ | Passende Tage und Zusammenfassung |
| 8 | Tag-Detail → Als GPX teilen; Tage → Exportieren (Zeitraum) | GPX-Datei, öffnet z. B. in Dateien |
| 9 | Karte → Aufnahme starten, ein paar Minuten gehen, iPhone sperren | Linie wächst weiter, blauer Standort-Hinweis in der Statusleiste |
| 10 | Aufnahme beenden und speichern | Neuer Weg im heutigen Tag |
| 11 | App während der Aufnahme beenden (wegwischen), neu starten | Meldung „Eine unterbrochene Aufnahme wurde gespeichert.“ |
| 12 | Zweites Gerät, gleiche Apple-ID | Nach tatsächlichem Sync Datenbestand vergleichen (iCloud-Sync an, keine Zeitgarantie) |
| 13 | Tag nach links wischen → Löschen; Mehr → Alle Daten löschen | Weg ist auch auf dem zweiten Gerät weg |
| 14 | iPhone-Sprache Englisch | Oberfläche auf Englisch |
| 15 | Dunkelmodus | Dunkle Gelände-Farben, Karte dunkel |

Fehler bitte mit Nummer, Screenshot und ggf. Xcode-Konsole melden.

## 3. TestFlight über Xcode Cloud (ohne Mac)

Workflow, TestFlight-Gruppe und CloudKit-Schema-Deploy: siehe [XCODE-CLOUD.md](XCODE-CLOUD.md).

## 4. Lokal auf dem Mac (optional)

Wie in Abschnitt 1; Archivieren über Product → Archive → Distribute App → App Store Connect.

## 5. Vor dem App-Store-Release

- App-Datenschutz in App Store Connect anhand der tatsächlich verwendeten Funktionen und optionalen Anbieter neu prüfen; keine pauschale Aussage „nur auf dem Gerät“ für freiwillig gesendete KI-Fragen. Standortverlauf wird im geprüften KI-Pfad nicht übertragen; private iCloud-Synchronisation, WeatherKit und weitere Dienste separat bewerten.
- Screenshots neu (6,9" und 6,5"), Beschreibung de/en.
- Hinweis „Apple Weather“ und Höhendaten-Quelle sind in Mehr → Info.

## 6. KI-Abnahme (neuer WIP-Stand)
| Test | Erwartung |
|---|---|
| „Wann war ich in den USA?“ → „Und in Italien?“ → „Nur 2019?“ | Lokal richtige Länder/Starttage und Zeitraum, keine externe Sendevorschau, Kartenbelege |
| Neuer Chat → „Und in Italien?“ | Keine Übernahme eines alten Landes; klare Rückfrage bzw. geprüfter Plan |
| Modelle laden bei fehlendem/falschem Schlüssel | HTTP 401/403 getrennt angezeigt |
| Tailscale aus, TLS-Fehler, DNS-Fehler, Timeout | Differenzierte Diagnose, keine ungeprüfte Erfolgsmeldung |
| Generierung und Streaming testen | Nur feste Testfragen nach Bestätigung; SSE-Erfolg getrennt von JSON-Planvalidierung |
| Freie KI-Antwort aktivieren; 4096 Tokens wählen | Sendevorschau nur aktuelle Frage; echte laufende Textdeltas, Anbieter/Modellhinweis |
| Ausgabelimit erreicht / SSE unterbrochen | Unvollständig markiert, nicht als voller Erfolg gezählt |
| Stop, neuer Chat, Chat schließen, Freigabe widerrufen | Aktive Anfrage beendet bzw. keine weiteren Deltas sichtbar; kein alter Stream in neuem Chat |
| Diagnose | HTTP- und Validierungserfolg separat, gemeldete Tokens oder —, Body-Bytezahlen, TTFT, Dauer; keine Rohfragen/-antworten oder Keys |
| Diagnose löschen / vollständiges Löschen der App-Daten | Kein verbleibender Diagnoseverlauf; laufende alte Messung darf gelöschten Verlauf nicht wiederherstellen |
| Englisch / Dark Mode / Dynamic Type | Verständliche Status- und Datenschutztexte, keine verdeckten Aktionen |

Auf einem isolierten Testdatensatz prüfen. Externe Testanfragen können Kosten verursachen. WIP-CI und TestFlight-Geräteabnahme getrennt; kein TestFlight-Upload ohne ausdrückliche Freigabe.

### Ergänzung zweite KI-Stufe / Hauptkarte
| Test | Erwartung |
|---|---|
| Hauptkarte mit/ohne Wetter, heller/dunkler Modus, große Schrift | KI-Chat und Heatmap beschriftet sichtbar, keine Überdeckung von Aufnahme/Tabbar/Zeitraumkarte |
| KI-Chat auf der Karte öffnen/schließen | Bestehender Chat öffnet sich direkt als Sheet |
| Heatmap aktivieren, Zeitraum wechseln, deaktivieren | Lade-/Fehlerzustand, korrekte Heatmap für Auswahl, ursprüngliche Strecken kehren zurück |
| Aufnahme bei sichtbaren Kartenaktionen | Aufnahmebedienung bleibt erreichbar |
| Gateway-Modellliste laden, 8192 auswählen, lange Frage | Gemeldete Gateway-Grenzen, effektives Budget in Sendevorschau; Kontextüberschreitung lokal abgelehnt |
| Anbieter/Endpoint/Key wechseln | Keine Übernahme fremder Modellgrenzen; erneuter Modellabruf |
| Streaming-Test / Modellliste / Planfehler / lokaler Chat | Getrennte HTTP- und Chat-Zähler; Live-Phase und Laufzeit; unbekannte Tokens als — |
| Diagnose löschen während eines Aufrufs | Gelöschter Verlauf wird nicht durch alte Messung wiederhergestellt |

### Paket 1 – Kontextregressionen
USA → Italien → unbekannte Kombination → Jahr; Zugfahrten November → nur Wochenenden → nur Busfahrten → Oktober → Karte. Rückfrage statt stiller Filterverlust bei nicht unterstützter Kombination. Neue Hauptfrage ohne versteckte Filter. DE/EN prüfen.

### Paket 2 – Chat
Neu generieren mit unverändertem Filter, externe Einmalfreigabe erneut erforderlich; freie Folgefrage mit Kontext aus/ an, vollständige Vorschau und nur Einzelfreigabe, Anbieterwechsel, Stop und unvollständige Antwort. Archiv ausdrücklich speichern, suchen, ansehen und löschen; kein Sync/Backup, Gesamtlöschung. Inline-Markdown ohne aktive Modell-Links.

### Paket 3 – Modelle
Modellliste für beide erlaubten Chatmodelle, jeweils Grenzwerte und tatsächlichen Payload prüfen. Sampling aus/an (nur freie Antwort), Anbieter-/Modellwechsel und erneute Freigabe. Qwen-Laufzeit und Slot-Freigabe nach Timeout separat testen; keine Brain-/Embedding-Freigabe.

### Paket 4 – Monitoring
Modellliste erneut laden; Gateway-Diagnose ausdrücklich bestätigen. Abfrage ohne Key 401, gültige Momentaufnahme mit Datum; unbekannte Werte —. Modellwechsel trennt Statistiken; Kostenschätzung nur bei vollständiger Usage und manuellen Raten. Bereinigten CSV-Text prüfen, keine Fragen/Antworten/URL/Key/Modellhash. Keine automatische Statusabfrage im Hintergrund.

### Paket 5 – Apple Intelligence
Verfügbares und nicht verfügbares Systemmodell prüfen; freie lokale Antwort streamt kumulative Snapshots ohne Duplikate, Stop/Reset, lange Eingabe, Modellwechsel. Lokaler Kontext bleibt getrennt vom externen Anbieter. Optionale Erläuterung bewahrt Originalfakten; kein Netzwerkzugriff für diese Pfade, keine PCC-Entitlement-Änderung.

### Paket 6 – verbindliche Abnahmematrix
| Bereich | Nachweis / verbleibender Test |
|---|---|
| Core | CI pro Commit, einschließlich UTF-8-Fragmentierung, Abschluss, fehlerhafter Usage, Kontext-/Payload-Isolation, Aktivitäten und Limits |
| iOS | Simulator-Build separat; physisches Gerät mit Apple Intelligence erforderlich |
| Ollama Llama | authentifizierter HTTPS-SSE-Live-Test über Tailnet-IP erfolgreich, keine lange vollständige 8192-Ausgabe behaupten |
| Ollama Qwen | Modellliste und Grenzwerte bestätigt; SSE 200, noch keine vollständige Textausgabe im begrenzten Test |
| OpenAI / Anthropic / Gemini / LM Studio / kompatibel | Vertrags-/Parser-Tests; jeweils mit ausdrücklich bereitgestelltem Schlüssel und festem synthetischem Prompt live prüfen |
| Abbruch/Widerruf | Session-Invalidierung implementiert; Stop während DNS/TLS/Generierung, Wechsel von Modell/Endpoint/Key und Neu-Chat am Gerät prüfen |
| Datenschutz | vollständige Sendevorschau, lokale Archivlöschung, kein ungeprüfter Kontextversand, Diagnoseexport, ASC-Datenschutzangaben manuell verifizieren |
| Apple PCC | nicht aktiviert; Apple-Managed-Entitlement und tatsächliche Laufzeitverfügbarkeit erforderlich |
| TestFlight | je Paket Commit und Apple-Build-ID getrennt prüfen; pending ist keine erfolgreiche Archivierung oder Installierbarkeit |

### Regression regionale Streckenabfragen
| Dialog/Test | Erwartung |
|---|---|
| Wo war ich in Norwegen? → Wie viel Strecke hab ich in Norwegen zurückgelegt? → Und davon 2022? → Wie viel davon mit dem Auto? | Lokale Auswertung, Gebiets-/Zeit-/Aktivitätsfilter erhalten, kein HTTP-Aufruf |
| Vergleiche das mit meinen Reisen nach Italien / Vergleiche 2022 mit 2024 | Zwei vergleichbare Datensichten; Unterschiede nur je Datenart bei vorhandenen Belegen |
| Zeige mir die längste Strecke auf der Karte | Längster belegter Quellweg je Datenart, Kartenhinweis nicht ausgeschnittene Segmente |
| Wie viele Kilometer bin ich 2024 in Niedersachsen mit dem Fahrrad gefahren? / English train query | Gebiet, Zeit, Verkehrsmittel kombiniert |
| Nicht unterstützte Mehrfachjahre oder mehrere Verkehrsmittel | Rückfrage statt stiller Ausweitung |
| Synthetische Binnen-/Grenz-/Zeit-/Lückenfälle und Google-Endpunkte | GPS anteilig, keine Grenzaktivität als sichere Binnenstrecke; getrennte Datenarten |
| Fehlende Ortsnamen in Trefferliste | Kein automatischer Versand; Bestätigung, max. 8 Koordinaten an Apple, nur temporäre Namen |
| Lange Antwort scrollen / Tastatur / große Schrift | Eingabe mit deckendem Hintergrund, keine überlagerten Antworttexte |
| HTTP 400 | Verständlicher Hinweis, lokaler nicht aufgelöster Fallback behauptet keine berechnete Strecke |

### Kartenrenderer – Maßstab und Gerätetest
- Welt-, Kontinent-, Regional-, Stadt-, Straßen- und maximalen Zoom prüfen, mit 30 Datentagen sowie Jahres-/Gesamtheatmap, hell/dunkel und Hybrid/Satellit.
- Normale GPS-Tracks: neun Web-Mercator-Detailstufen 0/3/6/9/12/15/18/21/24; feinste Stufe aus Originalkoordinaten, Bildschirmbreite 1,15–2,85 pt, separate dünnere gestrichelte Google-Start–Ziel-Verbindungen. Aufbereitung im Hintergrund, sichtbarkeitsgeprüfte begrenzte Segmente, pro Datenart ein Kontur- und ein Kern-Stroke. Keine Verbindungen über ungültige Punkte, Zeitrücksprünge oder bekannte Zeitlücken >30 min; Datumsgrenze geteilt. Nicht als Map-Matching ausgeben.
- Heatmap: pro Rasterpixel unterschiedliche Quellwege zählen (ein Weg einmal), feste logarithmische Skala 1–≥64, weicher Radius 5/4/3/2 px je Zoomgruppe, Kachelpadding und Weltwrap. Kacheln 256 px, begrenzter RAM-Cache, z0–24. Kein exakter Verkehrs-/Aufenthaltsdichtewert und keine Google-Endpunktlinien. Dichte je Zoomstufe, keine automatische Zeitraumänderung.
- Beim Zoomen, Verschieben, Umschalten, neuer Aufnahme und Zeitraumwechsel: Kamera erhalten, keine veralteten asynchronen Ergebnisse, Cluster der Aufenthalte lösen sich beim Heranzoomen; Heatmap bei z<13 blendet normale Besuchsmarker aus (Wegpunkte bleiben), Kartenattribution sichtbar. Tatsächliche FPS, Speicher und Kachelzeiten am iPhone messen; CI prüft nur Core und Simulator-Kompilierung.
- „Zeige mir die längste Strecke auf der Karte“ im leeren Chat, nach Zeitraum-/Verkehrsmittelfilter und Länderfrage: lokale Kartenbelege, keine externe API-Anfrage; gespeicherte GPS- und Aktivitätsdistanz getrennt, Datenqualitätswarnungen, kein Tagesgesamtwert.

### Karten-Finish – Kontrast und Interaktion
- Neutrale deckende Kartenflächen (Wetter, Ebenen, KI, Heatmap, Zeitraum, Aufnahme), native Tab-Leiste unverändert. Hell/Dunkel, große Schrift, VoiceOver und laufende Aufnahme prüfen. Kompakte Legende 1/8/≥64 mit separater GPS-Quellweganzahl; Zeitraum-Gesamtdistanz bleibt unverändert.
- GPS-Trackkern mit schmaler Kontrastkontur (zusätzlich 1,5 pt; Endpunktverbindungen 0,9 pt), helle Linien auf dunkler/Satellitenkarte, dunkles Grün auf heller Standardkarte. Zwei Strokes je Datenart, keine Geometrie- oder Distanzänderung. Option „Start–Ziel-Verbindungen“ unabhängig von normalen Tracks.
- Heatmap-Kernopacity 175–250/255 (vorher 125–250), abgestimmte Palette und unveränderte logarithmische Dichteskala/Zoomradius. Normale Besuchsmarker erst ab Zoom 13, Wegpunkte bleiben. Einheitliche kleine runde Marker mit Zahl/Symbol, Cluster antippen vergrößert den Ausschnitt; Markergröße und Tap-Ziele auf Gerät prüfen.
- Kartenattribution nutzt gemessene Kontrollhöhe plus deren unteren Abstand ohne nochmals addierten Safe-Area-Wert; prüfen, dass Apple-Attribution bei allen Layouts sichtbar und antippbar bleibt. Keine Behauptung über konkrete FPS oder Geräte-Lesbarkeit ohne Test.

### Import 2.0 – Regression und Lastabnahme
- JSON iPhone, semanticSegments, Records.json, monatliche timelineObjects (Aufenthalte und Aktivitätsendpunkte), ZIP CRC/mehrdeutige Archive und mehrere Dateien, GPX 1.0/1.1 mit mehreren Segmenten, Routen und Wegpunkten.
- Mehr als 40.000 Punkte im einzelnen GPX-Segment und Legacy-Rohdaten, gemeinsame Chunk-Endpunkte, kein künstlicher Weg zwischen GPX-Segmenten; fehlerhaftes Ende und unbekannte Formate abweisen. Keine durch den Import ausgelöste DB-Mutation vor Abschluss der Vorbereitung, Validierung und Freigabe. Sicherheitsgrenzen und wenig Speicher prüfen.
- Merge: identische Datei zweimal, auch überlappende Quellen; exakte Duplikate zählen, eigene Aufnahmen/GPX behalten. Ersetzen nur nach Bestätigung, bei komplett übersprungenen JSON-Einträgen vor dem Schreiben abbrechen. Fehler/Abbruch bei Tag N: Tage davor bleiben lokal gespeichert, aktueller nicht vollständig gespeicherter Tag rollt zurück; kein globaler Rollback.
- 100 MB/500 MB/1 GiB/2 GiB Testdateien (synthetisch, kein privater Verlauf), auf echten Geräten: Peak-RSS, CPU, Disk-Writes, Zeit, Frames/Hitches und Temperatur messen. Mit 128 Dateien, wenig Disk, iCloud-Dateiplatzhalter, App-Wechsel, Sperrbildschirm, Stromsparmodus, heißem Gerät, Systemabbruch und Force-Quit. Kein garantierter iOS-Hintergrundlauf und kein automatisches Wiederaufnehmen nach Force-Quit. Reimport im Merge-Modus.
- Fortschritt Byte-Copy/ZIP/JSON, GPX-Scan mit tatsächlichem Stream-Offset soweit verfügbar, sonst unbestimmt, Speicherphase exakte Tage; lokale Speicherung und iCloud-Sync trennen. Systemfortschritt ist phasengewichtete Näherung. Karten- und Statistikdaten nach Import aktualisieren; keine wiederholten teuren Gesamtscans pro Save. Import während laufender Aufnahme und Aufnahmestart (auch Siri) während Import abweisen; CloudKit-Konflikte separat testen.

Import zusätzlich: beschädigten späteren Tagesbatch vor dem ersten Save erkennen; Abbruch während Validierung ohne DB-Mutation; gewichtetem Gesamtfortschritt folgen (monoton, 100 % erst nach lokaler Nachbearbeitung), Phasenfortschritt und tatsächliche Restzeit-Schätzung getrennt prüfen.

Import-Recovery: Vorschau, Merge-Checkpoint, Pause/Resume nach Prozessende, Cursor-Korruption, Crashfenster DB-Save vor Cursor, Auto-Resume Opt-in, keine destruktive Wiederaufnahme, Speicherdruck und Kandidatenzählung prüfen. 2-Mio.-Punkte-Core-Benchmark separat von echter Geräteabnahme. Details in IMPORT-ARCHITEKTUR.


### Nachweisstand zum Referenzcode 9ceaccb (15.12.2026)
CI [49584888633](https://github.com/dev-roeber/iOS-App/actions/runs/49584888633): 94 Core-Tests/8 Suites, separater 2-Mio.-Punkte-Benchmark, statische Prüfungen und Simulator-Kompilierung bestanden. Diese Liste enthält weiterhin Testfälle, keine pauschalen PASS-Markierungen. Build 342 im Nutzer-Screenshot installiert, Commitzuordnung nicht bestätigt. Dark-Mode-Screenshots zeigen Karte/Heatmap/Cluster vor dem Karten-Finish; erneute Geräteabnahme nötig. Aktuelle Apple-Statusmomentaufnahme in XCODE-CLOUD.md.

### Zusätzliche Recovery-/Diagnosefälle
- Bestätigte Merge-Jobs: Crash vor Save, nach Save vor Cursor, nach Cursor vor Batchlöschung. Abgleich der tatsächlichen DB-Objekte, nicht nur der Zähler. Auto-Resume standardmäßig aus; einschalten und nach Neustart prüfen. Explizite Pause darf bei erfolgreicher Pausenmarkierung nicht automatisch fortgesetzt werden. Nicht lesbares Journal: kein Save; Verwerfen/Neuimport prüfen.
- Vorbereitete Daten ablehnen, Ersetzen nur explizit freigeben; keine automatische Wiederholung von Replace. Wiederaufnahme bei laufender Aufnahme blockiert. Importhistorie (max. 30, löschbar) nach Neustart prüfen; harten Crash nicht als regulären Historieneintrag erwarten.
- Prozessreserve und Thermal-Laststeuerung inkl. Abbruch nach maximal ca. 30 s bei anhaltender Reserve unter 128 MiB an Tagesgrenzen. Keine garantierte Obergrenze des Peak-RSS. Gerätebenchmark 100k/1m/2m/5m, Abbruch beim Hintergrundwechsel, keine SwiftData-Mutation. Tatsächliche Gerätewerte erfassen.
- CloudKit-Ereignisanzeige bei Sync aus/an, Erfolg/Fehler, zweites Gerät und parallele Änderung. Appweites Ereignis ist kein Abschlussnachweis eines bestimmten Imports.

Einzelpunkt-Regression: Google-iPhone-/semanticSegments-/Records-JSON sowie GPX-Einzelpunktsegment importieren; Vorschau erreichbar, je Einzelpunkt 0 m ohne künstlichen zweiten Punkt, gespeicherte Punktzahl erhalten. Gemischter 4.425-Tage-Test, ungültige Geometrie und korrupte Ablage weiterhin ablehnen. Bei erneutem Fehler Fehlercode, letzte Phase, Batch- und Recordnummer im Cockpit erfassen; keine Originalkoordinaten in Diagnose. Nutzerdatei nach aktualisiertem Build im Merge-Modus erneut prüfen, keine Datenlöschung voraussetzen.

## Motion Foundation (Paket 01)

Modus-, Ressourcen-, Haptik- und Geräteabnahme: [Motion-Architektur](MOTION-ARCHITEKTUR.md#abnahme). WIP-CI baut den Simulator, nicht das physische Gerät. TestFlight separat beauftragen.

### Paket 02 – UI Polish
- Karte, Heatmap, Aufnahme, Wetter und Fotos: gedrückt/losgelassen, deaktiviert, schneller Wechsel. Keine Karten-/Listen-Neuberechnung pro Animationsframe.
- Statistik/Heatmap/Tagessuche und Foto-Laden: echte Ladezustände; bei Minimal/Aus statische Anzeige, Foto-Fehler ohne Endlos-Spinner.
- Native Navigation, Sheets, VoiceOver, Dynamic Type, DE/EN, Dark Mode und Reduce Motion auf dem iPhone prüfen.


### Pakete 03–09 – Abnahme
| Bereich | Erwartung |
|---|---|
| Statistik | Gleiches Jahr bei Save/Remote/Import als aktualisierend markiert, andere Jahre nicht mit altem Filter verwechseln, Fehler + Retry; Zahlen-/Chart-Schalter, Auswahl per Picker und Touch |
| Karte | Einpassen bei GPS, Heatmap und leeren Daten; Marker/Cluster; Nutzerpan während async Load; Reduce Motion und Import |
| Replay | Echte zeitgestempelte GPS-Wege, 1/10/100×, Slider, Pause/Stop am Ende; Lücke >5 min ohne Marker; keine Google-Endpunkt-Wiedergabe; Hintergrund/Import/Minimal pausiert |
| Import/Aufnahme | Messwerte nur bei vorhandener Messung; max. 60 Punkte; GPS-Genauigkeit/Auto-Pause; keine Änderung an gespeicherter Strecke |
| KI | Deltas/Snapshots vollständig, Stop/Fehler/Reset; keine alte Generation; Scrollen nach oben verhindert Auto-Follow, Zurück-zum-Ende; Consent unverändert |
| Wrapped | Jahr/Monat/manuelle Reise, leere Zeiträume, Abbruch, keine externe Übertragung, Kartenbelege |
| Diagnose | 50k synthetische Punkte/20k Lookups, Abbruch, keine echten Standortdaten; Instruments-Signposts, FPS/RAM/Energie separat messen |

Keine physische Geräteabnahme durch Linux-Core-Tests oder Simulator-Kompilierung ersetzen.

## Release-Polish 2.0 (16.12.2026)

Verbindliche Geräte- und Freigabecheckliste: [RELEASE-2.0.md](RELEASE-2.0.md). Die neue Plausibilitätsprüfung verändert keine gespeicherten Standortdaten. Kein TestFlight-/Store-Release allein aufgrund grüner Core-Tests oder Simulator-Kompilierung. Google-Minutenzeitstempel, Konfliktlücken, identische Mehrfachwege, ungeprüfte Originalsumme, Jahresfilterwechsel während Laden, CloudKit-Save-Bursts, Temperatur nahe null, feste Tab-Leiste, Wrapped-Vorschau und Jahres-Snapshot-Wiederverwendung gesondert testen.
