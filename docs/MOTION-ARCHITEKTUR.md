# Motion Foundation (Paket 01)

## Schnittstellen und Einstellungen

Mehr → Anzeige → Animationen & Effekte. Fünf persistente, rein lokale UserDefaults-Schlüssel (`motion.*`): Modus (Automatisch, Erweitert, Ausgewogen, Minimal, Deaktiviert), Haptik, Diagramme, Kamera und Berücksichtigung des Stromsparmodus. Keine SwiftData-/CloudKit-Schemaänderung, kein Netzwerk. Standard: Automatisch (ausgewogen bei normalen Bedingungen), alle Schalter an. Vorschau und Rücksetzen verfügbar; DE/EN.

`MotionPolicy` im plattformneutralen Core löst Wünsche und Einschränkungen in einen unveränderlichen Wert auf. `MotionEnvironment` liefert ihn einmal pro Szene über `EnvironmentValues.motionPolicy`; `motion.animation(_:)` ist die zentrale SwiftUI-Abbildung. `motionFeedback` kapselt bedingte haptische Rückmeldungen. Kameraanimationen im bestehenden MKMapView verwenden `motion.camera`. Der Diagramm-Schalter und die Policy-Eigenschaft `charts` sind für Paket 03 vorbereitet; derzeit werden keine neuen Diagrammanimationen eingeführt.

| Typ | Erweitert | Ausgewogen | Minimal |
|---|---:|---:|---:|
| Mikro | 120 ms | 120 ms | 120 ms |
| Bedienelement | 180 ms | 180 ms | 120 ms |
| Zahl | 250 ms | 250 ms | aus |
| Inhalt (Überblendung) | 350 ms | 350 ms | 120 ms |
| Navigation | 400 ms | 400 ms | aus |
| Erfolg | 600 ms | 400 ms | aus |
| Kamera (SwiftUI-Token) | 900 ms | 400 ms | aus |

MapKit bestimmt die tatsächliche Dauer seiner nativen Kamerabewegungen selbst. Deaktiviert liefert für alle Typen nil. Systemnavigation, Scroll-Gesten, native Spinner und Liquid Glass bleiben unter Kontrolle von iOS; keine globale Abschaltung von UIKit-Animationen.

## Ressourcen und Bedienungshilfen

Reduce Motion, Import/Benchmark, Speicherwarnung, ernsthafte thermische Belastung und optional Stromsparmodus begrenzen das Niveau auf Minimal. Automatisch reduziert zusätzlich bei Thermalzustand fair. Inaktive Szene oder critical setzen es auf Aus. Speicherwarnung bleibt bis zur nächsten Aktivierung wirksam; Stromspar-/Thermalwerte werden über Benachrichtigungen und bei Aktivierung aktualisiert. Haptik ist unabhängig vom gewählten Motion-Modus, aber bei Import/Benchmark, inaktiver Szene und critical aus. Keine Timer, CPU-/FPS-Polling, eigene Renderloops oder DB-Abfragen. Keine Garantie über bereits laufende Systemanimationen oder gemessene Energieersparnis.

## Anbindung in Paket 01

Bestehende explizite Animationen: Onboarding, Tageskarten-Vergrößerung, KI-Scrollen, Aufnahme-Pausenstatus, Rückblick-Überblendung. Haptik: Heatmap, Wegpunkt (nur Zuwachs), Aufnahmestart/-stopp und erfolgreicher Rückblick (nicht beim Zurücksetzen). Kamera: bestehendes Follow und Cluster-Zoom. Kein Umbau der Statistikpipeline, Karten-LOD, Heatmap, Importlogik oder KI-Streaming. Pakete 02–09 bleiben separat.

## Abnahme

Core-Tests prüfen Moduswahl und Priorität der Systemgrenzen, Haptik/Diagramm/Kamera-Schalter und Stromspar-Opt-out. iPhone-Prüfung: Einstellungen persistieren nach Neustart; Reset stellt Defaults wieder her; Reduce Motion und Stromsparmodus während Nutzung ändern; Import und synthetischen Benchmark starten; App in den Hintergrund und wieder aktivieren; Karte/Cluster, Aufnahme, Rückblick und Chat in allen Modi bedienen; VoiceOver, Dynamic Type, DE/EN und Dark Mode prüfen. Keine echten Standortdaten für Testfixtures. Instruments: SwiftUI/Animation Hitches, Allocations und Energie vor/nach Änderung. Geräte-/FPS-/Energieabnahme nicht durch Core-/Simulator-Kompilierung ersetzt.

