# Änderungen

## Version 2.2

Namen und Werte sind mit der Android-App abgestimmt. Mitteilungen bleiben zurückgestellt.

- **Folgen:** Jede Strecke lässt sich noch einmal gehen. Die Karte zeigt den Weg, das Ziel und „Noch 3,2 km“. Neben dem Weg (ab 50 m an zwei Positionen) meldet sich die App einmal, bei laufender Aufnahme auch gesperrt über Sperrbildschirm und Dynamic Island. Richtung umkehrbar.
- **Geplante Touren:** GPX, KML und GeoJSON ohne Uhrzeit werden als Tour zum Folgen gemerkt, statt mit erfundenen Zeiten ins Webkonto zu gehen.
- **Gleicher Weg:** „Diesen Weg bist du 6-mal gegangen“ mit Bestzeit, Schnitt und Liste.
- **Kürzen:** Anfang und Ende einer Strecke entfernen, solange sie noch nicht im Webkonto ist.
- **Kalender:** Unter „Zeitraum“ und in der Statistik steht ein Monatskalender mit der Strecke je Tag, auch für importierte Jahre. Ein Tipp zeigt den Tag, Pfeile und Wischen springen zum nächsten Monat mit Wegen.
- **Webkonto verbinden:** Code scannen, Anfrage senden, Zahl mit dem Browser vergleichen. Nach der Bestätigung geht es hier von selbst weiter und der erste Abgleich startet. Abgelehnte und abgelaufene Anfragen hinterlassen keinen Zugang mehr. Der Code lässt sich auch aus dem Browser in der App öffnen.
- **Abgleich:** Neue Seite „Webkonto“ mit Stand in einem Satz, sichtbaren Schritten, Kacheln für Strecken, Fotos, Privatzonen und Wartendes und den letzten 20 Abgleichen. „Gerät trennen“ entfernt das iPhone auch im Webkonto.
- **Dein Jahr:** Verlauf gegen das Vorjahr, aktive Tage, längster Tag, stärkster Monat, als Bild ohne Orte teilbar.

**Behoben**
- Während einer Aufnahme stand dauerhaft „1 noch zu laden“: gezählt wurde die laufende Aufnahme selbst.
- Antippen oder Beantworten einer Mitteilung konnte die App beenden.
- Dieselbe Datei zweimal importiert ergab doppelte Strecken.
- Jeder Halt konnte einige Meter zusätzlich zählen.
- Ein Weg über Mitternacht erschien auf der Karte nur am ersten Tag.
- Einzelne Punkte ohne Uhrzeit bekamen die Zeit des Imports.
- KML mit Uhrzeiten (gx:Track) und GeoJSON mit mehreren Linien behalten ihre Zeiten.
- „langsam“ und „schnell“ unter der Karte brechen nicht mehr um.


## Version 2.1

Aufbau, Kategorien, Namen und Werte sind mit der Android-App abgestimmt.

**Karte**
- Neu aufgebaut und bildschirmfüllend: oben „Strecken“ und Zeitraum, rechts „Ebenen“, 3D, Mein Standort, Ganz zeigen und Vollbild. Ein Tipp auf einen Weg öffnet ihn.
- „Ebenen“ ordnet alles in Kartenbild, Meine Wege und Auf der Karte zeigen.
- Während einer Aufnahme zeigt eine Leiste Zeit, Strecke und Tempo.
- „Strecken“ nach Monaten sortiert, mit Umriss, Länge und Suche.

**3D**
- „Abfliegen“: Kameraflug entlang der Strecke, mit Uhrzeit, Strecke, Tempo und Höhe.
- „Höhenrelief“ einer Strecke und „Jahresgebirge“ mit einem Balken je Tag, beides drehbar (RealityKit).

**Aufnahme und Einstellungen**
- Aufnahmeseite mit großer Uhr, kleiner Live-Karte und allen Werten.
- Konto in neun Bereiche geteilt, jeder Schalter mit einem Satz erklärt.
- „Hintergrund-Check“ prüft, ob die Aufnahme bei gesperrtem iPhone weiterläuft, und führt zur passenden Einstellung.
- Einheiten und Darstellung gelten auch ohne Webkonto.

**Widgets und Dynamic Island**
- Neue Widgets „Ziele“, „Aktive Tage“ und „Rückblick“, neues Bedienelement „Pause und Weiter“ im Kontrollzentrum.
- Das Aufnahme-Widget zeigt den bisherigen Weg und hat Pause und Stopp.
- Sperrbildschirm und Dynamic Island: Balken bis zum nächsten Kilometer und Zeit des letzten Kilometers. Unter „Anzeige“ wählbar, welchen Wert die geschlossene Dynamic Island zeigt, und „Jeden Kilometer melden“ (ab Werk aus). Mit Meilen zählt alles je Meile.

