# LH2GPX 2.0

Schlanke iOS-App, um die eigene Standorthistorie anzusehen, Wege aufzunehmen und als GPX zu exportieren.
Neuaufbau ab Dezember 2026. Der alte Stand 1.x liegt in der Git-Historie (letzter Commit vor dem Neuaufbau: `13719fd`).

## Technik

- iOS 26, iPhone, Swift 6, SwiftUI
- SwiftData mit CloudKit-Sync (privater Container `iCloud.de.roeber.LH2GPXWrapper`)
- MapKit (MKMapView in SwiftUI), WeatherKit
- iOS-26-Design mit Liquid Glass in der Systemnavigation; kontrastreiche, deckende Kartenbedienflächen
- Apple Intelligence über Foundation Models (On-Device-Modell, kein Entitlement nötig): Tagesrückblick und lokale Abfrageplanung. Optionale externe Chat-Anbieter mit Einwilligung, lokaler Faktenabfrage und separatem freiem Streaming-Modus.
- `Packages/LH2GPXCore`: plattformneutraler Kern (Punkte, Distanz, GPX), auch unter Linux testbar

## Struktur

```
LH2GPX.xcodeproj        Xcode-Projekt (synchronisierte Ordner: neue Dateien ohne Projektänderung)
LH2GPX/                 App: Models (SwiftData), Views, Services
Packages/LH2GPXCore/    Kern-Bibliothek + Tests
ci_scripts/             Xcode-Cloud-Skripte
```

## Bauen und testen

- App: `LH2GPX.xcodeproj` öffnen, Scheme `LH2GPX`, auf iPhone oder Simulator starten.
- Kern-Tests: `swift test --package-path Packages/LH2GPXCore`

## Einmalig im Apple Developer Portal

1. Identifiers → iCloud Containers: `iCloud.de.roeber.LH2GPXWrapper` muss existieren.
2. App-ID `de.roeber.LH2GPXWrapper` → Capabilities: iCloud (CloudKit) mit diesem Container, Push Notifications.
3. Gleiche App-ID → App Services: WeatherKit.
4. Apple Karten braucht keine Capability.
5. Vor Production-Sync: Development- und Production-Schema prüfen; nur nach gesonderter Freigabe deployen. Ein TestFlight-Build allein belegt keinen funktionierenden Sync.

## Aktueller Stand (15.12.2026)

- Aktiver 2.0-Code: `claude/lh2gpx-v2-wip` (Entwicklung) und `claude/lh2gpx-v2` (TestFlight). `main` enthält weiterhin 1.x; keine 1.x-Implementierungen oder Testergebnisse auf 2.0 übertragen.
- Karte, Tage, Statistik, Mehr, Offline-Gebiete, Wetter und Aufnahme: implementiert. Wetterdaten hängen von WeatherKit, Freigaben und Verfügbarkeit ab. Tagesrückblick und freier lokaler Chat benötigen ein verfügbares, sprachkompatibles Apple-Modell; direkte lokale Abfragen funktionieren modellfrei.
- Motion Foundation: lokale Animations-/Haptikeinstellungen, zentrale Policy für Bedienungshilfen und Ressourcenstatus, vorhandene App-Animationen und Kameraaktionen angebunden. Diagramm-Animationen nutzen die zentrale Policy. [Motion-Architektur](docs/MOTION-ARCHITEKTUR.md).
- Motion-Ausbau: UI-Polish, beschriftete Statistikaktualisierung und Diagrammübergänge, Kartenfokus, GPS-Replay, begrenzte Importmesswerte, gebündeltes KI-Streaming, lokaler Wrapped-Rückblick und synthetischer Replay-Benchmark. Native Navigation und Liquid Glass bleiben erhalten. [Motion-Architektur](docs/MOTION-ARCHITEKTUR.md). CI-/Geräteabnahme dieses Ausbaus separat prüfen.
- Statistik: skalare ungeprüfte Vorschau, dann eine gemeinsame Hintergrundauswertung aller Jahresfilter. Plausibilitätsprüfung, byte-identische Mehrfachwege pro Kalendertag, Quellpriorität ohne Google-Doppelzählung; Originalwerte bleiben erhalten. In-Memory-Snapshots für Filter und Jahres-Wrapped, geschützte letzte Gesamtauswertung als Vorschau, gezielte lokale Aktualisierung mit Full-Scan-Fallback. Interaktive Monatsdiagramme standardmäßig letzte 24 Monate im Datenbestand, gesamte Historie umschaltbar. Heatmap nur auf der Hauptkarte. Keine gemessene iPhone-Beschleunigung; Geräteprüfung ausstehend. [Release-Abnahme](docs/RELEASE-2.0.md).
- Karte: beschriftete Direktaktionen KI-Chat/Heatmap, neun adaptive Geometriestufen, getrennte gestrichelte Start–Ziel-Verbindungen, Kontrastkonturen, interaktive Besuchscluster, Heatmap mit logarithmischer Quellwegdichte. Keine erfundenen Straßenverläufe. [Kartenarchitektur](docs/KARTEN-ARCHITEKTUR.md).
- Import: mehrere JSON/ZIP- oder GPX-Dateien, elementweises Parsing, geprüfte geschützte Tagesablage, Vorschau, tagesweise lokale Transaktionen, exakte Duplikate und konservative Kandidatenzählung, zwei Fortschrittsanzeigen, RAM-/Thermal-Steuerung, lokales Merge-Journal, optionale Wiederaufnahme und Historie. Kein garantierter iOS-Hintergrundlauf, kein globaler Rollback, kein exakter CloudKit-Prozentwert. [Importarchitektur](docs/IMPORT-ARCHITEKTUR.md).
- GPX-Export für Tag/Zeitraum mit begrenzter XML-Dateiausgabe und Schutzprüfung beim Transfer; optionale App-Sperre, Sichtschutz und maskierter Export mit Privatzonen/Endpunktschutz. Schutz gilt nicht automatisch für Siri, Spotlight, iCloud oder sämtliche Bildschirmaufnahmen. Geräte- und Datenschutzabnahme offen.
- KI: lokale typisierte Zeit-, Länder-, deutsche Bundesland-, Aktivitäts- und Reisefragen, Kartenbelege, optionale Ortsnamenermittlung. Externe Planung und freier SSE-Chat nur mit Freigabe; keine automatische Übertragung der Standortdatenbank. Optionale Einzelfreigabe für frühere freie Nachrichten, lokales Textarchiv, Modellbudgets und Diagnose. Apple PCC nicht aktiviert. [KI-Architektur](docs/AI-ARCHITECTURE.md).

## Nachweise und offene Abnahme

Referenzcode `9ceaccb33b8de309fd686bd765d8cd02136be141`: [CI 49584888633](https://github.com/dev-roeber/iOS-App/actions/runs/49584888633) mit 94 Core-Tests, statischen Prüfungen, separatem 2-Mio.-Punkte-Benchmark und erfolgreicher iOS-Simulator-Kompilierung (Xcode 27.2). Der Benchmark misst Core-Staging und Validierung, nicht iPhone, SwiftData oder iCloud. Apple-Buildstatus separat in [Xcode Cloud](docs/XCODE-CLOUD.md); Geräte-/Upgrade-/Synchronisierungs-/Energie- und Store-Abnahme offen. [Gerätetestplan](docs/TESTEN-UND-TESTFLIGHT.md). Keine Behauptung, dass 2.0 bereits öffentlich veröffentlicht wurde.
