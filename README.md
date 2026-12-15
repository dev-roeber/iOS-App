# LH2GPX 2.0

Schlanke iOS-App, um die eigene Standorthistorie anzusehen, Wege aufzunehmen und als GPX zu exportieren.
Neuaufbau ab Dezember 2026. Der alte Stand 1.x liegt in der Git-Historie (letzter Commit vor dem Neuaufbau: `13719fd`).

## Technik

- iOS 26, iPhone, Swift 6, SwiftUI
- SwiftData mit CloudKit-Sync (privater Container `iCloud.de.roeber.LH2GPXWrapper`)
- MapKit for SwiftUI, WeatherKit
- Liquid Glass (Pflicht, iOS-26-Design)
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
5. Vor TestFlight: CloudKit Console → Schema „Deploy Schema Changes“ nach Production.

## Stand

- [x] Gerüst: Projekt, Entitlements, Datenmodell
- [x] Design „Gelände“: Farben (Asset-Katalog, hell/dunkel), `Design/Theme.swift`, Tabs Karte / Tage / Statistik / Mehr. Liquid Glass nur in der Bedienebene
- [x] Höhenlinien: auf dem Gerät aus „Terrain Tiles on AWS“ (Terrarium) berechnet, Kachel-Overlay auf MKMapView, Plattencache 300 MB für offline
- [x] Import Google-Zeitachse (iPhone-Export, Android `Timeline.json`, `Records.json`) und GPX; direkter ZIP-Import mit begrenzter, geprüfter Extraktion.
- [x] GPX-Export (Tag oder Zeitraum, Aufenthalte als Wegpunkte)
- [ ] Wetter pro Tag (Grundgerüst vorhanden)
- [ ] Tagesrückblick mit Apple Intelligence (Grundgerüst vorhanden)
- [x] Aufnahme eigener Wege (Hintergrund, Zwischenspeicher, Wiederherstellung)
- [x] Fragesuche mit Apple Intelligence in „Tage“ (Zeitraum und Ort aus der Frage, ohne KI Textsuche)
- [ ] Sync-Test auf zwei Geräten, TestFlight

## KI und Datenschutz
- Standortfragen werden lokal ausgewertet; Länder-Folgefragen wie „Und in Italien?“ und Zeitraumkorrekturen behalten den lokalen Kontext.
- Optionale externe Anbieter unterstützen Abfrageplanung und einen separat aktivierten freien Textmodus (SSE). Der freie Modus erhält keine Datenbank, keinen früheren Chat und keine Standortbelege; Antworten sind keine verifizierten Standortfakten.
- Mehr → KI und Datenschutz: Modellliste, synthetischer Generierungs-/Streaming- und Abfrageplanungstest, getrennte Tokenlimits, lokale Diagnosehistorie mit Live-Phasen, getrennten Chat-/API-Zählern, Latenzverlauf und gemeldeten Gateway-Budgets. Fehlende Messwerte bleiben unbekannt. Keychain, HTTPS, Freigaben und Widerruf bleiben erhalten.
- Entwicklungs- und Abnahmezustand: [KI-Architektur](docs/AI-ARCHITECTURE.md), [iPhone-Test](docs/TESTEN-UND-TESTFLIGHT.md). Bis zur bestätigten CI- und Geräteabnahme keine Release-Zusage.

Auf der Hauptkarte: beschriftete Direktaktionen KI-Chat und Heatmap oberhalb der Zeitraum-Zusammenfassung; Gerätelayout separat abnehmen.

Lokaler Kontext: typisierte Ziel-, Reise- und Zeitraumfilter; klassifizierte Verkehrsmittel mit Wochenendfiltern; unbekannte Folgefragen bleiben lokal.

Chat: letzte Antwort neu erzeugen, Inline-Markdown, ausdrücklich gespeicherte lokale Textkopien und optionale Einzelfreigabe für frühere freie Nachrichten.

Privater Ollama-Gateway: zwei explizit erlaubte Chatmodelle mit unterschiedlichen Policy-Limits; optionale gemeldete Samplingparameter. Qwen-Generierung noch nicht abgenommen.

Monitoring: manuelle private Gateway-Momentaufnahme, modellbezogene lokale Messwerte, optionale manuelle Kostenschätzung und bereinigter Diagnoseexport.

Apple Intelligence: freier lokaler Streaming-Chat und separat gekennzeichnete lokale Erläuterung vorhandener Fakten; kein PCC ohne Managed Entitlement.

Qualität: CI mit Core-, Simulator- und statischen Konfigurationsprüfungen. Live- und Geräteabnahme je Anbieter bleibt ausdrücklich getrennt.

Regionale Streckenabfragen: Länder/Bundesländer, Zeit und klassifiziertes Verkehrsmittel kombinierbar; GPS-Teilwege und Google-Aktivitätswerte getrennt, Kartenbelege und optionale Ortsnamen nach Bestätigung. Siehe KI-Architektur für Grenzen der Berechnung.

Karte: mehrstufige zoomabhängige GPS-Geometrie, dünne adaptive Linien, separate gestrichelte Aktivitätsverbindungen, Heatmap mit lokaler logarithmischer Routendichte und Zoomradius. Keine Veränderung der Originaldaten.

Karten-Finish: neutrale kontrastreiche Bedienelemente, kompakte Dichteskala, kontrastierte Trackkontur, kompakte interaktive Besuchscluster und optional ausblendbare Start–Ziel-Verbindungen.

Import: mehrere JSON/ZIP- oder GPX-Dateien, geschützte zweiphasige Importablage, lokales Fortschrittscockpit, exakte Duplikaterkennung pro Tag, expliziter Google-Ersetzen-Modus und optional systemverwalteter iOS-26-Hintergrundauftrag. Geräte-/Lastabnahme offen; siehe Importarchitektur.

Import: Vorschau vor Speicherung, lokale Merge-Checkpoints mit optionaler Wiederaufnahme, Importhistorie, speicherabhängige Laststeuerung und appweite CloudKit-Exportereignisse; tatsächliche Geräte- und Synchronisierungsabnahme offen. Details: [Import-Architektur](docs/IMPORT-ARCHITEKTUR.md).