## Paket 02 – Global UI Polish

Gezielte Druckrückmeldung auf bisherigen Plain-Buttons (Kartenaktionen, Aufnahme, Wetter, Fotostreifen, Import-Hinweis): 0,97 Skalierung nur ab Ausgewogen; reduzierte Modi nur Deckkraft, Aus ohne zeitliche Animation. Symbolwechsel für Heatmap, Aufnahme, Kartenvergrößerung und Senden/Stoppen. Native Liquid-Glass-Buttons und Navigation bleiben erhalten; die Tab-Leiste minimiert seit dem Release-Polish nicht mehr; interaktiver Glaseffekt des Chat-Eingabefelds wird bei reduzierter Motion nicht angefordert. Sheet-Griffe für Import und Assistent. Reale Ladezustände in Statistik, Heatmap und Tagessuche mit lesbaren Texten; 200-ms-Verzögerung nur für die bestehende Ladeanzeige, keine künstliche Mindestwartezeit. Bei reduzierter Motion statische Sanduhr statt zusätzlichem Spinner in diesen Komponenten. Foto-Einblendung nach tatsächlichem Laden und Cancellation-Check. Keine globalen Karten-/Listenanimationen oder Änderung der Statistikaggregation. Native Systemeffekte verbleiben unter iOS-Kontrolle.

Geräteabnahme: Druck/Abbruch/Disabled-Zustände, Symbolwechsel, schnelles Navigieren, Ladefehler, VoiceOver und Reduce Motion, Hintergrund/Import; Karten-Kontrast und Dark Mode prüfen. Keine gemessenen FPS-/Energieergebnisse.

## Paket 03 – Statistics Motion
Die zweistufige Statistikabfrage besitzt seit dem Release-Polish eine ungeprüfte skalare Vorschau und einen gemeinsamen Detaildurchlauf mit In-Memory-Snapshots aller Jahresfilter. Bei Invalidierung desselben Filters bleibt der bisherige Snapshot sichtbar und wird als Aktualisierung gekennzeichnet; bei Fehler bleibt der Snapshot mit Retry erhalten. Filterwechsel weiterhin ohne fremde Vorjahreswerte. Zahlenübergänge nur auf KPI-Texten, Diagramm-Metrikwechsel nur auf Monatschart und nur bei aktivem Diagramm-Flag. Auswahl von Verkehrsmitteln per Diagramm/Picker und Wochentags-Hervorhebung. Keine Animation während Scrubbing, keine per-frame DB-Abfragen, keine fiktiven Anteile bei überlappenden Quellen.

## Paket 04 – Map Motion
Karteninhalt-Einpassaktion mit echtem GPS-/Heatmap-Begrenzungsrechteck, automatische Folge-Fits nur nach erstem Fit und gemäß Kamera-Policy; bestehender Gesten-/Revisionsschutz bleibt erhalten. Selektierte Einzelmarker erhalten einmalige, reduzierte Skalierung, beim Deselektieren/Wiederverwenden zurückgesetzt. Clusterzoom und Follow weiterhin zentral gesteuert. Keine Neuberechnung von LOD oder Heatmap pro Animationsframe. Neu sichtbare Heatmap-/Streckenrenderer können einmalig über fünf Schritte in 225 ms eingeblendet werden; maximal drei Renderer, keine Geometrie-/Kachelneuberechnung durch die App. Policy-Wechsel/Abbau beenden den Effekt. Keine 3D-Flugpfade; reale Renderkosten und optische Wirkung noch messen.

## Paket 05 – Route Replay
Tagesdetail → Streckenwiedergabe → GPS-Weg. Core validiert bis zu 50.000 Originalpunkte und mindestens zwei eindeutige Zeitpunkte; identische Positionen mit gleicher Zeit werden zusammengefasst, widersprüchliche Positionen desselben Zeitpunkts entfallen und trennen Segmente. Keine erfundenen Zeitstempel, keine Google-Aktivitäts-Endpunkte. Strikt absteigende Zeitstempel bleiben ungültig. Binäre Zeitsuche, interpolierte Position/Höhe und aus Segmentlänge/Zeit geschätztes Tempo; 5-Minuten-Lücken trennen Linien und zeigen keine Position. Keine Verknüpfung mehrerer Wege oder erfundene GPS-Daten. 1/10/100×, Play/Pause, Zeitregler und expliziter Kamera-Fokus. Statische MKPolyline-Geometrie einmal je Karteninstanz, 4-Hz-Zeitupdate nur während expliziter Wiedergabe. Hintergrund/Import/Benchmark oder Minimal/Aus pausieren (manueller Zeitregler bleibt). Tests für Zeitordnung, Lücken und Datumsgrenze; reale Kartenperformance und Antimeridian-Kamerafit offen. Synchronisierte Höhenstichproben (max. 128), Zeitmarker und separat gekennzeichnete zeitgleiche Besuchsdaten (max. 256 Tagesbesuche). Keine Videoexporte.

