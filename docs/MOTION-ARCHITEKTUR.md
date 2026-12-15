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

Reduce Motion bzw. bevorzugte Cross-Fade-Übergänge, Import/Benchmark, Speicherwarnung, ernsthafte thermische Belastung und optional Stromsparmodus begrenzen das Niveau auf Minimal. Automatisch reduziert zusätzlich bei Thermalzustand fair. Inaktive Szene oder critical setzen es auf Aus. Speicherwarnung bleibt bis zur nächsten Aktivierung wirksam; Stromspar-/Thermalwerte werden über Benachrichtigungen und bei Aktivierung aktualisiert. Haptik ist unabhängig vom gewählten Motion-Modus, aber bei Import/Benchmark, inaktiver Szene und critical aus. Keine Timer, CPU-/FPS-Polling, eigene Renderloops oder DB-Abfragen. Keine Garantie über bereits laufende Systemanimationen oder gemessene Energieersparnis.

## Anbindung in Paket 01

Bestehende explizite Animationen: Onboarding, Tageskarten-Vergrößerung, KI-Scrollen, Aufnahme-Pausenstatus, Rückblick-Überblendung. Haptik: Heatmap, Wegpunkt (nur Zuwachs), Aufnahmestart/-stopp und erfolgreicher Rückblick (nicht beim Zurücksetzen). Kamera: bestehendes Follow und Cluster-Zoom. Kein Umbau der Statistikpipeline, Karten-LOD, Heatmap, Importlogik oder KI-Streaming. Pakete 02–09 bleiben separat.

## Abnahme

Core-Tests prüfen Moduswahl und Priorität der Systemgrenzen, Haptik/Diagramm/Kamera-Schalter und Stromspar-Opt-out. iPhone-Prüfung: Einstellungen persistieren nach Neustart; Reset stellt Defaults wieder her; Reduce Motion und Stromsparmodus während Nutzung ändern; Import und synthetischen Benchmark starten; App in den Hintergrund und wieder aktivieren; Karte/Cluster, Aufnahme, Rückblick und Chat in allen Modi bedienen; VoiceOver, Dynamic Type, DE/EN und Dark Mode prüfen. Keine echten Standortdaten für Testfixtures. Instruments: SwiftUI/Animation Hitches, Allocations und Energie vor/nach Änderung. Geräte-/FPS-/Energieabnahme nicht durch Core-/Simulator-Kompilierung ersetzt.
