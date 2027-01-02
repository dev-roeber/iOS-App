# LH2GPX Tracker

## Aktueller Stand 02.01.2027 (Version 2.2)

`main` steht auf `11048f9` ([PR #76](https://github.com/dev-roeber/iOS-App/pull/76)). Was sich geändert hat, steht im [Änderungsprotokoll](CHANGELOG.md).

| Fassung | Stand |
|---|---|
| App Store | [2.0](https://apps.apple.com/de/app/lh2gpx/id6762186477) (Build 374, `9b75fa1`), seit 02.01.2027, 08:16 MEZ |
| 2.1 (Build 376, `7674c4e`) | am 02.01.2027, 09:01 MEZ eingereicht, nach letztem Stand in Prüfung bei Apple. Nach der Zusage gibt Sebastian sie von Hand frei. |
| 2.2 (`fa3e8a3` auf `feat/gps-tracker-v0.1`) | Xcode Cloud am 02.01.2027, 17:38 MEZ erfolgreich, interne TestFlight-Gruppe |

**Bekannter Fehler in 2.0 und 2.1:** Das Antippen einer Mitteilung kann die App beenden. Behoben in 2.2 (PR #76), auf einem echten iPhone noch nicht bestätigt. Ob 2.2 nach 2.1 kommt oder 2.1 zurückgezogen wird, ist offen.

Bis Apple entscheidet, bleiben Testkonto, Beispielstrecken und Gerätekopplung auf der Website unverändert. Lehnt Apple 2.1 ab, zuerst von `7674c4e` aus beheben.

**Umfang**

- **Aufnahme:** sieben Profile, Pause, Akku-Automatik, automatischer Start (ab Werk aus), Protokoll mit Ursache jeder Lücke. Beendet iOS die App, läuft dieselbe Aufnahme weiter (von selbst nur mit Standortfreigabe „Immer“, bis 12 Stunden Lücke).
- **Stillstand:** Ein liegendes iPhone zählt keine Strecke. Gilt ab 2.1 für neue Aufnahmen; alte Wege korrigiert das Webkonto.
- **Karte und 3D:** alle Wege ohne Mengengrenze, Kalender mit Tagesauswahl, Abspielen, Messen, Ortssuche, „Wann war ich hier?“, Regenradar, Heatmap, Abfliegen, Höhenrelief, Jahresgebirge.
- **Folgen und Vergleichen (2.2):** Strecken und geplanten Touren folgen, gleiche Wege vergleichen, Anfang und Ende kürzen. Karten offline gibt es nur unter Android, Apples Karte bietet dafür keine Schnittstelle.
- **Statistik:** auch offline, „Dein Jahr“ gegen das Vorjahr, Tage als Kalender, Ziele je Woche und Monat, Rekorde.
- **Webkonto:** Abgleich in beide Richtungen, Streckennamen, Fotos samt Übernahme aus der Mediathek, Privatzonen, gemeinsame Mitteilungen ([Vertrag](https://github.com/dev-roeber/LH2GPX_Webseite/blob/main/docs/SYNC-API.md)).
- **System:** Widgets, Dynamic Island, Kontrollzentrum, Siri.

**Offen**

- Auf einem echten iPhone nicht geprüft: Stillstand-Regel, Fotoimport, Folgen, Kalender und der behobene Absturz. Zu Akku, Lücken und automatischem Start fehlen Messwerte.
- Ausbau der Mitteilungen (Woche, Jahr, Ziele, Rekorde, Ruhezeit) ist von Sebastian zurückgestellt und für iOS noch nicht begonnen.
- Nicht ausgewählt: 3D-Karte mit Tagesfilm (I6), Health (I7), Apple Watch (I8).
- Die Berechtigungen für iCloud, Push und WeatherKit sind vorhanden, werden aber nicht genutzt.

Mindestversion ist iOS 17. Tests: `swift test` und `.github/workflows/ci.yml` (Simulator mit Aufnahme nach Prozessende, Widgets und Dynamic Island). Veröffentlichung: [Xcode Cloud](docs/XCODE-CLOUD.md).

## Stand 21.12.2026 (historisch)

**Stand 21.12.2026, 12:42 MEZ:** [PR #62](https://github.com/dev-roeber/iOS-App/pull/62) gemergt, Main-App-Code `95db6e20f08925a0f10f312422cdbb12bc96623b`; [Main Tracker CI](https://github.com/dev-roeber/iOS-App/actions/runs/50789999814) erfolgreich. Web-Backend und Frontend `acd4200`, Schema 29, produktiv. Interner Xcode-Cloud-Trigger `94966f63796533b93d80cd3645da3b1eec56ef1e` auf `feat/gps-tracker-v0.1`, App-Code wie Main, Signing-Konfiguration unverändert. Apple `Archive - iOS` und der gesamte Xcode-Cloud-Workflow erfolgreich (GitHub Check und Commitstatus, 12:45 MEZ); tatsächliche TestFlight-Installation/Verfügbarkeit nicht unabhängig nachgewiesen. [Tracker CI des Trigger-Commits](https://github.com/dev-roeber/iOS-App/actions/runs/50792051007) ebenfalls erfolgreich (Core und Simulator).

- O01: bekannte Messgenauigkeit optional übertragen; keine Änderung von Originalmessungen.
- O02: lesende, aktualisierbare Web-Importliste (max. 100); keine native Jobsteuerung oder vollständige Importabnahme.
- O03: getrennte Kontoworkspaces, Sequenzlücken in Karte/Statistik/Export, 409-Konflikt erhält Outbox, begrenzter Retry/Backoff. Vollständige geräteübergreifende Konflikt-/Offline-/Kontowechselabnahme offen.
- O04: sieben Profile (Energiesparend 30 s, Alltag 10 s, Spaziergang 3 s, Sport 5 s, Fahrzeug 2 s, Präzision 1 s, Individuell konfigurierbar), keine garantierten realen Messintervalle. Adaptive Sensor-/Energie-Engine, vollständige Recovery, Empfängerjournale und OS-Integrationen bleiben offen.
- O01–O04 teilweise umgesetzt; O01–O18 vor R01–R12, keine App-Store-Veröffentlichung.

Die nachfolgende Tracker-Beschreibung vom 20.12.2026 ist historisch. [Paketdetails](docs/O01-O04.md).

## Tracker am 20.12.2026 (historisch)

[PR 52](https://github.com/dev-roeber/iOS-App/pull/52) ist gemergt. Geprüfter Stand von main am 20.12.2026 ist `6ca2e5b`. Im Entwicklungszweig W3 trennt „Gerät trennen“ auch den lokalen Datenbestand. Sichere ausstehende Aufnahmen vor dem Trennen. Der alte Datenordner bleibt auf dem Gerät erhalten und wird bei erneuter Kopplung nicht wieder geöffnet. Für die Abnahme sind ein Kontowechsel mit Offline-Aufnahmen, ein Neustart und der Widerruf im Webkonto nötig. Mindestversion laut Projekt ist iOS 17, die Marketingversion ist 2.0.

| Bereich | Was der Tracker kann |
|---|---|
| Aufnahme | Lokale GPS-Aufnahme, Einzelmessung und optionaler Live-Versand. Akkuschonend, Normal und Hochfrequenz verwenden 30, 10 und 5 Sekunden als Mindestabstand. Die Sendeintervalle sind 45, 15 und 5 Sekunden. Das Betriebssystem bestimmt, wann Messungen eintreffen. |
| Karte | Aktuelle Route, geladene Strecken, Details, Fotos, Privatzonen und Einzelexport. Die Kartenansicht berücksichtigt bis zu 120 geladene Strecken. |
| Statistik | Auswertungen aus dem Webkonto für einzelne Jahre und den Gesamtzeitraum, Monatsverläufe, häufige Orte und Rekorde. |
| Konto | Kopplung, Ausgangskorb, Vollabgleich, WLAN-Regel, Galerie, Privatzonen, Design und Einheiten. Import von GPX, GeoJSON, KML und Takeout-JSON. Export von GPX, GeoJSON, KML und CSV. |

### Webkonto verbinden

Auf [LH2GPX Web](https://lh2gpx.devroeber.de/) die Gerätekopplung starten. QR-Code scannen oder Code eingeben und das Gerät im Browser bestätigen. Empfang von Live-Punkten und App-Abgleich haben separate Freigaben. Der Tracker hält lokal eine Kopie der Serverdaten und ausstehende Änderungen. Der [API-Vertrag](https://github.com/dev-roeber/LH2GPX_Webseite/blob/5026836/docs/SYNC-API.md) beschreibt den Ausgangsstand. Technisch maßgeblich sind `SyncCore.swift`, `WebPairing.swift` und das Web-Backend. Fotos und Strecken können je nach Netzwerk noch ausstehen.

### Prüfung und Grenzen

[GitHub Actions](https://github.com/dev-roeber/iOS-App/actions/runs/50553535899) meldet Erfolg für den geprüften Commit. Zum Nachprüfen dienen `swift test` und der Simulator-Build aus `.github/workflows/ci.yml`. Signierung, TestFlight-Verfügbarkeit und Verhalten auf echten Geräten sind für diesen Commit separat nachzuweisen. Siehe [Produktstand und Risiken](docs/PRODUCT.md) und [Xcode Cloud](docs/XCODE-CLOUD.md).

## Historie des Neustarts

Die folgenden Angaben dokumentieren frühere Entwicklungsstände. Aussagen zu fehlender API, ausstehender Erstkopplung, Messintervallen und Bedienung beziehen sich auf die jeweilige ältere Fassung.

## Neustart · 16.12.2026

Entwicklungsstand der neu ausgerichteten iOS-App: **0.1.0 – erster Quellcode-Prototyp (Abnahme offen)**.

Bestätigtes Produktziel: Die iOS-App soll künftig als GPS-Tracker dienen, GPS-Daten erfassen und übermitteln. Die Produktausrichtung vom 16.12.2026 ist verbindlich in [docs/PRODUCT.md](docs/PRODUCT.md) dokumentiert.

### Ursprünglich vorgeschlagene erste Ausbaustufe (siehe Ist-Stand unten)

- Explizites Starten und Stoppen der Standortaufzeichnung mit sichtbarem Status.
- iOS Core Location, bedarfsgerechte Berechtigungen und Hintergrundaufzeichnung im Rahmen der iOS-Systemgrenzen.
- Zeitstempel, Koordinaten und Genauigkeit; weitere Messwerte nur bei fachlichem Bedarf.
- Lokale persistente Warteschlange für Offline-Betrieb, sichere Übermittlung mit Authentifizierung über HTTPS, Wiederholungen und Duplikatschutz.
- Einstellbare Erfassungs- und Übermittlungsintervalle; Diagnose von Übertragungsstatus, Fehlern und Akkubelastung.
- Datenschutz, Datenlöschung und Tests auf physischen Geräten.

Konkrete Empfänger, endgültige API-Verträge, Datenmodell und iOS-Mindestversion bleiben offen. Die bisherige Bundle-ID wird für Xcode Cloud beibehalten. Keine Annahme einer bereits vorhandenen Integration.

## Abgrenzung und Historie

Die bisherige LH2GPX-iOS-App wird nicht als Implementierungsgrundlage übernommen. Der bisherige Hauptbranch ist vollständig im Branch `archive/lh2gpx-main-2026-12-16` gesichert; der zuletzt verifizierte LH2GPX-2.0-Entwicklungsstand im Branch `archive/lh2gpx-v2-2026-12-16`. Bestehende Git-Historie und Entwicklungsbranches bleiben erhalten. Alte Anleitungen, App-Code und CI-Konfigurationen gelten nicht für den Neustart.

Die eigenständige [LH2GPX-Webanwendung](https://github.com/dev-roeber/LH2GPX_Webseite), ihr Deployment und bisherige Apple-Builds sind nicht Gegenstand dieses Neustarts.


## Version 0.1.0 – erster nativer Tracker

- SwiftUI, Core Location, iPhone/iPad ab iOS/iPadOS 17 (vorläufig), manuell gestartete sichtbare GPS-Aufzeichnung. Hintergrundmodus konfiguriert; reale Ausführungsdauer bestimmt iOS. Nach Prozessneustart bleibt Tracking aus.
- Standardfilter: konfigurierbarer Mindestabstand 1–300 s, Standard 10 s zwischen akzeptierten Messungen; Core Location Distanzfilter 10 m, gewünschte Genauigkeit 10 m. Keine Garantie fester Intervalle. Akzeptiert gültige Messungen von höchstens 60 s Alter und bis 100 m horizontaler Unsicherheit.
- Geschützte lokale, atomare Punktdateien bis 10.000 Einträge, vom Backup ausgeschlossen. Bei voller Warteschlange Stopp statt Überschreiben. Keine Übernahme oder Löschung alter LH2GPX-Daten.
- Explizite manuelle Übertragung von bis zu 100 Punkten je POST an selbst eingetragene HTTPS-Adresse mit Bearer-Token. Keine automatische Übertragung, keine Weiterleitungen, kein vorkonfiguriertes Ziel; URL und Token werden nicht persistent gespeichert. Keine Hintergrund-Uploads, keine chronologisch garantierte Reihenfolge. Lokal nur ausdrücklich bestätigte IDs entfernen. Fehler können erneute Übermittlung erfordern; Server muss idempotent sein.
- UI mit Start/Stopp, letzter Messung, Genauigkeit, Höhe, Geschwindigkeit, Punktzahlen, Sende- und GPS-Status, bestätigter lokaler Löschung. Apple-MapKit-Detailansicht des letzten GPS-Punkts, kein Auto-Start, keine bestätigte Gerätefunktion.
- Vorschlag API-Vertrag: JSON POST mit schemaVersion=1 und points mit id (UUID), recordedAt (ISO-8601), latitude, longitude, horizontalAccuracy, optional altitude und speed. Geschwindigkeit m/s, Genauigkeit/Höhe in m. HTTP 2xx plus JSON {"acceptedIDs":["UUID", ...]}; unbekannte oder doppelte IDs ungültig. Server muss IDs idempotent verarbeiten. Keine bestätigte Kompatibilität mit bestehenden Receivern.
- Bestätigter Name LH2GPX Tracker. App-interne Entwicklungsstufe 0.1.0, Apple-Marketingversion 2.0 aus dem bisherigen Projekt zur Erhaltung des Release-Trains; keine öffentliche Versionsfreigabe. App-ID bleibt de.roeber.LH2GPXWrapper, Team sowie Projekt/Target/Schemes bleiben kompatibel benannt. WeatherKit-, CloudKit- und Push-Entitlements aus dem Archiv wieder in die Signierkonfiguration eingebunden; Wetterabruf, CloudKit-Sync und signierte Capability-Prüfung offen. Keine alten App-Funktionen übernommen. Vor Update auf Altinstallationen Daten-/Upgrade- und Datenschutzprüfung.
- GitHub → Xcode Cloud bleibt der vorgesehene Build-/TestFlight-Weg. Bestehende Apple-Workflow-Konfiguration nicht geändert; Branch-Trigger müssen vor einem neuen TestFlight-Auftrag geprüft werden. Keine automatische Store-Freigabe. Siehe docs/XCODE-CLOUD.md.

### Prüfung

- LH2GPX.xcodeproj öffnen, Scheme LH2GPX oder LH2GPXWrapper wählen.
- `swift test` für Core-Validierung; `xcodebuild -project LH2GPX.xcodeproj -scheme LH2GPXWrapper -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build` für Simulator.
- GitHub CI konfiguriert; Ergebnisse der konkreten Runs separat prüfen. Keine physische Geräte-, Energie-, Sperrbildschirm-, Langzeit- oder Produktions-API-Abnahme allein durch CI.

## LH2GPX Web koppeln · in Entwicklung

Auf dem Startbildschirm „Mit LH2GPX Web koppeln“ wählen. QR-Code aus dem eigenen Konto unter „Meine Daten“ scannen oder den Einmalcode eingeben. Gerätenamen prüfen, Anfrage senden und im Web nach Aktualisierung bestätigen. Die App speichert den Geräteschlüssel ausschließlich im lokalen iOS-Schlüsselbund. Eine lokale Entfernung ersetzt keinen Widerruf auf dem Server. Kein automatischer GPS-Versand.

Öffentliche API noch gesperrt. Der Tracker kann den Bestätigungsstatus bisher nicht abrufen. Tests mit `swift test` und dem Simulator-Build aus Tracker CI. Auf dem iPhone zusätzlich Kameraablehnung, Fremdcode, Ablauf, Wiederverwendung, Schlüsselablage und Entfernung prüfen. End-to-End-Abnahme ausstehend.

## Live-Versand · Entwicklung
Im Web den Empfang pro Gerät freigeben. Tracking starten und separat Live-Versand bestätigen. Nur neu aufgenommene Punkte dieser Freigabe werden übertragen. Bei Netzverlust bleibt die Charge mit gleicher UUID im Arbeitsspeicher und wird mit wachsender Pause wiederholt, solange die Sitzung läuft und iOS die Ausführung erlaubt. Bei Stopp oder Prozessende keine automatische Nachsendung. Bereits laufende Anfragen können noch ankommen. Lokale Punktdateien bleiben in der getrennten Warteschlange. Der bisherige manuelle Versand kann dieselben Punkte enthalten.

## Einzelmessung und Web-Sync
Bei ausgeschaltetem Live-Versand „Messen“ wählen. Die lokale Aufnahme darf weiterlaufen. Position und Genauigkeit kontrollieren. „Senden“ überträgt nach Bestätigung nur diesen Punkt. Die Vorschau verbleibt bis zur nächsten Messung oder zum App-Ende im Speicher. Wiederholungen derselben Messung verwenden dieselbe ID. Die Sync-Anzeige zählt in dieser App-Sitzung bestätigte Punkte. Sie ist kein Online-Status und kein Abgleich des gesamten Webkontos.
