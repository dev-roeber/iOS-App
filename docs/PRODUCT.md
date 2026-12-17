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

## Weitere bestätigte Anforderungen · 17.12.2026: LH2GPX Web

- Optionale Kopplung der eigenständigen LH2GPX Tracker-App mit einem angemeldeten Benutzerkonto der eigenständigen LH2GPX-Webplattform über kurzlebigen einmaligen QR-Code. Alternative Wege: direkte Kontoanmeldung, manueller Code, Universal Link und manuelle Serverkonfiguration; mehrere Geräte pro Konto.
- GPS-Übertragung erst nach ausdrücklicher Aktivierung; individuelle widerrufbare Geräte-Credentials, sicher lokal speichern, keine dauerhaften Tokens im QR-Code oder CloudKit. Gastkonten können keine Geräte persistent koppeln.
- Geräteübersicht, letzte Übertragung, Akku/GPS-Genauigkeit, Punktanzahl, Status, individuelle Gerätenamen, Widerruf und gerätespezifische Statistiken geplant.
- Die Webplattform bekommt eine eigenständige serverzentrierte API (geplante Pakete 3 und 10); Dawarich ist nicht Teil von LH2GPX Web. Die zuvor bestätigten unabhängigen Drittanbieter-Empfänger des nativen Trackers bleiben davon getrennt.
- Details: [WEB-PAIRING.md](WEB-PAIRING.md). Kein implementierter QR-/Universal-Link-Flow, keine produktive API-Verbindung, keine neuen Apple-Entitlements oder Signing-Änderungen. Konkrete API-Verträge und Paketgrenzen abzustimmen.

## Ist-Stand dieses Entwicklungsbranches

Vorläufige Basis iOS/iPadOS 17, iPhone/iPad-Zielfamilie, Apple-MapKit-Ansicht des letzten akzeptierten Punkts, GPS-Mindestintervall 1–300 s in der UI (Standard 10 s; pro App-Lauf, nicht persistent). Manual-Tracking und manuelle Einzelziel-Testübermittlung aus 0.1.0; Hintergrundmodus eingerichtet, nicht auf Gerät bestätigt. CloudKit-/Push-/WeatherKit-Entitlements aus der archivierten v2-Konfiguration wieder eingebunden, keine Änderung an Apple Developer Portal, Production-Schema oder Cloud-Daten. Noch kein WeatherKit-Abruf, keine CloudKit-Synchronisierung, kein watchOS-Target, kein vollständiges Liquid-Glass-Redesign. Native Standard-Controls; Systemdesign auf aktuellen OS-Versionen abhängig von SDK und Laufzeit. Erster TestFlight-Build auf ausdrücklichen Nutzerauftrag ausstehend; GitHub-Core- und unsignierter Simulator-Build des letzten Code-Commits 8400388 erfolgreich (Push-Run 49876058372). Signierter Apple-Archiv-Build und Geräteabnahme offen.

## Vorgeschlagene Umsetzungsreihenfolge (keine Detailfreigabe)

1. Tracking-Kern: explizite Moduswahl, dauerhafte Einstellungen, Berechtigungsablauf, Lifecycle/Recovery, Bewegungsfilter, adaptive Energieprofile, zeitlich und räumlich definierte Qualitätsfilter. Keine Garantie lückenloser 24/7-Aufzeichnung nach Force-Quit oder bei OS-Suspendierung.
2. Persistenter Versandjournal-Store: je Punkt eigene Zustände pro zuvor bestätigtem Empfänger, stabile Punkt-ID, atomare Bestätigung, Backoff/Retry, Netzwechsel, Keychain je Empfänger, keine Übermittlung an neu hinzugefügte Ziele ohne Einwilligung; Löschpolitik nach Bestätigung aller vorgesehenen Ziele. Übertragungsscheduler für Live/Intervall/WLAN/manuell, Hintergrund nur OS-konform.
3. Apple-Karten: Live-Position und Route, Layer, iPad-Layout. Native Liquid-Glass-Navigation auf iOS/iPadOS 26+ und lesbare Fallback-UI für unterstützte ältere Systeme.
4. WeatherKit: optionaler Wetterabruf für Standort/Streckenabschnitt, Cache, Abrufzeit und Attribution, Fehlerzustände; keine Wetteranfrage für jeden GPS-Punkt.
5. CloudKit: privater Container, opt-in Sync, klare Datentrennung zur Alt-App, Konflikt- und Löschmodell, keine Zugangstokens in CloudKit, Schema erst nach Prüfung separat freigeben.
6. Apple Watch: Companion-Target, eigene GPS-Sitzung, eigenständige Offline-Pufferung, WatchConnectivity, Schutz vor doppelter Aufzeichnung; Gerätegrenzen und Batterietests.
7. App-Store-Hardening: reale iPhone/iPad/Watch-Tests, Energie-/Offline-/Upgrade-/Berechtigungsabnahme, Datenschutzangaben, Accessibility, Lokalisierung, App-Store-Metadaten. Keine automatische Veröffentlichung.

## Offene Produktentscheidungen

Priorisierung der Empfänger, konkrete Protokollversionen, API-Verträge und Authentifizierung; geräteabhängige Messraten und Berechtigungen; Standardwerte und Aufbewahrungsregeln, CloudKit-Konflikte und Sync-Einwilligung; Mindest-OS, Verhalten bei reduzierter Genauigkeit und weitere Produktideen. Mögliche CarPlay-Freigabe und Watch-Signing gesondert prüfen. Bis zur Freigabe keine produktiven Endpunkte vorkonfigurieren oder automatische Standortweitergabe aktivieren.
