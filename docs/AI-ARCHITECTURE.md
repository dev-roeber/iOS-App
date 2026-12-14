# LH2GPX 2.0 · Lokale Antworten · Recherche und Plan vom 14.12.2026

## Entscheidung

iOS 26 bleibt die Untergrenze. Das System stellt das lokale Standardmodell bereit. Apple dokumentiert keine allgemeine Rangliste aller Modellgewichte auf dem Gerät. Vor jeder Modellaufgabe Verfügbarkeit und Sprachunterstützung prüfen. Bei fehlender Unterstützung bleiben direkte Abfragen und Faktenberichte nutzbar.

Private Cloud Compute ist eine eigene Serveroption ab der neuen SDK-Generation. Apple nennt Zugangsvoraussetzungen (Small Business Program, weniger als zwei Millionen Erstdownloads), Entitlement, Netzverbindung und Tageskontingente. Keine Berechtigung und keine automatische Übertragung in dieser Änderung. Eine spätere Option braucht einen gesonderten Nachweis für Account, Datenschutz und Produktnutzen.

## Umsetzungsplan

1. Kalendergrenzen, Abfragebeschränkungen, Rückfragen und Tests in LH2GPXCore. Halboffene lokale Zeiträume, eindeutige explizite Datumsangaben, keine Ausweitung ungültiger Filter auf die gesamte Historie.
2. Chat und Siri teilen sich eine Lesepipeline. Direkte Fälle zuerst. Bei freier Formulierung erzeugt das lokale Modell nur strukturierte Suchparameter. Der Ausführer prüft diese, liest SwiftData im Hintergrund und formatiert gespeicherte Fakten. Kein ausführbares Modell-SQL, keine freie Faktenerfindung, keine Übernahme von Anweisungen aus Weg- oder Ortsnamen.
3. Rückblicke und Wetter zeigen belegte Werte. Das Modell darf Schwerpunkte bestimmen. Titel folgen dem separaten Ortsfix. Keine Änderung des CloudKit-Schemas.
4. Schnittstellen ohne Apple Intelligence nutzbar machen. Veraltete Anfragen verwerfen. DE und EN sowie manuelle Wiederholungstests auf Geräten beider OS-Generationen.
5. Vor Freigabe mit synthetischen Daten Mehrfachläufe für Toolauswahl, Zeitraum, Zahlen, Fehlertyp, Laufzeit und Speicher. Keine persönlichen Daten in Evaluationsprotokollen. Apple Evaluations als separater Testbaustein für aktuelle SDKs prüfen.

## Primärquellen