**Nach und während der Aufnahme**
- Nach dem Stopp zeigt „Geschafft!“ Umriss, Strecke, Zeit in Bewegung und Aufstieg; Name vergeben, auf der Karte zeigen oder löschen. Unter 50 m fragt die App „Behalten oder löschen?“. Name und Löschen gelten auch für live gesendete Strecken, sobald sie abgeglichen sind.
- Karte jetzt ohne Grenze bei der Zahl der Wege. Neu: Zeitraum als Jahr, Monat oder Tag mit Pfeilen und Summe, „Abspielen“, „Messen“, „Ort suchen“, „Wann war ich hier?“ (lange drücken), Regenradar des Deutschen Wetterdienstes, „Farbe je Jahr“, Fotos in Gruppen.
- „Fotos aus Mediathek“: findet Fotos mit Ortsangabe auf dem Gerät, passend zum Zeitraum oder zu den Wegen. Nur ausgewählte gehen nach Bestätigung ins Webkonto, Privatzonen und schon vorhandene bleiben außen vor.
- Karte: „Mitdrehen“ folgt der Aufnahme geneigt in Laufrichtung, bis man die Karte berührt.
- „Läuft die Aufnahme noch?“ nach 60 Minuten am selben Ort, mit „Beenden“ direkt in der Mitteilung (abschaltbar).
- Rekord „Längste Serie“.

**Behoben**
- Ein liegendes iPhone zählt keine Strecke, keine Bewegung und kein Tempo mehr.
- Importe über mehrere Jahre: Auf der Karte stehen alle Jahre zur Wahl und jedes zeigt nur seine Wege; ein Tipp öffnet den Tag. Große Importe werden nur noch einmal eingelesen.
- Die Karte nennt Strecken, die noch nicht auf dem iPhone sind, mit „Jetzt laden“ (einmalig auch über Mobilfunk).
- „noch zu laden“ und „noch zu senden“ statt „Downloads offen“.
- Die unterste Zeile der Dynamic Island lag in den runden Ecken. „Kartenbild“ gilt auch für die Heatmap.
- Statistik zeigte nach einer neuen Privatzone zeitweise leere Tage.
- Die Oberfläche wird bei einer Aufnahme nicht mehr bei jedem Punkt vollständig neu gezeichnet.

- Die Mitteilung zum automatischen Start nennt das erkannte Verkehrsmittel nicht mehr, weil sie ins Webkonto geht. Auswertungen der Bewegungssensoren bleiben damit ganz auf dem Gerät.

## 01.01.2027 · Neues App-Icon

- Nadel mit Berglandschaft und orangem Weg, in Ebenen im Icon-Composer-Format (`LH2GPX/AppIcon.icon`): hell, dunkel bei Nacht, klar und getönt. Erzeugt mit `python3 scripts/icon/ios.py`; der Ablauf „App icon“ zeigt, wie Apple es darstellt.

## 01.01.2027 · Vorbereitung für den App Store

- Der Hinweis zur Standortfreigabe „Immer“ nennt jetzt auch den automatischen Start.
- Einzahl bei einer Strecke und einem Tag, „Gerät“ statt „iPhone“ in der Statistik.
- Store-Bilder in drei Größen mit deutscher Statusleiste.

## 01.01.2027 · Pause, Abschnitte, Tempofarben, Heatmap, Kalender, Ziele, Bild teilen

Namen, Werte und Verhalten sind mit der Android-App abgestimmt.

