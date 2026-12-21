# LH2GPX Tracker – Produktanforderungen

## Status der Optimierungspakete (21.12.2026)

O01–O04 inzwischen teilweise umgesetzt. [Aktueller Code-, Test-, Build- und Abnahmestand](O01-O04.md). Die nachfolgenden Anforderungen bleiben als Zielbild unverändert; keine vollständige Abnahme.

## Ergänzende plattformübergreifende Optimierungs-Roadmap O01–O18 · 21.12.2026

**Nutzerentscheidung, 21.12.2026:** Alle O01–O18 sind geplante Entwicklungsarbeiten und werden **vor R01–R12** priorisiert. Vollständige gemeinsame [Optimierungs- und Erweiterungsplanung O01–O18](https://github.com/dev-roeber/LH2GPX_Webseite/blob/a75a31ba2d6635edd09d0ad7fb599dd2f9911551/ROADMAP.md) im Web-Roadmap-[PR #110](https://github.com/dev-roeber/LH2GPX_Webseite/pull/110); der Obsidian-Projektstand bleibt kanonisch. Bestehende Anforderungen, frühere Pakete und Historie behalten; überschneidende R-Arbeiten einmal im jeweiligen O-Paket umsetzen und nachweisen. Kritische Sicherheit, Datenintegrität, Datenschutz und notwendige API-/Migrationsvoraussetzungen nicht aufschieben. Keine Implementierungs-, Merge-, Deployment- oder Release-Freigabe. Prüfgrundlage des vorangegangenen Audits: Web fae20c7, iOS 53044e1, Android 8266729. Vor Paketstart aktuellen Main-/Entwicklungsbranch, API-Vertrag, CI und Vault vergleichen.

### iOS-Arbeitsumfang (geplant)

| Paket | Beitrag der iOS-App |
|---|---|
| O01 | Messgenauigkeit, Quellen, Zeitstempel, Lücken unverändert übertragen; Original-/Qualitätsansicht, keine stille Glättung. |
| O02 | Importvorschau, persistenter Auftragsstatus, Fortschritt, Fehlerbericht, Wiederaufnahme; einheitliches serverseitiges Importzentrum und eigene OS-Grenzen. |
| O03 | W3 selektiv integrieren; kontoabhängige Namespaces, persistentes Journal, stabile IDs, Delta-Feed, Paging, Tombstones, Konflikte, Fotos/Zonen, Retry/Backoff, Kompression, WLAN/Mobilfunk und Sync-Cockpit. |
| O04 | Sieben adaptive Profile (Energiesparend, Alltag, Spaziergang, Sport, Fahrzeug, Präzision, Individuell), zusätzliche Sensoren, zuverlässige Offline-Aufzeichnung/Recovery, Energie, Aufbewahrung, je Empfänger unabhängiger Versand. |
| O05 | Gerätebezogene Live-Übertragung samt verfügbarer Telemetrie, Verbindungs-/Lückenstatus, getrennte Einwilligungen und Freigabe/Widerruf. |
| O06 | Native MapKit-Ansichten, Kartenstile, adaptive Darstellung, Serverfilter, Karten-/Zeit-/Profilverknüpfung, Vergleich/Suche/Favoriten im geeigneten App-Umfang. |
| O07 | Adaptive 3D-Ansichten und Reise-/Jahresrückblick an gemeinsame Daten anbinden; reduzierte Bewegung, geeignete native/Web-Darstellung, Hardwaretests. |
| O08 | Punktdichte, Aufenthaltsdauer, Besuchs-/Streckenhäufigkeit etc. nach gemeinsamen Aggregationen anzeigen; Filter und Vergleich. |
| O09 | Tage/Kalender/Zeitleiste mit Aufenthalten, Bewegungsart, Lücken, Wetter/Höhenprofil/Fotos, Kartenbezug und Korrekturmöglichkeit. |
| O10 | Gemeinsame serverseitige Statistik, interaktive Diagramme, Drill-down, Offline-Status, Zeitzone und keine Doppelzählung. |
| O11 | Persönliche Orte/Regionen, Rekorde, Reisen, Berichte und definierte Entdeckungsmaße. Optionale KI nur datenschutzgerecht. |
| O12 | WeatherKit und serverseitige historische Wetterdaten abgestimmt nutzen; Ort/Zeit/Provenienz/Einheiten, Cache und Attribution. |
| O13 | Fotos mit tatsächlicher Aufnahmezeit/GPS, manuelle Korrektur, Galerien/Alben/Notizen/Favoriten, optimierter Upload, erneuter Abgleich, optional Original. |
| O14 | Ausgewählte/gefilterte Tracks exportieren; gemeinsame Serverjobs und Freigabevorschau, Privatzonen, Ablauf und Widerruf. |
| O15 | Konto-/Gerätewechsel isolieren, Rechte, Sitzungen, Zonen/Löschungen/Cache-Invalidierung; keine externen Segmentbrücken, alte Exporte sperren. |
| O16 | Gelände-Design beibehalten, native Liquid Glass-Controls wo verfügbar, iPad, Dynamic Type, VoiceOver und reduzierte Bewegung, konfigurierbares Cockpit. |
| O17 | App-Vorschauen, konsistente Hilfen und Release Notes; keine privaten GPS- oder Kontoaktivitäten an Marketing-Analytics geben. |
| O18 | Versionierte API-Verträge, gemeinsamer Integrations-, Offline-, Last-, Upgrade-, Datenschutz- und Gerätetest; datensparsame Fehlerdiagnose. |

### iOS-spezifische Umsetzungsvoraussetzungen

- O03: insbesondere W3-Kontodatenisolation nachprüfen; beim Kopplungs-/Kontowechsel darf weder alter lokaler Webkonto-Cache noch Export/Synchronisierung unter neuer Identität zugänglich sein. Teilseiten/Fehler nicht als vollständigen Sync behandeln.
- O04: bisherige Empfänger (devroeber, Dawarich, OwnTracks, Traccar, generische REST-API, MQTT, Home Assistant) und individuelle Modi erhalten; pro Ziel separate Einwilligung, stabile ID und dauerhafte Bestätigung. Webplattform bleibt eigenständig; kein Zwang zur Nutzung externer Empfänger.
- ActivityKit-Bridge und Widget-Vorlage sind Ausgangspunkt, vollständiges Widget-Extension-Target für Lock Screen und Dynamic Island, Home-/Sperrbildschirm-Widgets, Siri/Kurzbefehle, Control Center, Apple Watch als Companion und eigenständig; CarPlay nur vorbehaltlich Apple-Freigabe. CloudKit optional nach Klärung gegenüber Webkonto (keine Zugangstokens; frühere bestätigte Anforderungen bleiben erhalten). Signing-Ressourcen, Bundle-ID, Provisioning, bestehende Entitlements und Xcode-Cloud-/TestFlight-Pipeline bewahren. Keine Änderung an Apple Developer Portal oder produktivem CloudKit-Schema.
- Abnahme auf realen iPhones/iPads und später Watch: 24 Stunden Offline unter dokumentierten OS-Bedingungen, Prozessende/Neustart soweit OS-zulässig, Netzwechsel, Widerruf, geringer Speicher, Energie, Rechte, große Strecken, Wiederholung, keine verlorenen bestätigten Punkte und keine unzulässigen Koordinaten. CI allein ist keine Geräteabnahme.

**Umsetzungsfolge:** 1 O01/O02/O03/O04/O15/O18; 2 O05/O06/O08/O09/O10/O14; 3 O07/O11/O12/O13; 4 O16/O17. Design, Barrierefreiheit und Tests laufen fortlaufend. Danach verbleibende R01–R12-Arbeiten/Release-Abnahme.

---

**Verbindliche Signing-Vorgabe (16.12.2026):** Bestehende Zertifikate, Kennungen (einschließlich App-ID/Bundle-ID), Provisioning-Profile und Developer-Team weiterverwenden. Keine vorhandenen Zertifikate oder Profile widerrufen, löschen, ersetzen oder ohne ausdrückliche Abstimmung neu erzeugen; keine Änderung der Identität im Apple-Portal. Automatisches Signing wie im archivierten Projekt, bestehender iCloud-Container `iCloud.de.roeber.LH2GPXWrapper`, bisherige CloudKit-, Push- und WeatherKit-Entitlements. Tatsächlicher Gültigkeits-/Zuordnungsstatus im Apple-Portal nicht live überprüft. Falls das geplante watchOS-Target eine eigene Kennung oder zusätzliche Profile benötigt, zuerst vorhandene Ressourcen prüfen und die nötige Ergänzung mit Sebastian abstimmen; iOS-Ressourcen bleiben unverändert.

## Verbindliche Nutzerentscheidungen · 16.12.2026

- Name LH2GPX Tracker; öffentliche App-Store-App; umfangreich und modular.
- iPhone, iPad, Apple Watch; Apple Liquid Glass als Designziel.
- Trackingmodi manuell, dauerhaft soweit das Betriebssystem erlaubt, automatisch bei Bewegung, auswählbar.
- Individuell einstellbare GPS-Erfassungsintervalle; mehrere Übertragungsempfänger gleichzeitig; Live-, Intervall- und WLAN-Modus auswählbar.
- Apple WeatherKit, CloudKit und Apple Karten weiterhin verwenden; bestehende GitHub → Xcode Cloud → TestFlight-Pipeline erhalten.
- Eigenständige Webanwendung bleibt separat.

## Weitere bestätigte Anforderungen · 16.12.2026

- Native Empfänger: devroeber, Dawarich, OwnTracks, Traccar, generische REST-API, MQTT und Home Assistant; gleichzeitige unabhängige Übertragung an mehrere ausgewählte Ziele.
- Zusätzliche Messfelder: Geschwindigkeit, Höhe, Bewegungsrichtung, GPS-Genauigkeit, Akkustand, Bewegungsart, Wetterdaten, Luftdruck, Beschleunigung, Schrittzahl; je nach Berechtigung und Gerätesensorik.
- CloudKit-Synchronisierung: Einstellungen, GPS-Verlauf, aufgezeichnete Strecken, Empfängerkonfiguration ohne Zugangstokens und Statistiken.
- Apple-Integrationen: Live Activities, Dynamic Island, Home- und Sperrbildschirm-Widgets, Siri/Kurzbefehle, Control Center, CarPlay (vorbehaltlich Apple-Freigabe).
- Apple Watch als Companion und eigenständig; lokale Aufbewahrung individuell einstellbar.
- Weitere Produktideen zur Auswahl gewünscht. Die obigen Anforderungen sind Zielumfang, nicht bereits implementierte Funktionen.

## Abgleich vom 20.12.2026 · `652cdc9`

Der [Funktionsstand](../README.md) umfasst die vier Tabs und den Abgleich mit LH2GPX Web. Die Anforderungen vom 16.12. sind Zielumfang. Für die eingebaute Webanbindung sind QR-Kopplung, HTTPS und Gerätefreigaben implementiert. Die Aufzeichnung kann unabhängig vom Live-Versand laufen.

### Befunde und Abnahmekriterien

1. **Ungesendete Punkte beim Ausschalten.** In `RecordingTabView` ruft „Aus“ die Methode `stopLive()` auf. Sie leert standardmäßig den Puffer. `SyncModel.attach` überspringt Punkte, die dem Live-Puffer übergeben wurden. Offline aufzeichnen, Live ausschalten, Aufnahme beenden und nach Neustart jeden Punkt lokal nachweisen. Versand erst mit passender Freigabe.
2. **Wiederherstellung.** `drainRestoredLivePoints` entfernt die Quelldatei vor der Übernahme. `try? store.record` unterdrückt Schreibfehler. Unterbrechung und vollen Speicher simulieren. Erst nach dauerhaft bestätigter Übernahme darf die Quelle entfallen.
3. **Privatzonen.** Der Änderungsfeed setzt `loaded` zurück. Die Einzelansicht liest die alte Punktdatei direkt. Nach einer Zonenänderung ohne WLAN prüfen, dass weder Detailansicht noch Einzelexport veraltete Koordinaten zeigen.
4. **Große Konten.** Bei mehr als einer fehlenden Strecke lädt `loadAllPoints` sämtliche sichtbaren Strecken in eine Data-Antwort. Speicher, Datenmenge und Wiederaufnahme messen. Wiederholte Zonenanlage nach verlorener Antwort auf Duplikate prüfen.
5. **Geräteabnahme.** Sperrbildschirm, Hintergrundbetrieb, Netzwechsel, Widerruf, Neustart, Energiebedarf, Upgrade und Export auf iPhone und iPad prüfen.

Noch offen sind insbesondere unabhängige Versandjournale für mehrere Empfänger, zusätzliche Sensoren, Apple-Watch-Target und Systemintegrationen. WeatherKit und CloudKit sind als Berechtigungen vorbereitet. Für den aktuellen Abgleich ist das Webkonto maßgeblich. CarPlay und zusätzliche Signing-Ressourcen erfordern gesonderte Prüfung.

## Historischer Zwischenstand vom 16.12.2026

Vorläufige Basis iOS/iPadOS 17, iPhone/iPad-Zielfamilie, Apple-MapKit-Ansicht des letzten akzeptierten Punkts, GPS-Mindestintervall 1–300 s in der UI (Standard 10 s; pro App-Lauf, nicht persistent). Manual-Tracking und manuelle Einzelziel-Testübermittlung aus 0.1.0; Hintergrundmodus eingerichtet, nicht auf Gerät bestätigt. CloudKit-/Push-/WeatherKit-Entitlements aus der archivierten v2-Konfiguration wieder eingebunden, keine Änderung an Apple Developer Portal, Production-Schema oder Cloud-Daten. Noch kein WeatherKit-Abruf, keine CloudKit-Synchronisierung, kein watchOS-Target, kein vollständiges Liquid-Glass-Redesign. Native Standard-Controls; Systemdesign auf aktuellen OS-Versionen abhängig von SDK und Laufzeit. Erster TestFlight-Build auf ausdrücklichen Nutzerauftrag ausstehend; GitHub-Core- und unsignierter Simulator-Build des letzten Code-Commits 8400388 erfolgreich (Push-Run 49876058372). Signierter Apple-Archiv-Build und Geräteabnahme offen.

## Vorgeschlagene Umsetzungsreihenfolge (keine Detailfreigabe)

1. Tracking-Kern: explizite Moduswahl, dauerhafte Einstellungen, Berechtigungsablauf, Lifecycle/Recovery, Bewegungsfilter, adaptive Energieprofile, zeitlich und räumlich definierte Qualitätsfilter. Keine Garantie lückenloser 24/7-Aufzeichnung nach Force-Quit oder bei OS-Suspendierung.
2. Persistenter Versandjournal-Store: je Punkt eigene Zustände pro zuvor bestätigtem Empfänger, stabile Punkt-ID, atomare Bestätigung, Backoff/Retry, Netzwechsel, Keychain je Empfänger, keine Übermittlung an neu hinzugefügte Ziele ohne Einwilligung; Löschpolitik nach Bestätigung aller vorgesehenen Ziele. Übertragungsscheduler für Live/Intervall/WLAN/manuell, Hintergrund nur OS-konform.
3. Apple-Karten: Live-Position und Route, Layer, iPad-Layout. Native Liquid-Glass-Navigation auf iOS/iPadOS 26+ und lesbare Fallback-UI für unterstützte ältere Systeme.
4. WeatherKit: optionaler Wetterabruf für Standort/Streckenabschnitt, Cache, Abrufzeit und Attribution, Fehlerzustände; keine Wetteranfrage für jeden GPS-Punkt.
5. CloudKit: privater Container, opt-in Sync, klare Datentrennung zur Alt-App, Konflikt- und Löschmodell, keine Zugangstokens in CloudKit, Schema erst nach Prüfung separat freigeben.
6. Apple Watch: Companion-Target, eigene GPS-Sitzung, eigenständige Offline-Pufferung, WatchConnectivity, Schutz vor doppelter Aufzeichnung; Gerätegrenzen und Batterietests.
7. App-Store-Hardening: reale iPhone/iPad/Watch-Tests, Energie-/Offline-/Upgrade-/Berechtigungsabnahme, Datenschutzangaben, Accessibility, Lokalisierung, App-Store-Metadaten. Keine automatische Veröffentlichung.

## Zum damaligen Zeitpunkt offene Produktentscheidungen

Priorisierung der Empfänger, konkrete Protokollversionen, API-Verträge und Authentifizierung; geräteabhängige Messraten und Berechtigungen; Standardwerte und Aufbewahrungsregeln, CloudKit-Konflikte und Sync-Einwilligung; Mindest-OS, Verhalten bei reduzierter Genauigkeit und weitere Produktideen. Mögliche CarPlay-Freigabe und Watch-Signing gesondert prüfen. Bis zur Freigabe keine produktiven Endpunkte vorkonfigurieren oder automatische Standortweitergabe aktivieren.

## Entwicklungszweig feat/gps-tracker-w2-20261220

Die oben beschriebenen Risiken wurden im separaten W2-Zweig bearbeitet. Die ursprüngliche Fassung 652cdc9 bleibt der Vergleichsstand.

- Die Live-Warteschlange wird als zusammenhängender Schreibvorgang übergeben. Eine gespeicherte Kennung verhindert eine doppelte Übernahme desselben Puffers nach einem Abbruch. Fehler stoppen die Aufnahme mit einem Hinweis. Wenn der Speicher vollständig ausgefallen ist, kann auch der letzte Punkt nicht garantiert werden.
- Ungültige Streckendateien und ausstehende neue Privatzonen sperren den Zugriff auf die Punkte. Die Freigabe erstellter Exporte wird beim Abgleich zurückgesetzt. Bereits extern gespeicherte Dateien kann die App nicht zurückholen.
- Der Sammelabruf ist auf vollständig ungeladene Sammlungen bis 100000 sichtbare Punkte begrenzt. Große Einzelstrecken werden seitenweise in eine temporäre Datei geschrieben. Bis zu drei Fotos und die zwei Statistikzeiträume können parallel geladen werden. Die App verwendet eine gemeinsame Sitzung für den Abgleich und berücksichtigt Retry-After in Sekunden.
- Offen bleiben Geräteabnahme, Messung des Energiebedarfs, Dateiverhalten unter Speicherdruck und echte Konten mit langen Strecken.

## O03/O04 – erste Umsetzung (21.12.2026)
W3-Commits 255f160 und cace9c1 selektiv auf aktuellen Main-Bestand übertragen: getrennte Kontoworkspaces, Schutz beim Trennen, Segment-/Sequenzlücken in Karten/Statistik/Export, Tests. Sieben Tracking-Presets einschließlich Individuell mit gespeichertem Zeitintervall; keine vollständige adaptive Sensor-/Energieengine oder Empfängerjournale. Core/Simulator-CI und reale Geräteabnahme erforderlich. Keine Änderungen an Signing, Entitlements oder TestFlight.