## Paket 06 – Import & Live Recording
Import-Cockpit zeigt echte Leserate und Prozess-Speicherreserve als getrennte, auf 60 Punkte und mindestens eine Sekunde Abstand begrenzte Punktdiagramme; nur während geöffneter Ansicht, keine zusätzliche Messschleife. Fehlende Werte bleiben fehlend. Fortschritt/Anzahlen beachten Motion-Policy (während Import keine aufwendigen Zahlenanimationen); Indeterminate-Ersatz bei reduzierter Motion. Aufnahme zeigt echten Pausenstatus, GPS-Genauigkeit (auch bei abgelehnten ungenauen Messungen) und lokale Distanzübergänge; keine Änderung an gespeicherter GPS-Geometrie, Import-Commit/Recovery oder Berechtigungen. Live Activity, Hintergrund-Visualisierungen und Gerätebenchmark nicht enthalten.

## Paket 07 – AI Motion
SSE-Deltas und lokale Volltext-Snapshots werden für die Präsentation maximal ca. 10-mal/s veröffentlicht (ereignisgesteuert, kein zusätzlicher Timer); finaler Text bei Abschluss/Fehler/Stop wird vollständig geflusht. Während Streaming kein wiederholtes Markdown-Parsing; nach Abschluss wieder sichere Formatierung ohne aktive Links. Auto-Follow nur wenn nicht manuell weggescrollt; explizite Rückkehr zum Ende. Statuslabel unterscheidet echtes Streaming von Vorbereitung, vorhandene Quellenkarten zeigen Beleganzahl; kein erfundener Tool-Fortschritt. Keine Änderung an Consent, Provider-Freigaben, Datenschutz oder Modellwahl. Quellenbelege je Tag der aktuellen 40er-Seite als auswählbares Diagramm; keine Umdeutung in Strecke und keine generative Zusatzvisualisierung.

## Paket 08 – LH2GPX Wrapped
Statistik → LH2GPX Wrapped. Jahres-/Monatsauswahl über Datum, Reise als ausdrücklich manuell gewählter Zeitraum (max. 366 Tage). Lokale StatsModel-Auswertung mit Cancellation, keine externe KI/Geocodierung. Vier manuell navigierbare Karten (optionale zeitgesteuerte Wiedergabe bei ausreichender Motion-Policy): Strecke/Tage/Punkte, Monatsdiagramm, Rekorde und häufigste gespeicherte Orte. Motion-gesteuerte Überblendung, Karte/Statistik als vorhandener Zeitraum-Drilldown. Keine automatische Reiseerkennung, Länderstatistik, Bild-/Videoexport; keine Standortfreigabe durch den Rückblick.


## Paket 09 – Performance & Quality Assurance
Core-Regressionsprüfungen für Replay-Zeitordnung, Lücken, Datumsgrenze, Stream-Deltas/Snapshots und synthetische 50.000-Punkte-/20.000-Lookup-Last. Mehr → Animationen & Effekte → Motion-Diagnose: auf Anfrage tatsächlich gemessene Core-Wandzeit auf dem ausführenden Gerät, kein FPS/RAM/Energieersatz. Abbruch bei Verlassen/Hintergrund/Import/Aufnahme/Temperaturgrenze. Signposts Statistics/Prepare, Statistics/Complete und Replay/Prepare für Instruments, neben vorhandenen Import-Signposts. Keine Standortdaten als Fixtures.

Geräteabnahme offen: iPhone mit identischem Build und gleicher Datensatzgröße; Instruments SwiftUI/Animation Hitches, Allocations, Time Profiler und Energy Log; Baseline gegen Ausbau bei gleicher Aufgabe, FPS/Hitches/P95-Framezeit, Peak-RAM, thermische Entwicklung, Energie und Laufzeit protokollieren. Reduce Motion, VoiceOver, Dynamic Type, DE/EN, Dark Mode, iOS 26.0 und aktuelles iOS prüfen. TestFlight-Upload und installierbarer Build separat verifizieren.