**Neu**
- „Pause“ und „Weiter“ in der App, auf dem Sperrbildschirm, in der Dynamic Island und per Siri. In der Pause speichert die App keine Punkte; Zeit und Weg zählen nicht, die Karte zeichnet keine Linie darüber. Nach 12 Stunden endet die Aufnahme.
- Strecke: Tempofarben in fünf Stufen, Tempoprofil und „Abschnitte“ je Kilometer oder Meile mit Zeit, Tempo und Aufstieg.
- Karte: Zeitraum (neueste 60, ein Jahr, alle Wege), „Heatmap“ und geneigte 3D-Ansicht. Auch Aufnahmen, die noch nicht im Webkonto sind, erscheinen.
- Statistik: „Tage“ als Kalender und Ziele je Woche und Monat (`goal_week`, `goal_month` in den Kontoeinstellungen, in Metern).
- „Bild teilen“ mit Karte und Werten (1080 × 1350). Start und Ziel fehlen ab Werk auf je 200 m, Privatzonen immer.
- Namen von Strecken gelten im ganzen Webkonto und auf allen Geräten (`names` in `POST /sync/changes`).
- Konto: Hinweis auf Apple Maps und das Höhenmodell Copernicus, aus dem das Webkonto fehlende Höhen ergänzt.
- Datenschutz-Datei um „Andere Benutzerinhalte“ ergänzt, weil selbst vergebene Streckennamen jetzt ins Webkonto gehen.
- KML und GeoJSON aus anderen Apps öffnen, bisher nur GPX, XML und JSON.

**Update von Version 1.x**
- Aufgezeichnete Strecken der alten App erscheinen beim ersten Start als Aufnahmen auf dem iPhone und gehen wie andere Aufnahmen ins verbundene Webkonto. Importierte Dateien werden nicht übernommen.

**Behoben**
- Statistiken früherer Jahre blieben nach Importen auf dem alten Stand.
- Namen aus importierten Dateien gingen verloren; der Name einer Strecke fehlte im Titel und im Export.
- Automatisch gestartete Aufnahmen unter 300 m werden verworfen, wenn sie von selbst enden.

**Schneller**
- Importe schreiben den Abgleichstand einmal je Datei statt einmal je Strecke.
- Fotolisten werden nur nach Änderungen neu gebildet, Vorschaubilder direkt in klein gelesen.
- Die laufende Linie auf der Karte hat höchstens rund 1.500 Punkte; der Rückblick liest Dateien im Hintergrund.

## 01.01.2027 · App-Icon wie Android

- Gleiches Icon wie die Android-App (Kartenpin mit Bergen auf Grün), aus deren Vektordatei in 1024 × 1024 gerendert.
- Store-Bilder ohne Mitteilungsdialog, dazu ein Bild der Statistik.

## 31.12.2026 · Akku-Automatik, Protokoll, automatischer Start, Rückblick, gemeinsame Mitteilungen

**Aufnahme**
- Akku-Automatik (abschaltbar): Nach 3 Minuten an einem Ort sinkt die GPS-Genauigkeit auf 100 m, bei Bewegung misst die App wieder genau. Pausen zählen am bekannten Ort, WLAN-Ortungen erzeugen keine Zacken mehr. Profil „Präzision“ bleibt immer genau.
- Aufnahme-Protokoll je Aufnahme (Konto → Aufnahme-Protokoll): Lücken über 5 Minuten mit Ursache (kein GPS, genauer Standort aus, Freigabe, App geschlossen, von iOS beendet, Neustart), Verlauf und Anteil der erfassten Zeit.
- Verkehrsmittel (abschaltbar): Gehen, Laufen, Rad, Auto und Flug mit eigener Strecke und Zeit, aus den Bewegungssensoren und dem Tempo. Die Werte bleiben auf dem iPhone.
- Automatischer Start (aus, nachfragen, starten; Vorgabe aus): iOS weckt die App nach etwa 100 bis 500 m. Automatische Aufnahmen werden nicht live gesendet und enden nach 20 Minuten an einem Ort.

**Daten**
- Statistik ohne Netz und ohne Webkonto aus den Strecken auf dem iPhone; Werte des Servers haben Vorrang.
- Aufnahmen umbenennen. Der Name bleibt auf dem iPhone, auch nach dem Upload, und steht in Exporten.
- Rückblick „Heute vor einem Jahr“ und Monatsbericht in der Statistik und als Mitteilung um 9 Uhr.
- Mitteilungen gemeinsam mit Website und Android (`docs/SYNC-API.md` in LH2GPX_Webseite): gleiche Schlüssel, gelesen und verworfen gilt überall. Kein Push, der Abgleich läuft beim Öffnen und im üblichen Hintergrundtakt.

Neue Freigabe: Bewegung und Fitness. Offen: Messung von Akku und Genauigkeit auf einem echten iPhone.

## 31.12.2026 · Widgets und Dynamic Island

