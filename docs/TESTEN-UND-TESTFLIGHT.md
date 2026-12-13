# LH2GPX 2.0 – iPhone-Test und TestFlight

Ohne Mac: App über TestFlight installieren (siehe XCODE-CLOUD.md) und direkt mit der Testliste in Abschnitt 2 starten.

Mit Mac: Xcode 26, iPhone mit iOS 26, gleiche Apple-ID wie im Team XAGR3K7XDJ.
Apple Intelligence (Tagesrückblick, Frage-Suche) braucht ein iPhone 15 Pro oder neuer mit eingeschaltetem Apple Intelligence.

## 1. Auf dem iPhone starten

1. `git fetch && git switch claude/lh2gpx-v2`
2. `LH2GPX.xcodeproj` öffnen (nicht mehr den alten Ordner `wrapper/`).
3. Ziel „LH2GPX“, Signing & Capabilities: Team XAGR3K7XDJ, „Automatically manage signing“ an.
   Sichtbar sein müssen: iCloud (CloudKit, Container `iCloud.de.roeber.LH2GPXWrapper`), Push Notifications, WeatherKit, Background Modes (Location, Remote notifications).
4. iPhone per Kabel verbinden, als Ziel wählen, ⌘R.
   Erster Start auf einem neuen Gerät: Einstellungen → Allgemein → VPN & Geräteverwaltung → Entwickler vertrauen.

## 2. Testliste

| # | Was | Erwartung |
|---|-----|-----------|
| 1 | Mehr → Google-Zeitachse importieren (Timeline.json vom iPhone) | Meldung „… Tage, … Wege und … Orte importiert“ |
| 2 | Gleiche Datei nochmal importieren | Keine doppelten Tage oder Wege |
| 3 | GPX importieren | Weg erscheint im passenden Tag |
| 4 | Karte | Wege der letzten 30 Tage, Gelände-Stil, orange Höhenlinien ab Zoom ~11 (Mehr → Höhenlinien schaltet sie aus) |
| 5 | Tage → Tag öffnen | Karte, Strecke, Wetter (Temperatur), Ortsnamen statt Koordinaten |
| 6 | Tag-Detail → Tagesrückblick erstellen | Kurzer Text von Apple Intelligence |
| 7 | Tage → Suche „Wo war ich im Mai?“ | Passende Tage und Zusammenfassung |
| 8 | Tag-Detail → Als GPX teilen; Tage → Exportieren (Zeitraum) | GPX-Datei, öffnet z. B. in Dateien |
| 9 | Karte → Aufnahme starten, ein paar Minuten gehen, iPhone sperren | Linie wächst weiter, blauer Standort-Hinweis in der Statusleiste |
| 10 | Aufnahme beenden und speichern | Neuer Weg im heutigen Tag |
| 11 | App während der Aufnahme beenden (wegwischen), neu starten | Meldung „Eine unterbrochene Aufnahme wurde gespeichert.“ |
| 12 | Zweites Gerät, gleiche Apple-ID | Daten erscheinen nach kurzer Zeit (iCloud-Sync an) |
| 13 | Tag nach links wischen → Löschen; Mehr → Alle Daten löschen | Weg ist auch auf dem zweiten Gerät weg |
| 14 | iPhone-Sprache Englisch | Oberfläche auf Englisch |
| 15 | Dunkelmodus | Dunkle Gelände-Farben, Karte dunkel |

Fehler bitte mit Nummer, Screenshot und ggf. Xcode-Konsole melden.

## 3. TestFlight über Xcode Cloud (ohne Mac)

Workflow, TestFlight-Gruppe und CloudKit-Schema-Deploy: siehe [XCODE-CLOUD.md](XCODE-CLOUD.md).

## 4. Lokal auf dem Mac (optional)

Wie in Abschnitt 1; Archivieren über Product → Archive → Distribute App → App Store Connect.

## 5. Vor dem App-Store-Release

- App-Datenschutz in App Store Connect: Standort (genau), verknüpft mit Nutzer: nein, Tracking: nein. Daten liegen nur auf dem Gerät und im privaten iCloud.
- Screenshots neu (6,9" und 6,5"), Beschreibung de/en.
- Hinweis „Apple Weather“ und Höhendaten-Quelle sind in Mehr → Info.
