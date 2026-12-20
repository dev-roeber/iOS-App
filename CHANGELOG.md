# Änderungen

## W3 · 20.12.2026

- Beim Entkoppeln wechselt die App in einen neuen lokalen Datenordner. Bisherige Daten und ausstehende Uploads bleiben im alten Ordner. Vor dem Trennen sichern.
- Die Aufnahmeansicht unterscheidet den ersten Abgleich, laufende Übertragungen, offene Downloads und Fehler. Beim vollständigen Neuladen werden auch der letzte Abgleichzeitpunkt und die Kontoeinstellungen zurückgesetzt.
- Fehlende Sequenznummern trennen Linien auf der Karte und in GPX, KML und GeoJSON. Die Distanzberechnung überspringt solche Lücken.
- [Plattformübergreifende Testfälle](https://github.com/dev-roeber/LH2GPX_Webseite/blob/142b715/docs/ABGLEICH-W3.md) und [Buildverfahren](docs/XCODE-CLOUD.md).


## 19.–20.12.2026 · Tracker bis `652cdc9`

- `5706054` und `c412f07` ergänzen die vier Tabs, Hintergrund-Live, Fotos, Statistik und Dateiaustausch und korrigieren Swift-Kompatibilität.
- `859f152` ergänzt die Fortschrittsanzeige.
- `4b8721a` erhält während eines Uploads angehängte Punkte, merkt weitere Abgleichanforderungen vor und verlagert Karten- und Exportarbeit aus der UI. `652cdc9` korrigiert die Isolation der Bildverkleinerung.
- Die Änderungen liegen auf dem Tracker-Branch. Ein signierter Build ist damit nicht belegt.

## Webkonto-Abgleich · in Entwicklung (18.12.2026)

Vollständiger Abgleich mit dem LH2GPX-Webkonto (Server maßgeblich, Vertrag `docs/SYNC-API.md` im Website-Repo): lokale Kopie mit Änderungsfeed und Löschmarkern, Warteschlange offline, Abgleich beim Öffnen, per Knopf und als Hintergrundaktualisierung. Jede Aufnahme wird eine Strecke im Webkonto. Fotos mit Aufnahmeort aus der App, Karte mit schaltbarer Foto-Ebene, Statistik vom Server, Strecken und Privatzonen verwalten, Einheiten als Kontoeinstellung. Große Datenmengen nur im WLAN, optional über Mobilfunk. Anmeldung über die bestehende Kopplung; der Abgleich muss auf der Website pro Gerät erlaubt werden. iCloud vorerst nicht. Kern (`SyncCore.swift`) mit Linux-Tests.

## In Entwicklung

Web-Kopplung mit VisionKit-Scanner, manueller Eingabe, Bestätigung und gerätegebundenem Schlüsselbund. Kein Eingriff in Aufzeichnung oder bestehende Versandziele.

## Live-Versand · in Entwicklung

Separate Sitzungsfreigabe, Schlüsselbund, Wiederholung mit stabiler Chargen-ID. Physischer Test offen.

Einzelmessung mit gesonderter Bestätigung, Anzeige der letzten Serverbestätigung, Live-Puffer und Gelände-Design.

## Standmessung
Live-Versand und Einzelmessung ohne Bewegungsfilter. Einzelmessung wartet bis zu 30 Sekunden auf frische Daten. Keine Übernahme vor der Freigabe erfasster Punkte.

Einfachere Texte zu Aufnahme, Versand, Geräteverbindung und Fehlern. Die App unterscheidet „Aufnahme starten“ und „Live senden“.