- Live-Aktivität einer Aufnahme auf Sperrbildschirm, in der Dynamic Island, in StandBy, auf der Apple Watch und in CarPlay: Strecke, Dauer, Tempo, Aufstieg, Höhe, Form der Strecke, Live-Status und Stopp-Taste. Sie läuft nach einem Neustart der App weiter und zeigt das Ergebnis nach dem Stopp noch 15 Minuten.
- Widgets „Aufnahme“, „Kilometer“ (7 Tage, 30 Tage, Jahr) und „Letzte Strecke“ für Home-Bildschirm und Sperrbildschirm.
- Ab iOS 18 Start und Stopp im Kontrollzentrum, als Taste auf dem Sperrbildschirm und auf der Aktionstaste.
- Neue Erweiterung `LH2GPXWidget` mit der Kennung `de.roeber.LH2GPXWrapper.Widget` und der App-Gruppe `group.de.roeber.LH2GPXWrapper`, beide aus der App 1.0 übernommen.
- Widgets erhalten nur eine kleine Datei der App mit Summen und der Form der letzten Strecke, keine Koordinaten.

## 31.12.2026 · Vorbereitung App Store

- Datenschutz-Datei `PrivacyInfo.xcprivacy` ergänzt: genauer Standort, Fotos, Benutzer-ID und andere Daten, nur für die App-Funktion und ohne Tracking.
- Unbenutzten Hintergrundmodus `remote-notification` entfernt. Berechtigungen und Signierung sind unverändert.
- `scripts/store-screenshots.sh` erzeugt die Store-Bilder für iPhone 6,9" und iPad 13" im Simulator (Workflow „Store screenshots“).

## 31.12.2026 · Aufnahme ohne Abbrüche, Abgleich ohne Datenverlust

**Aufnahme**
- Eine laufende Aufnahme wird fortgesetzt, wenn iOS die App beendet hat oder das iPhone neu gestartet wurde (höchstens 12 Stunden Lücke). Mit der Freigabe „Immer“ startet iOS die App dafür nach etwa 500 m Bewegung selbst, sonst beim nächsten Öffnen.
- Kein Distanzfilter mehr bei Core Location: Seit iOS 16.4 kann das System Hintergrund-Apps mit Filter anhalten. Mindestabstand und Zeitabstand prüft jetzt die App (`RecordingGate`). Im Stand wird alle 2 Minuten ein Punkt gespeichert, damit Strecken bei Pausen nicht zerfallen.
- Punkte werden einzeln an eine Datei angehängt, statt je Punkt den gesamten Abgleichstand neu zu schreiben. Ein Speicherfehler beendet die Aufnahme nicht mehr.
- Bleiben Standorte drei Minuten aus, fordert die App sie neu an. Läuft sie nicht mehr, erscheint nach 20 Minuten eine Mitteilung.
- Beim Stoppen werden die letzten Live-Punkte noch live gesendet. Bisher wurden sie eine eigene kleine Strecke.
- Zeitstempel mit Millisekunden, „Präzision“ erreicht wirklich 1 s, GPS-Rauschen im Stand zählt nicht als Strecke, Aufstieg erst ab 3 m Höhenänderung.

**Abgleich**
- Eigene Aufnahmen werden vor langen Downloads gesendet.
- Punkte werden nie verworfen: Lehnt der Server sie ab, bleiben sie auf dem iPhone. Ein abgelehnter Eintrag hält die übrigen nicht mehr auf.
- Vier Strecken gleichzeitig laden und den Stand je Gruppe statt je Strecke speichern.
- Unbekannte Änderungsarten und eine beschädigte Zustandsdatei legen den Abgleich nicht mehr lahm.

**Neu**
- Noch nicht übertragene Aufnahmen ansehen, exportieren und verwerfen (Karte → Strecken).
- Hintergrund-Check, Zeit in Bewegung, Durchschnitts- und Höchsttempo, Aufstieg; Abstand im Profil „Individuell“ einstellbar.
- Start und Stopp über Siri, Kurzbefehle und Aktionstaste.

Offen: Test auf einem echten iPhone. Die Live-Aktivität braucht noch ein Widget-Ziel mit eigener Signierung.

## 21.12.2026 · PR #62, O01–O04 Teilumsetzung

- Kontoabhängige Workspaces, W3-Sync-Korrekturen, optionale GPS-Genauigkeit, strikter Konfliktstatus, begrenzte Wiederholungen und lesende Importliste; sieben Trackingprofile inklusive Individuell. Main-CI erfolgreich.
- Interner Xcode-Cloud-Trigger `94966f6` gepusht; iOS-Archiv und Xcode-Cloud-Gesamtworkflow erfolgreich (12:45 MEZ), Trigger-CI erfolgreich; tatsächliche TestFlight-Verfügbarkeit noch zu prüfen. [Paketstatus](docs/O01-O04.md).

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
