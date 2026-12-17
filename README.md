# LH2GPX Tracker

## Neustart · 16.12.2026

Entwicklungsstand der neu ausgerichteten iOS-App: **0.1.0 – erster Quellcode-Prototyp (Abnahme offen)**.

Bestätigtes Produktziel: Die iOS-App soll künftig als GPS-Tracker dienen, GPS-Daten erfassen und übermitteln. Die Produktausrichtung vom 16.12.2026 ist verbindlich in [docs/PRODUCT.md](docs/PRODUCT.md) dokumentiert.

### Geplante optionale LH2GPX-Web-Kopplung · 17.12.2026

Die App soll per einmaligem QR-Code, direkter Kontoanmeldung, manuellem Kopplungscode oder Universal Link optional mit einem Benutzerkonto der eigenständigen serverzentrierten LH2GPX-Webplattform verbunden werden können. Individuelle widerrufbare Geräteberechtigungen; GPS-Übertragung ausschließlich nach ausdrücklicher Aktivierung. Details in [docs/WEB-PAIRING.md](docs/WEB-PAIRING.md) und [docs/PRODUCT.md](docs/PRODUCT.md). **Geplant, nicht implementiert.** Die native Mehr-Empfänger-Funktion bleibt unabhängig; LH2GPX Web hat keine Dawarich-Abhängigkeit.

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
