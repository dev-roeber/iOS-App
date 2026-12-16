# iOS-App – GPS-Tracker

## Neustart · 16.12.2026

Entwicklungsstand der neu ausgerichteten iOS-App: **0 % (Planungsstand, noch keine Implementierung)**.

Bestätigtes Produktziel: Die iOS-App soll künftig als GPS-Tracker dienen, GPS-Daten erfassen und übermitteln. Weitere Funktionen sind möglich, aber noch nicht festgelegt.

### Vorgeschlagene erste Ausbaustufe (noch nicht umgesetzt)

- Explizites Starten und Stoppen der Standortaufzeichnung mit sichtbarem Status.
- iOS Core Location, bedarfsgerechte Berechtigungen und Hintergrundaufzeichnung im Rahmen der iOS-Systemgrenzen.
- Zeitstempel, Koordinaten und Genauigkeit; weitere Messwerte nur bei fachlichem Bedarf.
- Lokale persistente Warteschlange für Offline-Betrieb, sichere Übermittlung mit Authentifizierung über HTTPS, Wiederholungen und Duplikatschutz.
- Einstellbare Erfassungs- und Übermittlungsintervalle; Diagnose von Übertragungsstatus, Fehlern und Akkubelastung.
- Datenschutz, Datenlöschung und Tests auf physischen Geräten.

Zielserver, API-Vertrag, App-Name, Bundle-ID, iOS-Mindestversion, Datenmodell und zusätzliche Funktionen sind noch nicht bestätigt. Keine Annahme einer bereits vorhandenen Integration.

## Abgrenzung und Historie

Die bisherige LH2GPX-iOS-App wird nicht als Implementierungsgrundlage übernommen. Der bisherige Hauptbranch ist vollständig im Branch `archive/lh2gpx-main-2026-12-16` gesichert; der zuletzt verifizierte LH2GPX-2.0-Entwicklungsstand im Branch `archive/lh2gpx-v2-2026-12-16`. Bestehende Git-Historie und Entwicklungsbranches bleiben erhalten. Alte Anleitungen, App-Code und CI-Konfigurationen gelten nicht für den Neustart.

Die eigenständige [LH2GPX-Webanwendung](https://github.com/dev-roeber/LH2GPX_Webseite), ihr Deployment und bisherige Apple-Builds sind nicht Gegenstand dieses Neustarts.