- [SystemLanguageModel](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel) und [Sprachunterstützung](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/supportslocale(_:))
- [Guided Generation](https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation) sichert die Ausgabeform. Fachliche Richtigkeit muss die App prüfen.
- [Tool Calling](https://developer.apple.com/documentation/foundationmodels/expanding-generation-with-tool-calling), [Safety](https://developer.apple.com/documentation/foundationmodels/improving-the-safety-of-generative-model-output) und [Kontextfenster TN3193](https://developer.apple.com/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window)
- [PCC-Zugang](https://developer.apple.com/private-cloud-compute/) und [WWDC26 Modellvergleich](https://developer.apple.com/videos/play/wwdc2026/319/)
- [WWDC26 Evaluations](https://developer.apple.com/videos/play/wwdc2026/298/)

## Lokaler Implementierungsstand und Übergabe

- [Apple Modellmatrix und Laufzeiterkennung](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models) nennt auf dem A17 Pro unter iOS 27.2 AFM 3 Core mit 8K Kontext. Pro Gerät steht nur eine lokale Variante bereit. Die Einstellungen lesen variant.displayName und contextSize auf iOS 27 mit passendem SDK. Die Anzeige hängt vom tatsächlichen Modellstatus ab.
- AssistantModel nutzt für Siri und Chat DistanceQuestion, HistoryQuestion und LocalQuery. Direkte Fragen sind modellfrei. Die freie Klassifikation liefert ausschließlich einen Typ und kopierte Zeitraum-/Ortstexte. LocalReader formatiert Ergebnisse mit Zeitfenster und einem generischen Quellenhinweis. Die Suche umfasst höchstens zehn ausgegebene Tage mit bis zu vier Namen pro Tag. Wetterfragen in diesem Pfad liefern Tageshöchstwerte. Keine Einzelbeleglinks.
- Ein Sitzungswechsel verwirft veraltete Resultate. Explizite Zeitraumkorrekturen nach einer Distanzfrage bleiben möglich. Der Assistent führt keine unbeschränkte Dialoghistorie im Modell. Freie mehrteilige Fragen können eine Rückfrage auslösen. Eine semantische Fehlklassifikation bleibt möglich.
- LocalIntelligence.report ordnet vorgefertigte Fakten über einen geprüften Index. Namen aus freien Eingaben und GPS-Rohpunkte werden dafür nicht benötigt. Wettertexte stammen aus dem WeatherKit-Cache. Bereits gespeicherte Tagesberichte werden erst bei manueller Neuerstellung ersetzt. Die bestehenden Dienste Apple Karten, WeatherKit und optionale iCloud-Synchronisation sind vom lokalen Modell getrennt.
- Nach ausdrücklichem Build-Go die Core-Suite einschließlich DayHeadingTests und LocalQueryTests ausführen und Macro-Expansion, Verfügbarkeit, Siri und beide Sprachen im Apple-SDK prüfen. Auf A17 Pro mit aktivem/deaktiviertem Modell und iOS-26-Gerät testen. Kein bestätigter Geräte- oder SDK-Test während der Build-Pause.

### Geräteabnahme

Je Formulierung zehn Wiederholungen mit synthetischen Testtagen. Monatserster 55 km, 14. des Monats 124 km, Folgetag 500 km bei Bezugstag 14. Erwartet sind 179 km für den laufenden Monat. Zusätzlich Jahreswechsel, 29. Februar, Sommerzeit, unbekannter Ort, fehlende GPS-Zeit, fehlende Fahrradklassifikation, manipulierter Ortsname und Reset während einer laufenden Anfrage prüfen. Für jeden Lauf nur erwartete und gewählte Operation, richtige Grenzen, Übereinstimmung der Fakten, Rückfrage oder Fehlermeldung und Latenz erfassen. Keine Standorte protokollieren. Erst nach geprüften Referenzläufen die Modellqualität bewerten.

## Backend-Audit und Kartenbezug · 14.12.2026

**Stand im lokalen Arbeitszweig.** AssistantModel gibt für ungefilterte Tages- und Distanzabfragen das geprüfte halboffene Zeitintervall zusammen mit dem Text weiter. Chat öffnet für Ortsübersichten HistoryMapResult automatisch. Distanzantworten haben einen Kartenbutton. Siri bleibt textbasiert. Zurück führt zum Chat. Jeder Button behält seinen eigenen Zeitraum. Die Ansicht liest den aktuellen SwiftData-Bestand erneut. Änderungen durch Import oder Sync können daher vom älteren Antworttext abweichen.

LocalReader zählt über den gesamten Zeitraum in 64er-Batches. Top fünf nach gespeicherter Bezeichnung, keine eindeutigen Orte. Wegpunkte zählen nicht als Besuche. Die Karte verwendet Day.displayTracks, die Strecke Day.distanceMeters. Aktivitäten können zur Distanz beitragen, obwohl die Karte detailliertere Pfade zeichnet. Über 31 gespeicherte Tage werden die Geometrien monatsweise geladen. Der gemeinsame Zeitraum gilt für Gesamtstrecke und Tageszahl. TerrainMapView verarbeitet Geometrie im UI-Pfad, daher Profiling mit dichten Einzelmonaten offen. Rückfragen übernehmen nur ungefilterte Tages- und Distanzintervalle. Kein persistentes Chatgedächtnis.

### Datenquellen und nächste Schritte in Reihenfolge
1. Day, Track, Visit in SwiftData sind die fachliche Quelle. LocalReader, HistoryAnswer, AssistantModel.sum und StatsModel haben unterschiedliche Abfragen. Gemeinsames typisiertes Ergebnis mit Zeitraum, Datenstand, Quellen-IDs, Abdeckung, Einheiten und fehlenden Werten einführen. Angezeigte Zusammenfassung, Vergleich, Siri und Kartenansicht auf dieselben Regeln testen. Tageszuordnung nach Start kann Mitternacht überschreiten. Aufenthalte für Dauerabfragen am Intervall schneiden. Zeitzone des Imports explizit berücksichtigen.
2. Visit hat teils placeID und Namen. Lokaler, löschbarer Ortsindex mit ID, Alias, Herkunft und Unsicherheit. Ohne ID räumliche Kandidaten nach Radius bilden und mehrdeutige Zuordnungen bestätigen lassen. Keine Städte aus Modellwissen ergänzen. Abfragen nach Nähe über räumlichen Vorfilter und exakte Distanz. Namenssuche allein belegt keinen See.
3. Track.pointData nur bei Geometriebedarf dekodieren. Abgeleitete Tageswerte nach Quelle und Aktivität, Zeitgrenzen, Bounding Box und vereinfachte Geometrie lokal vorhalten. Nach Import, Umbenennung, Löschung und CloudKit-Änderung betroffene Tage neu berechnen. Bei veraltetem Index auf Originaldaten zurückgreifen. Kein CloudKit-Schemawechsel für Cache.
4. Wetter-Minimum, Maximum, Symbol und optionaler Detailcache mit Zeitbezug getrennt abfragen. Fotos nur mit Freigabe und expliziter Auswahl. Eingeschränkten Fotobestand und fehlende Wetterwerte ausweisen. Live-Aufnahme getrennt vom gespeicherten Verlauf behandeln. Kontext für sichtbare Karte nur nach bewusster Übernahme. Keine implizite Übertragung an externe Dienste.
5. Lokale geprüfte Operationen für zusammengesetzte Fragen als begrenzten Abfrageplan kombinieren. Keine freien Datenbankbefehle. Zeit, Geometrie und Summen deterministisch berechnen. Semantische Suche nur für Freitext wie bestätigte Notizen evaluieren. Keine Einbettungen aller GPS-Punkte. Modellvarianten mit denselben Referenzfragen auf Datumsgrenzen, korrekte Filter, unbelegte Behauptungen, Latenz und Speicher messen.

Apple-Quellen zu [Tools](https://developer.apple.com/documentation/foundationmodels/expanding-generation-with-tool-calling), [Kontext](https://developer.apple.com/documentation/foundationmodels/managing-the-context-window) und [Evaluation](https://developer.apple.com/documentation/evaluations/evaluating-language-model-responses).

Nach Build-Go prüfen: November 2026 in Europe/Berlin, zurück und „Und wie weit?“, „Und im Oktober?“, früheren Kartenbutton erneut öffnen, Chat löschen, leere Monate, Jahr mit Monatswechsel, Marker ohne Namen, Entfernung ohne GPS-Pfad, Siri ohne Navigation. Neue Core-Tests noch nicht ausgeführt.

## Phase 3 · Gemeinsame Auswertung
StatsRollup fasst Tageszeilen nach lokalem Kalendertag zusammen. Distanzen verschiedener Zeilen werden addiert, identische Importe müssen weiterhin beim Import dedupliziert werden. Negative und nicht endliche Werte werden verworfen. measuredMeters trennt fehlende Messwerte von einer gemessenen Null. Durchschnitt umfasst alle erfassten Tage. Wegpunkte zählen nicht als Besuche, namenlose Aufenthalte zählen ohne Ranglisteneintrag. StatsRollup.history liest halboffene Zeiträume in abbrechbaren 64er-Blöcken für Chat, Siri, Monatsvergleich und Tagesrangliste. Karte und Dashboard verwenden dieselbe Aggregation. Keine neuen Netzwerkaufrufe und keine Schemamigration. 53 Core-Tests lokal grün. Nächster Schritt ist die Trennung von Ortsidentität und angezeigtem Namen.

## Phasen 4–5 · erster lokaler Ortsindex
VisitIndex.Request wird vor dem Sprachmodell für „Wie oft war ich bei X?“ und „Wie oft war ich im Umkreis von 500 m um X?“ ausgewertet (auch englisch). Alle Jahre, gültige datierte Aufenthalte, keine Wegpunkte. Anker benötigt exakten gespeicherten Namen und eindeutige Place-ID. Pro ID werden auch anders bezeichnete Besuche erfasst. Radius 1–50000 m ab letztem Besuchspunkt, Breitengrad-Vorauswahl und Haversine, inklusive namenloser Aufenthalte. Keine dauerhaft gespeicherten zusätzlichen Ortsdaten. Pro Frage O(n) Indexaufbau. Kein allgemeiner POI-Dienst. Offene Arbeit: manuell bestätigte Identitäten, persistente Aliasse und Radien, zeitliche Filter, inkrementelle Invalidierung. 54 lokale Tests bestanden. Keine TestFlight-Auslieferung.

## Interner TestFlight-Kandidat · Filter und Karte
HistoryFilter kombiniert lokales Kalenderintervall, Wochenenden und klassifizierte Radfahrten. Chat-Beispiel „Wo war ich im November?“ → zurück → „Davon nur die Wochenenden“ → zurück → „Nur Fahrradfahrten“. Vorherige Karten behalten ihre Filter. Radfahrten verwenden ausschließlich cycling/on_bicycle. Google-Aktivitäten können nur Start und Ziel enthalten. Tagesdetails öffnen den vollständigen Tag. Hauptkarte zeigt Zeitraum und Kennzahlen, Auswahl per Datum oder Ebenenknopf, Offline-Gebiete im Menü. Live-Aufnahme bleibt unabhängig sichtbar. Auf Gerät Bedienung bei großer Schrift, GPS-Aufzeichnung, Kartenwechsel und leere Zeiträume prüfen. Keine externen KI-Dienste oder Schemaänderungen. Weitere Phasen laut Plan offen.

## Länder, Verkehrsmittel und Datenqualität
Die lokalen Abfragen in RecordedEvidence gehen der Modellplanung vor. Datenquelle sind gespeicherte Aufenthaltspunkte mit Startdatum bzw. klassifizierte Google-Aktivitäten. Ergebnisse nach Starttag im Gerätekalender. Flugsegmente sind keine gesicherten Flugzahlen. Der Datenqualitätsbericht markiert Zeitfehler, Nullstrecken und Geschwindigkeiten über 1200 km/h. Keine Löschung oder automatische Umklassifizierung. Karten verwenden maximal 40 gespeicherte Treffer pro Seite. Beim Google-Reimport bleiben manuelle Wegpunkte erhalten.

Grenzen: Natural Earth Admin 0 Countries 1:10m, Public Domain, https://www.naturalearthdata.com/about/terms-of-use/
Quelle https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_admin_0_countries.geojson
SHA256 239eec57ac17f100a11e2536cffc56752c318b50ae765b0918ff7aab4ce8f255
ci_scripts/pack_borders.py wandelt ISO_A2_EH in 239 lokale Dateien um. Je Polygon Ringzahl, je Ring Punktzahl und Längen-/Breitengrad in Mikrograd, Int32 little endian. Die Grenzen sind vereinfacht, Küsten, Inseln und umstrittene Gebiete können abweichen. Ein fehlender Treffer ist kein Nachweis der Abwesenheit. Keine Zeitfilter bei Länderfragen im ersten Stand.

## Paket 1 – optionale Chat-Anbieter

Apple Intelligence bleibt Standard. Private Cloud Compute ist in diesem Build deaktiviert.
Nur manuell eingegebene freie Fragen nach lokaler Prüfung können einen externen Parser nutzen.
Vorschau und Einwilligung einmalig, im Chat oder bis zum Widerruf. Änderungen am Ziel,
Modell, Schlüssel oder Ausgabelimit widerrufen die Freigabe. HTTPS ohne Redirects,
Schlüssel pro Anbieter und Basis-URL im lokalen Schlüsselbund. Modellliste nur auf Anforderung.
Externe Modelle erhalten die aktuelle Frage und ein kurzes Schema. Antworten werden als
LocalQuery validiert und lokal ausgeführt. Fehler führen zur lokalen Auswertung.
Keine automatischen Folgeanfragen. Das Ausgabelimit ist keine Kostenobergrenze.
ProviderTests verwenden synthetische Antworten. Live-Kompatibilität und Datenschutzangaben
vor öffentlicher Freigabe für die verwendeten Anbieter prüfen.

## Paket 2 · Reiseabfragen
„Welche Länder habe ich seit 2015 besucht?“ → „Davon nur Flugreisen“ → „Wie lange war ich jeweils dort?“ → „Zeige mir die Reisen auf einer Weltkarte“ → „Erstelle daraus einen Reisebericht als PDF“.
TravelKnowledge hält je Gespräch einen lokalen Stand aus datierten Besuchen und Google-Flugsegmenten.
Neue Hauptfrage lädt neu. Folgefragen filtern denselben Stand. Karten lesen die Originale über IDs erneut.
„Suche nach Bahnhof“ nutzt Besuchsnamen und bei verfügbarem Systemwortmodell ähnliche Einzelwörter.
Jahresgrenzen im Gerätekalender. Flugzuordnung ist eine Näherung nach Zielstaat und zeitlicher Nähe.
Dauer aus vereinigten Besuchsintervallen, ohne Hochrechnung. PDF enthält nur die sichtbare Zusammenfassung.
TravelPlanTests prüfen Abfragefolge und synthetische Modellantworten. Keine Live-Modellvergleiche.
Deutsche Bundesländer · Natural Earth 1:10m Admin 1 (Public Domain), https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_admin_1_states_provinces.geojson · SHA256 22d0e3ad85eb3e27f17cabf8ba2d50e554fbc27a87796ff891d958185da62fb5. pack_borders.py separat ausführen und nur DE-*.bin übernehmen.

## AI Engine 2.0 · erste Implementierungsstufe (WIP)
Diese Sektion beschreibt den neuen Entwicklungsstand; die oben dokumentierte ausschließliche externe Klassifizierung ist historisch.

### Routing und Datenschutz
- `DestinationContext` speichert das zuletzt eindeutig erkannte Land/Bundesland sowie einen optionalen Zeitraum ausschließlich in der Chat-Sitzung. Expliziter Zielwechsel ersetzt das Ziel; „Nur 2019?“ schränkt Starttage ein. Andere Fragen können den Kontext zurücksetzen. Kartenbelege bleiben an der Antwort. Siri behält den bisherigen lokalen Pfad.
- `ProviderRequest.Mode` trennt Abfrageplanung (`plan`), frei gewählte Textantwort (`text`) und synthetischen Test (`probe`). Nur der ausdrücklich aktivierte freie Modus streamt unvalidierten Text. Keine GPS-Datenbank, keine früheren Nachrichten, keine automatisch übermittelten Auswertungen; nur die aktuelle Eingabe und Systeminstruktion. Der externe Plan bleibt validierungspflichtig. Direkte Standortabfragen bleiben modellfrei; allgemeine ortsbezogene Freitextantworten sind **keine** verifizierten Fakten.
- Freigaben bleiben nach Anbieter, HTTPS-Ziel, Modell, Budget und Modus getrennt. Bestehende alte Freigaben gelten wegen des erweiterten Scopes nicht automatisch für den neuen Modus. Widerruf/Konfigurationsänderung verhindert weitere Ausgabe beim nächsten empfangenen Block; Stop und Reset stornieren den aktiven Chat-Task. Bereits übertragene Daten können nicht zurückgerufen werden.
- Keine CloudKit-Schemaänderung, keine neuen Abhängigkeiten, kein PCC.

### Transport, Limits und Diagnose
- Abfrageplan: 64–1024 Tokens, bisheriger Standard 128. Freie Antworten: 256–8192 Tokens, Standard 4096. Test: 32 Tokens. Eingabe im freien Modus höchstens 8000 UTF-8-Bytes. Das effektive Modell-/Gateway-/Kontextlimit kann niedriger sein; noch keine allgemeine dynamische Capability-Erkennung.
- OpenAI-kompatibles SSE und Anthropic-Eventformat werden inkrementell geparst. Keine simulierte Schreibanimation. UTF-8 wird je vollständiger Zeile dekodiert; Abschlussereignis erforderlich, fehlender Abschluss oder Anbieterfehler wird nicht als erfolgreiche Antwort markiert. Nicht regulärer Finish-Grund kennzeichnet unvollständige Ausgabe. Antwort-/Eventgrößen sind begrenzt; Ressourcenzeitlimit 180 s für nicht streamende und 600 s für streamende Anfragen, Request-Timeout 60 s.
- Einstellungen testen Modellliste getrennt von einer festen OK-SSE-Frage und einer festen Abfrageplanfrage. Nur ausdrücklicher Teststart, keine automatischen kostenpflichtigen Testanfragen. HTTP 401/403/429, DNS, TLS, Timeout, Modell/Endpoint, JSON-Validierung und nicht unterstützte Abfrage werden getrennt gemeldet.
- Lokale Diagnosehistorie in UserDefaults, höchstens 100 Einträge, 30-Tage-Fenster (alte Einträge werden bei neuen Messungen verworfen). Enthält Anbieter, Stufe, Datum, Dauer, HTTP-Status, Body-Bytezahlen, erste Textausgabe, gemeldete Tokenzahlen, eingeschränkten Finish-Grund und bereinigtes Ergebnis. Keine Prompts, Antworten, Schlüssel, URLs, GPS-Daten oder Modellnamen in der Historie. Kein CloudKit-Sync. Fehlende Tokenangaben werden nicht geschätzt; Ausgabe/s ist eine gekennzeichnete Näherung aus gemeldeter Ausgabe und Messdauer. Der Verlauf ist löschbar. HTTP-Erfolg und Planvalidierung getrennt; die lokale Datenbankausführung ist noch nicht Teil der Telemetrie.
- Der private Ollama-Gateway auf devroeber wurde auf 8192 Ausgabetokens erweitert (Toolbox-Commit `b20514a`, Live/Repo-Code abgeglichen). Gateway-Kontextbudget 16384, konservative UTF-8-Byte-Abschätzung plus Framing; keine exakte Tokenisierung. HTTPS mit expliziter Tailnet-IP: 4096-Budget-SSE HTTP 200 inkl. [DONE] und Tokenusage, 8192-Budget-Chat HTTP 200, 8193 und übergroßer Kontext HTTP 400, ohne Key HTTP 401. Kurze synthetische Generierungen; keine vollständige 8192-Token-Ausgabe oder iPhone-Abnahme. Kein Funnel.
- `ProviderTests` deckt zusätzlich Budget-/Freigabetrennung, SSE, Providerfehler und den USA→Italien→2019-Dialog auf Core-Ebene ab. SwiftUI-Laufzeit und physisches Gerät sind separat abzunehmen.

### Restlicher Masterplan (nicht als fertig markieren)
P0: dynamische Modellgrenzen in der App, längere Gateway-Lasttests, umfassende Abbruch-/Widerrufs-/Netzwerktests, semantisch zuverlässiger Plan, gemeinsame Kontextverwaltung für alle Orte/Aktivitäten, echte Gerätediagnostik. P1: lokale und externe End-to-End-Telemetrie einschließlich Fallback und Datenwerkzeugen, getrennte Anbieter-/Modellstatistiken, Kosten, Charts, Ressourcenmonitoring, Markdown, Regeneration, erweiterte QueryPlan-/Result-Architektur, optionale lokal generierte Zusammenfassungen. Provider-spezifische Live-Tests, Apple Intelligence Streaming und Datenschutz-/Store-Abnahme offen.

## AI Engine 2.0 · zweite Implementierungsstufe (WIP)
- Modellliste liefert bei kompatiblen eigenen Servern optional die expliziten Gateway-Felder `gateway_max_output_tokens` und `gateway_context_budget`. Nur positive ganzzahlige, begrenzte Werte; widersprüchliche Duplikate werden ohne Grenzwerte behandelt. Kein Raten von Modellkontexten. Katalog im Arbeitsspeicher, an den normalisierten Anbieter/Endpoint gebunden; nach Anbieter-/Endpoint-/Schlüsselwechsel oder Neustart neu laden. Bei unbekannten Angaben bleiben bisherige App-Limits. Das effektive Anfragebudget berücksichtigt gemeldete Grenzwerte und konservative UTF-8-Bytes des tatsächlichen Prompts plus Framing. Scope und Sendevorschau verwenden das effektive Budget; keine zusätzliche Datenübertragung.
- Live-Anzeige während aktiver Netzwerkaufrufe: Phase, Laufzeit, HTTP, gelesene Body-Bytes, erste Textausgabe, gemeldete Tokens. Inaktive Anzeige verspricht keinen aktuellen Online-Status. Kein automatischer Polling-/Kostenverkehr.
- Separate Chat-Vorgänge und Netzwerkereignisse, gemeinsame lokale Historie (100 Ereignisse / 30 Tage). Chat-Routen: modellfrei lokal, Apple-Planung, externer Plan mit lokaler Berechnung, externer Text, Fallback oder Konfigurationsfehler. Rückfragen getrennt von erfolgreicher Verarbeitung. Einwilligungswartezeit nicht mitgerechnet; nicht gesendete Fragen ohne Freigabe und Siri/Rückblicke nicht erfasst. Eine fachlich korrekt ausgeführte Abfrage kann auch null Treffer liefern. Netzwerk-Body-Größe bezeichnet übergebene/gelesene Body-Bytes, nicht tatsächliche TLS-/Netzwerkbytes. Median und P95 nach Nearest Rank, getrennte gemeldete Eingabe-/Ausgabetokens, Berichtsvollständigkeit, Latenzpunktdiagramm. Keine neuen personenbezogenen Telemetriefelder.
- Antwort kennzeichnet den tatsächlich gewählten Verarbeitungspfad; kein Zugriff des externen Modells auf GPS-Rohdaten. Kosten, CPU/RAM/GPU, allgemeiner Gesprächskontext und Apple-Streaming bleiben offen.
- Hauptkarte: bisherige kleine KI-/Heatmap-Symbolknöpfe werden durch beschriftete Direktaktionen oberhalb der Zeitraumkarte ersetzt; Aufnahme, Wetter, Zeitraum-/Ebenenauswahl und bisheriger Heatmap-Index bleiben erhalten. Geräteprüfung der Safe Area, großer Schrift und Aufnahmezustand erforderlich.

## Paket 1 · gemeinsame lokale Kontext- und Abfrageplanung
- `ConversationContext` hält genau einen aktiven Zeitraum-/Aktivitäts-, Ziel- oder Reisekontext. `AssistantQueryPlan` routet bekannte lokale Folgefragen typisiert; `Resolution` kapselt das Ergebnis mit Karte/Belegen, Route und Status. Nicht unterstützte Verweise lösen lokale Rückfragen aus, statt Filter zu verwerfen oder eine isolierte Frage extern zu senden.
- Zeiträume mit Wochenend- und klassifizierten Aktivitätsfiltern (nicht nur Fahrrad) verwenden denselben `HistoryFilter` für Berechnung und Karte. Explizite neue Abfragen ersetzen alte Kontexte. Bei gefilterten Wegen keine ungefilterten Aufenthaltsmarker.
- Umfangreiche, frei kombinierbare Werkzeugketten, alle Orts-/Radius-Folgefragen und generative Faktensynthese sind weiterhin nicht abgenommen. Keine neue SwiftData-Struktur.

## Paket 2 · Gesprächsbedienung und optionale Kontextfreigabe
- Letzte Frage neu berechnen: ursprünglichen lokalen Scope wiederherstellen, Antwort neu lesen, keine einmalige externe Freigabe wiederverwenden. Kopieren über Textauswahl; Inline-Markdown für freie KI-Texte, Links deaktiviert.
- Explizit speicherbare Gesprächs-Textkopien im gerätegeschützten, vom Backup ausgeschlossenen Archiv (20 Gespräche, 2 MiB gesamt, 256 KiB Text pro Kopie). Suchen, ansehen und löschen. Kein CloudKit, keine Karten-IDs, keine automatische Wiederverwendung des Archivs. Gesamtdatenlöschung entfernt auch dieses Archiv.
- Optional bis zu vier vollständige freie Frage-Antwort-Paare (höchstens 6000 UTF-8-Bytes) desselben Anbieter-/Endpoint-/Modell-Scopes im RAM. Nur im freien Modus, nur nach bewusster Auswahl, für jeden Kontextversand eigene vollständige Sendevorschau und Einzelfreigabe. GPS-Datenbank, lokale Fakten und gespeicherte Archivtexte werden nicht in den Request aufgenommen; Nutzereingaben können persönliche Angaben enthalten. Einbezogene Nachrichten zählen zum Gateway-Budget. Unvollständige Antworten gelangen nicht in den Verlauf. Keine automatische Kontextfreigabe.
- Kein chatübergreifendes semantisches Gedächtnis, kein vollständiger Markdown-Blockrenderer; Archivkopien sind kein fortsetzbarer Faktenkontext.

## Paket 3 · Modellverwaltung
- Private iOS-Gateway-Allowlist: `llama3.2:3b` (8192 Ausgabe / 16384 Kontext), `qwen3:8b` (4096 / 8192). Gateway-Policy, keine Modellgarantie. Brain- und Embedding-Modelle bleiben ausgeschlossen. Weiterhin eine parallele Generation. Toolbox 90261ba live; Gateway-Authentifizierung und negative Modell-/Parameterprüfungen erfolgreich. Qwen-Generierung im 22-s-Test nicht bestätigt (Timeout, danach 429 im belegten Slot). Kein erfolgreicher Qwen-Langtest.
- Modellliste liefert optional `gateway_sampling` als echtes Boolean. Nur bei explizit gemeldeter Unterstützung und aktivierter Einstellung werden Temperatur/Top-P an freie Antworten übergeben; Planung/Probe unverändert. Parameter begrenzt, im Freigabescope berücksichtigt und im Payload sichtbar. Kein automatischer Modellvergleich mit kostenpflichtigen Anfragen.

## Paket 4 · Monitoring und Diagnoseexport
- Optional gemeldete Gateway-Fähigkeit `gateway_diagnostics` aktiviert manuelle, authentifizierte Abfrage `GET /v1/diagnostics`. Nur der vorhandene private HTTPS-Endpoint; keine Chat-/GPS-Daten, keine Prozesslisten oder anderen Modellnamen, kein Polling. CPU-Stichprobe, RAM, Host/Gateway-Uptime, Ollama-Erreichbarkeit, aktiver Slot und Zähler seit Neustart, tatsächlich geladene erlaubte Modelle inkl. gemeldeter Größe/VRAM/Kontext. Keine globale GPU-Auslastung oder Modellladezeit. Toolbox 238d409 live, 6 Offline-Tests, HTTPS ohne Key 401, mit Key 200 und Capability 200.
- Neue Telemetrieereignisse für Generierungen erhalten optional einen gerätespezifisch gesalzenen Modell-/Endpoint-Hash, keine Roh-ID/URL. Bisherige Ereignisse ohne Hash bleiben anbieterbezogen. Modellstatistik nur für gewähltes Modell, Fenster weiterhin 100 Ereignisse / 30 Tage. Kosten optional aus manuell eingegebenen EUR-Tarifen pro Mio. Tokens und vollständigen gemeldeten Tokenpaaren berechnet, mit Abdeckungszahl. Keine Rechnungsbeträge oder automatisch geladenen Preise. Tages-/Wochen-/Monatsschätzung im verbleibenden Fenster.
- Bereinigter CSV-Text per explizitem Teilen: nur Datum, feste Kategorien, Status und Messwerte, kein Hash, kein Freitextfehler, keine Inhalte. Gesamtdatenlöschung entfernt auch Modellstatistik-Salz und Tarifkonfiguration.

## Paket 5 · Apple Intelligence Streaming
- Freier lokaler Chat mit `SystemLanguageModel.default`, `LanguageModelSession.streamResponse(to:options:)` und kumulativen Snapshots. Kein PCC, keine Netzwerkanfrage und kein Zugriff des Modells auf die Standortdatenbank. Nur optionaler lokaler Dialogkontext desselben Apple-Scopes; externe freie Paare werden beim Wechsel verworfen. Konservatives Eingabebudget 2400 UTF-8-Bytes und lokales Ausgabelimit 128–1024. Apple kann am Cap ohne Fehler abschneiden; tatsächliche Tokenusage/Finish-Grund werden hier nicht behauptet. Laufzeit/erste Ausgabe gemessen. Stop, Reset, Deaktivierung und Konfigurationsrevision geprüft.
- Optionaler Menüpunkt „Lokal erläutern“ für eine kurze vorhandene Faktenantwort (max. 1800 UTF-8-Bytes), nur bei Apple-Auswahl. Separate generierte Erläuterung, Originalfakten bleiben erhalten, keine erfundenen Zusatzwerte gewünscht. Generierter Text ist nicht selbst als Faktenquelle validiert.
- Apple-Verfügbarkeit und Modelllabel im Einstellungsbereich. Private Cloud Compute erfordert das von Apple genehmigte Managed Entitlement `com.apple.developer.private-cloud-compute`; keines ohne bestätigte Freigabe hinzufügen. Referenz: https://developer.apple.com/documentation/foundationmodels/adding-server-side-intelligence-with-private-cloud-compute/ und https://developer.apple.com/documentation/foundationmodels/languagemodelsession/streamresponse(to:options:). Physische Apple-Intelligence-Abnahme offen.

## Paket 6 · Qualitätssicherung und Netzwerkgrenzen
- Byteweises, Core-getestetes SSE-Framing mit UTF-8 erst an Zeilengrenzen, LF/CRLF/CR, BOM, Größenlimits, verpflichtendem Terminalereignis, unvollständiger Ausgabe und validierten Usage-Zahlen (keine JSON-Booleans als Token). Laufende externe URLSessions werden beim Freigabewiderruf invalidiert; Stop/Reset stornieren den Chat-Task. Physische Geräte-/Netzwerkabbruchtests bleiben nötig.
- GitHub CI führt zusätzlich die statische Release- und Intent-Konfigurationsprüfung aus. Alle TestFlight-Stände bleiben eigene nachvollziehbare Commits; WIP-Tests und Apple-Archivierung sind getrennte Nachweise.
- Live-Synthetik 14.12.2026 nach Toolbox 238d409: Llama SSE 4096-Budget HTTP 200, [DONE], TTFT 6.840 s, Dauer 7.008 s, 33/3 Tokens; kurze Antwort. Qwen SSE HTTP 200, 16 Events innerhalb 17.09 s, kein sichtbarer Text und kein Terminalevent vor bewusstem Testabbruch. Qwen-Abnahme, vollständige lange Ausgabe, iPhone-DNS/TLS/Abbruch, echte Providerzugänge (OpenAI, Claude, Gemini, LM Studio, andere kompatible Server), Apple-Gerät/PCC und App-Store-Datenschutzprüfung nicht als bestanden markieren.
