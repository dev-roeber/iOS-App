# LH2GPX Tracker – Produktanforderungen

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
