# LH2GPX Tracker – geplante Kopplung mit LH2GPX Web

**Stand: 17.12.2026 · Geplant, nicht implementiert.** Quelle: ausdrückliche Nutzeranforderung, 17.12.2026.

Die eigenständige Webplattform wird serverzentriert geplant. GPS-Datenverarbeitung, Speicherung, Statistiken und Quoten der Webseite liegen künftig auf devroeber; dauerhafte Speicherung nur mit Konto, stark begrenzter temporärer Gastmodus ohne Gerätekopplung. Der native Tracker bleibt eigenständig und behält seine eigenen Produktanforderungen, einschließlich optionaler unabhängiger Drittanbieter-Empfänger. Die Webplattform wird nicht mit Dawarich verbunden.

Siehe [vollständige Web-Roadmap](https://github.com/dev-roeber/LH2GPX_Webseite/blob/docs/server-architecture-roadmap-20261217/docs/SERVER-ARCHITECTURE-ROADMAP.md) (Doku-Branch; nach Freigabe auf main). Die Web-Roadmap enthält die 12 Entwicklungspakete; Kopplung/Autorisation in Paket 3, Live-Tracking/Geräteverwaltung in Paket 10. Gemeinsamen API-Vertrag vor Implementierung abnehmen.

## QR-Kopplung (bestätigte Produktanforderung)

Die eigenständige native iOS-Tracking-App soll optional eine Verbindung zur eigenständigen Webplattform herstellen. Umsetzung in Paket 3 (Konten/Gastmodus, Kopplungsberechtigungen) und Paket 10 (Live-Tracking, Geräteverwaltung) und in der Tracker-Roadmap. Keine Dawarich-Abhängigkeit.

```mermaid
flowchart LR
    W[Web: angemeldetes Benutzerkonto] --> Q[Kurzlebiger einmaliger QR-Kopplungscode]
    Q --> T[Tracker: Scan und Bestätigung]
    T --> A[Backend: sichere Gerätezuordnung]
    A --> K[Individuelle widerrufbare Geräteberechtigung]
    K --> L[Explizit aktivierte GPS-Übertragung]
    L --> W
```

### Nutzerablauf

1. Auf der Webplattform anmelden.
2. Unter „Meine Geräte“ ein neues Gerät hinzufügen.
3. Webseite erzeugt kurzlebigen, einmalig verwendbaren QR-Code.
4. QR-Code in LH2GPX Tracker scannen und Kopplung bestätigen.
5. Backend ordnet das Gerät sicher dem Benutzerkonto zu; eigene widerrufbare Berechtigung.
6. Erst nach ausdrücklicher Aktivierung der Übertragung erscheinen GPS-Daten auf der Webseite.

Alternative Wege (geplant): direkte Kontoanmeldung in der iOS-App, manueller Kopplungscode, Universal Link über Apple Associated Domains zum Öffnen der App auf demselben iPhone, manuelle Serverkonfiguration, mehrere Geräte pro Konto. Keine automatisierte Weitergabe an fremde Empfänger. Signing-/Entitlement-Änderungen und Apple-Portal-Konfiguration gesondert abstimmen, bestehende Ressourcen erhalten.

### Geräteverwaltung

Illustrative Beispielansicht (keine tatsächlich gekoppelten Geräte): iPhone 15 Pro Max (online), Apple Watch (online), iPad (offline), jeweils LH2GPX Tracker; Schaltfläche „Gerät hinzufügen“. Tatsächliche Unterstützung der jeweiligen Gerätekonfiguration noch zu entwickeln/testen.

Geplant: individueller Gerätename, letzte Übertragung, Akkustand/GPS-Genauigkeit (sofern verfügbar), übertragene Punktzahl, Übertragungsstatus, gerätespezifische Statistiken, Geräteberechtigung widerrufen.

### Sicherheitsanforderungen und ergänzende Protokollvorschläge

- QR enthält keine dauerhaften Zugangsdaten oder GPS-Daten, nur kurzlebigen einmaligen administrierten Kopplungscode; kein Gast-Pairing.
- Code konto- und vorgangsbezogen, serverseitig atomar nur einmal einlösbar, Ablauf und Ratenlimits erzwingen; konkretes Ablaufintervall offen.
- Verbindungsziel und Zuordnung vor Bestätigung anzeigen; nur vertrauenswürdige HTTPS-Endpunkte, keine unbemerkte Kopplung oder Standortweitergabe.
- Eigene minimal berechtigte, widerrufbare Geräte-Credentials; sicherer lokaler Speicher (iOS Keychain), keine Tokens in synchronisierten Einstellungen, QR, Logs oder CloudKit.
- Offline-Puffer, Retry/Backoff und idempotente GPS-Batches; Übertragung bei widerrufenem Token abbrechen und Status anzeigen. App- und Paketlimits respektieren.
- API-Vertrag, Tokenrotation, Gerätestatus und plattformspezifische Berechtigungen gemeinsam vor Implementierung abstimmen. QR-, manuelle und Link-Kopplung auf tatsächlichen Geräten testen; Hintergrundtracking bleibt OS-abhängig.


## Vorgeschlagene API-Schnittstellen

- `/api/v1/devices`, `/api/v1/devices/pairings`, `/api/v1/devices/pairings/{id}/claim`, `/api/v1/devices/pairings/{id}/confirm`, `/api/v1/devices/{id}/revoke`.
- `/api/v1/live/ingest`, `/api/v1/live/stream`, `/api/v1/account/entitlements`.
- Version, Payloads, Authentisierung, Fehlercodes, Retry, Teilbestätigung, Kontingentprüfung und Kompatibilität zum bestehenden 0.1.0-Testprotokoll sind vor Umsetzung abzustimmen. Keine produktiven Zugangsdaten vorkonfigurieren.

## Abnahme vor Freigabe

- QR abgelaufen, zweimalige Einlösung, falsches Konto, ungültiger manueller Code, Universal Link, Token-Widerruf, Offline-/Netzwechsel, doppelte GPS-Batches und Zugriffstrennung testen.
- Keine GPS-Übertragung vor expliziter Aktivierung; getrennte Empfängerzustände erhalten; keine Änderung an bestehenden Apple-Signing-Ressourcen ohne Freigabe.
- Geräteabnahme iPhone/iPad/Watch entsprechend tatsächlichen unterstützten Targets; Hintergrundgrenzen respektieren.

Apple-Referenz: [Supporting Associated Domains](https://developer.apple.com/documentation/xcode/supporting-associated-domains).

**Status:** keine Kopplung implementiert, kein produktiver Endpoint konfiguriert, keine Datenübertragung ausgelöst, kein Apple-Portal-/Signing-/Build-Auftrag.
