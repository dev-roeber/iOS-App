# LH2GPX 2.0 – iPhone-Test und TestFlight

Voraussetzungen: Mac mit Xcode 26, iPhone mit iOS 26, gleiche Apple-ID wie im Team XAGR3K7XDJ.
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

## 3. CloudKit-Schema nach Production (vor TestFlight, Pflicht)

TestFlight- und App-Store-Builds nutzen die Production-Umgebung. Dort existiert das Schema erst nach dem Deploy, sonst synchronisiert nichts.

1. Die App mindestens einmal aus Xcode (Debug) auf dem iPhone starten, iCloud-Sync an, ein paar Daten importieren. Dabei legt SwiftData das Schema in Development an.
2. https://icloud.developer.apple.com → CloudKit Database → Container `iCloud.de.roeber.LH2GPXWrapper`.
3. Development: unter Record Types sollten `CD_Day`, `CD_Track`, `CD_Visit` stehen.
4. „Deploy Schema Changes…“ → prüfen → Deploy.

Wichtig: In Production lassen sich Felder später nur hinzufügen, nicht löschen oder umbenennen. Modelländerungen also nur additiv.

## 4. Xcode Cloud auf das neue Projekt umstellen

1. App Store Connect → Apps → LH2GPX → Xcode Cloud. Falls GitHub getrennt ist: in Xcode unter Report Navigator → Cloud bzw. „Manage Repositories“ neu verbinden (Repo `dev-roeber/iOS-App`).
2. In Xcode: Report Navigator (⌘9) → Cloud → Workflow → „Edit Workflow…“.
3. General: Projekt `LH2GPX.xcodeproj`, Scheme `LH2GPX`. Lässt sich das Projekt nicht ändern, neuen Workflow anlegen und den alten löschen.
4. Start Conditions: Branch `main` (nach dem Merge) oder vorerst `claude/lh2gpx-v2`.
5. Actions: Archive – iOS, Distribution „TestFlight (Internal Testing Only)“ oder „App Store Connect“.
6. Post-Actions: TestFlight Internal Testing, Gruppe wählen.

`ci_scripts/ci_pre_xcodebuild.sh` setzt die Build-Nummer aus der Xcode-Cloud-Nummer. Sie muss höher sein als die letzte hochgeladene 1.x-Build-Nummer; falls Upload wegen Nummer scheitert, in App Store Connect die höchste Nummer nachsehen und `CURRENT_PROJECT_VERSION` im Projekt anheben.

## 5. Manuell ohne Xcode Cloud

Xcode → Product → Archive → Distribute App → App Store Connect → Upload. Xcode signiert dabei automatisch mit `aps-environment = production`.

## 6. Vor dem App-Store-Release

- App-Datenschutz in App Store Connect: Standort (genau), verknüpft mit Nutzer: nein, Tracking: nein. Daten liegen nur auf dem Gerät und im privaten iCloud.
- Screenshots neu (6,9" und 6,5"), Beschreibung de/en.
- Hinweis „Apple Weather“ und Höhendaten-Quelle sind in Mehr → Info.
