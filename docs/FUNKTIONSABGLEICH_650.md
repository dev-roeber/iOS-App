# LH2GPX · Funktionsabgleich 001–650

14.12.2026 · dev-roeber/iOS-App · Basis 4089445. LH2GPX ist eine eigenständige veröffentlichte App. Die Nummern und die Reihenfolge der Top 30 stammen aus der Vorlage. Deren Status und Buildangaben wurden verworfen. Kurzbezeichnungen sind auf LH2GPX übertragen.

Statische Sichtung ausgewählter Implementierungen und Tests sowie Suche nach Funktionsmerkmalen in Sources und wrapper. Keine Prüfung des Store-Binaries, kein neuer Build, keine Geräte- oder UI-Abnahme. Die Einschätzung je Gruppe ist eine Planungshilfe. Vor einer Umsetzung den aktuellen Branch und die Erreichbarkeit der Funktion im Standardpfad prüfen.

- Nicht gefunden bedeutet, dass die vollständige Funktion im geprüften Code nicht belegt ist. Einzelne Bausteine können existieren.
- Ausbau bezeichnet einen konkreten Ergänzungsvorschlag zu vorhandenen Ansätzen. Umfang und Priorität sind noch offen.
- Prüfen trennt offene Nachweise von Produktlücken. Vorhanden bezieht sich auf den jeweiligen Kern im Code.
- Option bezeichnet freiwillige externe Integrationen. Fremdkontext bezeichnet Punkte ohne direkte LH2GPX-Anforderung.
- Überschneidungen wie 070/588 und 159/554 bleiben zur Rückverfolgung erhalten. Die Zahlen zählen Referenzen, keine unabhängigen Entwicklungsaufträge.

## Empfohlene Reihenfolge

1. Bestehende Nutzer schützen. Großimport und Kartenbudget gemäß REVIEW_2026-12-14.md prüfen. Update über bestehende Installation mit erhaltenen Tracks, Favoriten, Bookmarks und Einstellungen testen. Keine Anhebung des iOS-17-Ziels allein wegen der Vorlage.
2. Persönliche Orte und Privatzonen gemeinsam modellieren. Rohdaten unangetastet lassen. Exportkopien und Freigabevorschau mit identischen Maskierungsregeln prüfen.
3. GPS-Qualität und Aufenthalte mit Referenzfahrten absichern. Unbekannte Zeiten getrennt zählen. Danach Journal, Zeitmaschine und Rückblicke auf diesen Daten aufbauen.
4. KI erst auf geprüfte Abfragen setzen. Kernfunktionen ohne KI, persönliches Serverkonto und zusätzliche Berechtigungen erhalten. Vor Auslieferung Datenschutzhinweise und tatsächliche Datenflüsse abgleichen.

Nicht gefunden 283 · Ausbau 113 · Prüfen 68 · Vorhanden 66 · Option 11 · Fremdkontext 109


## Top 30 der Vorlage

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 186 | Zuhause | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 185 | Ort auf Karte anlegen | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 192 | Radien | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 193 | Eigene Ortspriorität | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 117 | Persönliche Kalibrierung | Nicht gefunden | Aufnahmeprofile existieren. Eigene Kalibrierung anhand bestätigter Ruhephasen mit Rücksetzen ergänzen. |
| 381 | Tagesüberblick | Nicht gefunden | Kennzahlen und Filtergründe lokal berechnen. Optional mit Foundation Models formulieren. Quellen und deterministische Alternative anzeigen. |
| 382 | Wochenrückblick | Nicht gefunden | Kennzahlen und Filtergründe lokal berechnen. Optional mit Foundation Models formulieren. Quellen und deterministische Alternative anzeigen. |
| 383 | Filter erklären | Nicht gefunden | Kennzahlen und Filtergründe lokal berechnen. Optional mit Foundation Models formulieren. Quellen und deterministische Alternative anzeigen. |
| 387 | Telemetrie erklären | Fremdkontext | Betrifft den externen Serverbetrieb. Für LH2GPX wäre eine lokale Erklärung von Import- und Uploadfehlern eine eigene Anforderung. |
| 388 | API-Diagnose | Fremdkontext | Betrifft den externen Serverbetrieb. Für LH2GPX wäre eine lokale Erklärung von Import- und Uploadfehlern eine eigene Anforderung. |
| 137 | Kamerafolge | Vorhanden | AppLiveTrackingView enthält isFollowingLocation und Current Speed. Keine Neuentwicklung einplanen. |
| 140 | Tempo | Vorhanden | AppLiveTrackingView enthält isFollowingLocation und Current Speed. Keine Neuentwicklung einplanen. |
| 143 | Bewegungszustand | Nicht gefunden | Signal- und Aufnahmestatus sind vorhanden. Bewegungsart, Dauer seit Ankunft und Ortsbezug aus bestätigten Aufenthalten ableiten. |
| 144 | Aktuelle Verweildauer | Nicht gefunden | Signal- und Aufnahmestatus sind vorhanden. Bewegungsart, Dauer seit Ankunft und Ortsbezug aus bestätigten Aufenthalten ableiten. |
| 166 | Animation | Nicht gefunden | Zeitindex pro Fahrt aufbauen. Player und Schieberegler synchronisieren. Bei Zeitlücken nicht interpolieren. |
| 167 | Zeitregler | Nicht gefunden | Zeitindex pro Fahrt aufbauen. Player und Schieberegler synchronisieren. Bei Zeitlücken nicht interpolieren. |
| 053 | Heatmap | Vorhanden | HeatmapView, HeatmapGridBuilder und HeatmapLOD vorhanden. Kalender-Heatmap separat unter 307. |
| 050 | Tempofarben | Ausbau | Temposegmente sind in Live und Übersicht vorhanden. Halo und Segmente pro Frame begrenzen. Tageskarte auf identische Farblogik prüfen. |
| 047 | Punktinspektor | Ausbau | Punkt-Layer im optionalen Store vorhanden. Einheitlichen Inspektor mit Zeit, Koordinate, Quelle und Genauigkeit für alle Pfade ergänzen. |
| 122 | Straßenanpassung | Nicht gefunden | AppDayMapView.displayCoords liefert vereinfachte Punkte. Echte Zuordnung zu Straßensegmenten fehlt. Originalspur erhalten. |
| 207 | Besuchshistorie | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 287 | Zeit zu Hause | Nicht gefunden | Bestätigte Heimintervalle auswerten. Zeit ohne Messabdeckung separat führen, statt sie als außer Haus zu zählen. |
| 288 | Zeit außer Haus | Nicht gefunden | Bestätigte Heimintervalle auswerten. Zeit ohne Messabdeckung separat führen, statt sie als außer Haus zu zählen. |
| 238 | Verkehrsmittel | Ausbau | Importierte activityType-Werte werden ausgewertet. Für eigene Aufnahmen fehlt der Nachweis einer gleichwertigen Klassifikation. |
| 307 | Kalender-Heatmap | Nicht gefunden | Tage nach Aktivität einfärben, Tage ohne Messung kennzeichnen und zum Tagesdetail springen. Räumliche Heatmap bereits vorhanden. |
| 517 | Servermessung | Fremdkontext | Betrifft den externen Serverbetrieb. Für LH2GPX wäre eine lokale Erklärung von Import- und Uploadfehlern eine eigene Anforderung. |
| 541 | Homescreen | Vorhanden | LH2GPXHomeWidget ist in drei Größen vorhanden. Zusätzliche Kennzahlen siehe 543–545. |
| 159 | Fahrt-Live-Activity | Prüfen | TrackingLiveActivityWidget und ActivityManager vorhanden. Realen Aufnahmezyklus auf Sperrbildschirm und Dynamic Island prüfen. |
| 561 | Face ID | Nicht gefunden | Keine LAContext-Integration gefunden. Optionaler App-Schutz mit Gerätecode-Fallback. Laufende Aufnahme beim Sperren testen. |
| 403 | Markdown-Entwurf | Nicht gefunden | Markdown aus bestätigter Tagesbilanz erzeugen. Vorschau, Zielordner und Schutz vor doppelten Einträgen vorsehen. |

## Lücken und Ausbau nach Bereich

### Basis · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 011 | Autoload | Ausbau | AppContentLoader und ImportBookmarkStore – Wiederherstellung vorhanden. Große Rohimporte werden bewusst übersprungen. Wiederaufnahme anbieten. |
| 017 | Karte/Verlauf/Orte/Statistik | Ausbau | AppExportModels.Visit liefert Zeiten und optionale placeID. Besuchsverlauf mit stabiler Ortsidentität und eigener Ansicht ergänzen. |
| 020 | Veraltete Aufgaben abbrechen | Ausbau | GenerationGate, ImportValidationSummary und LocalTimelineImportCancellation vorhanden. Bei Abbruch und Teilfehlern je Quelle Umfang ausweisen. |
| 022 | Teilfehlermeldungen | Ausbau | GenerationGate, ImportValidationSummary und LocalTimelineImportCancellation vorhanden. Bei Abbruch und Teilfehlern je Quelle Umfang ausweisen. |

### Karte · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 035 | Reines Satellitenbild | Nicht gefunden | AppMapStyleResolver bietet Standard, Hybrid und gedämpfte Darstellung. Eigener Modus ohne Labels fehlt. |
| 036 | 3D | Ausbau | Realistisches Gelände vorhanden. Kameraneigung und Rückkehr zur Draufsicht konsistent anbieten. |
| 043 | Bereinigte Spur | Ausbau | AppDayMapView.displayCoords und PathFilter – Original und vereinfachte Spur. Filtergründe und echte Messwertdifferenzen ergänzen. |
| 045 | Ruhezonen | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 046 | GPS-Punkte | Ausbau | LocalTimelineMapPointLayerProvider und Tageskarte prüfen. Punkt- und Fahrtinspektion mit Zeit, Koordinaten und Genauigkeit im Standardpfad zugänglich machen. Store standardmäßig aus. |
| 047 | Punktinspektor | Ausbau | Punkt-Layer im optionalen Store vorhanden. Einheitlichen Inspektor mit Zeit, Koordinate, Quelle und Genauigkeit für alle Pfade ergänzen. |
| 048 | Koordinaten je Punkt | Ausbau | LocalTimelineMapPointLayerProvider und Tageskarte prüfen. Punkt- und Fahrtinspektion mit Zeit, Koordinaten und Genauigkeit im Standardpfad zugänglich machen. Store standardmäßig aus. |
| 049 | Richtungspfeile | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 050 | Tempofarben | Ausbau | Temposegmente sind in Live und Übersicht vorhanden. Halo und Segmente pro Frame begrenzen. Tageskarte auf identische Farblogik prüfen. |
| 051 | Zeitverlauf | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 052 | Tagesfarben | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 054 | Lücken trennen | Ausbau | LiveTrackRecorder.maximumGapSeconds und RouteQualitySummaryTests decken Teilfälle ab. Zeitlücken und räumliche Abstände separat testen und anzeigen. |
| 055 | Unsicherheit stricheln | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 056 | Eigene Ortsmarker | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 057 | Fotomarker | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 058 | Privatzonen | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 059 | Kamera speichern | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 060 | Fahrt wählen | Ausbau | LocalTimelineMapPointLayerProvider und Tageskarte prüfen. Punkt- und Fahrtinspektion mit Zeit, Koordinaten und Genauigkeit im Standardpfad zugänglich machen. Store standardmäßig aus. |
| 062 | Zoomabhängige Details | Ausbau | AppOverviewTracksMapView begrenzt Routen. Auch Halo und jedes Temposegment budgetieren. Originalwerte für Statistiken erhalten. |
| 063 | Datenreduktion | Ausbau | AppOverviewTracksMapView begrenzt Routen. Auch Halo und jedes Temposegment budgetieren. Originalwerte für Statistiken erhalten. |
| 065 | Offline-Basiskarte | Nicht gefunden | Offline-Grundkarte mit lizenzierter Quelle und Speicherverwaltung. Lokale Tracks allein liefern keine Hintergrundkarte. |
| 070 | Kartenbild | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |

### Zeit · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 072 | Heute | Ausbau | HistoryDateRangeFilter bietet rollierendes Fenster, dieses Jahr und freie Datumsgrenzen. Eigene Schnellwahl und Uhrzeitpräzision ergänzen. |
| 073 | Gestern | Ausbau | HistoryDateRangeFilter bietet rollierendes Fenster, dieses Jahr und freie Datumsgrenzen. Eigene Schnellwahl und Uhrzeitpräzision ergänzen. |
| 077 | 180 Tage | Ausbau | HistoryDateRangeFilter bietet rollierendes Fenster, dieses Jahr und freie Datumsgrenzen. Eigene Schnellwahl und Uhrzeitpräzision ergänzen. |
| 078 | Rollierendes Jahr | Ausbau | HistoryDateRangeFilter bietet rollierendes Fenster, dieses Jahr und freie Datumsgrenzen. Eigene Schnellwahl und Uhrzeitpräzision ergänzen. |
| 080 | Uhrzeitbereich | Ausbau | HistoryDateRangeFilter bietet rollierendes Fenster, dieses Jahr und freie Datumsgrenzen. Eigene Schnellwahl und Uhrzeitpräzision ergänzen. |
| 083 | Kalenderwoche | Ausbau | HistoryDateRangeFilter bietet rollierendes Fenster, dieses Jahr und freie Datumsgrenzen. Eigene Schnellwahl und Uhrzeitpräzision ergänzen. |
| 084 | Kalendermonat | Ausbau | HistoryDateRangeFilter bietet rollierendes Fenster, dieses Jahr und freie Datumsgrenzen. Eigene Schnellwahl und Uhrzeitpräzision ergänzen. |
| 085 | Kartenjahr | Ausbau | HistoryDateRangeFilter bietet rollierendes Fenster, dieses Jahr und freie Datumsgrenzen. Eigene Schnellwahl und Uhrzeitpräzision ergänzen. |
| 087 | Aktivitätskalender | Nicht gefunden | Datumsindex für Aktivitätsfarben, belegte Monate und Rücksprünge nach Zeit ergänzen. |
| 088 | Datenmonate markieren | Nicht gefunden | Datumsindex für Aktivitätsfarben, belegte Monate und Rücksprünge nach Zeit ergänzen. |
| 089 | Tagesvergleich | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 090 | Freier Zeitraumvergleich | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 091 | Heute vor einem Jahr | Nicht gefunden | Datumsindex für Aktivitätsfarben, belegte Monate und Rücksprünge nach Zeit ergänzen. |
| 092 | Uhrzeitsuche | Nicht gefunden | Datumsindex für Aktivitätsfarben, belegte Monate und Rücksprünge nach Zeit ergänzen. |
| 093 | Zeitumstellung | Ausbau | GoogleTimelineConverterTests enthält DST- und Mitternachtsfälle. Punktzeiten und Aufteilung mehrtägiger Aufenthalte zusätzlich testen. |

### GPS · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 097 | Sortierung | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 098 | Punkt-ID-Deduplizierung | Nicht gefunden | LiveTrackRecorder prüft Abstand und Zeitfolge. Explizite ID-Deduplizierung bzw. Tempoausreißer über alle Quellen nicht belegt. |
| 100 | Zeitvalidierung | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 101 | Temposprünge | Nicht gefunden | LiveTrackRecorder prüft Abstand und Zeitfolge. Explizite ID-Deduplizierung bzw. Tempoausreißer über alle Quellen nicht belegt. |
| 102 | 30-Minuten-Lücken | Ausbau | LiveTrackRecorder.maximumGapSeconds und RouteQualitySummaryTests decken Teilfälle ab. Zeitlücken und räumliche Abstände separat testen und anzeigen. |
| 103 | Drift | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 104 | Genauigkeitsradien | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 105 | Stillstand | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 106 | Punkte clustern | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 107 | Ruhezentrum | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 108 | Ausreißer | Ausbau | AppDayMapView.displayCoords und PathFilter – Original und vereinfachte Spur. Filtergründe und echte Messwertdifferenzen ergänzen. |
| 109 | Ruhezonen verbinden | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 110 | Kurze Abweichungen | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 111 | Bewegung bestätigen | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 112 | Kurze Rückfahrten erhalten | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 113 | Wendepunkte | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 114 | Gebäudedrift | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 115 | Bewegungsfilter | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 117 | Persönliche Kalibrierung | Nicht gefunden | Aufnahmeprofile existieren. Eigene Kalibrierung anhand bestätigter Ruhephasen mit Rücksetzen ergänzen. |
| 118 | Ruhephasen lernen | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 119 | Rohspurvergleich | Ausbau | AppDayMapView.displayCoords und PathFilter – Original und vereinfachte Spur. Filtergründe und echte Messwertdifferenzen ergänzen. |
| 120 | Prozentabweichung | Nicht gefunden | AppDayMapView: mapMatched wählt simplifiedCoordinates. Keine Straßenanpassung. Rohdistanz und bereinigte Distanz separat berechnen. |
| 122 | Straßenanpassung | Nicht gefunden | AppDayMapView.displayCoords liefert vereinfachte Punkte. Echte Zuordnung zu Straßensegmenten fehlt. Originalspur erhalten. |
| 125 | Quellen unterscheiden | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 126 | Tunnelsprünge | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |
| 127 | Methodenvergleich | Ausbau | AppDayMapView.displayCoords und PathFilter – Original und vereinfachte Spur. Filtergründe und echte Messwertdifferenzen ergänzen. |
| 130 | Teilergebnisse | Ausbau | GenerationGate, ImportValidationSummary und LocalTimelineImportCancellation vorhanden. Bei Abbruch und Teilfehlern je Quelle Umfang ausweisen. |

### Live · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 131 | Letzte Stunde | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 135 | Aktualitätsfarben | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 136 | Veraltungswarnung | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 141 | Richtung | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 143 | Bewegungszustand | Nicht gefunden | Signal- und Aufnahmestatus sind vorhanden. Bewegungsart, Dauer seit Ankunft und Ortsbezug aus bestätigten Aufenthalten ableiten. |
| 144 | Aktuelle Verweildauer | Nicht gefunden | Signal- und Aufnahmestatus sind vorhanden. Bewegungsart, Dauer seit Ankunft und Ortsbezug aus bestätigten Aufenthalten ableiten. |
| 145 | Persönlicher Ort | Nicht gefunden | Signal- und Aufnahmestatus sind vorhanden. Bewegungsart, Dauer seit Ankunft und Ortsbezug aus bestätigten Aufenthalten ableiten. |
| 146 | Akku | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 153 | 15 Minuten | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 154 | 3 Stunden | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 155 | 6 Stunden | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 156 | 12 Stunden | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 157 | 24 Stunden | Nicht gefunden | Live-Zeitfenster und zusätzliche Messwerte in AppLiveTrackingView. Unbekannte Werte ausweisen. |
| 162 | Autopause | Nicht gefunden | Ruhephasen und Bewegungswechsel aus Zeit, Radius und Genauigkeit ableiten. Kurze echte Wege erhalten. Personalisierung zurücksetzbar gestalten. |

### Wiedergabe · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 166 | Animation | Nicht gefunden | Zeitindex pro Fahrt aufbauen. Player und Schieberegler synchronisieren. Bei Zeitlücken nicht interpolieren. |
| 167 | Zeitregler | Nicht gefunden | Zeitindex pro Fahrt aufbauen. Player und Schieberegler synchronisieren. Bei Zeitlücken nicht interpolieren. |
| 168 | Start/Pause | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 169 | Spulen | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 170 | 1–500× | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 171 | Kamerafolge | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 172 | Stopps überspringen | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 173 | Nächster Stopp | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 174 | Vorherige Fahrt | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 175 | Historisches Tempo | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 176 | Historische Genauigkeit | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 177 | Historischer Akku | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 178 | Zukunft ausblenden | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 179 | Vergangenheit markieren | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 180 | Lücken | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 181 | Einzelfahrt | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 182 | Tag | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |
| 183 | Mehrtägig | Nicht gefunden | Zeitbasierter Player mit Lücken statt erfundener Zwischenwerte. Zeit, Genauigkeit und Akku nur aus vorhandenen Samples. |

### Orte · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 184 | Stopps erkennen | Ausbau | AppExportModels.Visit liefert Zeiten und optionale placeID. Besuchsverlauf mit stabiler Ortsidentität und eigener Ansicht ergänzen. |
| 185 | Ort auf Karte anlegen | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 186 | Zuhause | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 187 | Arbeit | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 188 | Lieblingsorte | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 189 | Ortsnamen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 190 | Kategorien | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 191 | Symbole/Farben | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 192 | Radien | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 193 | Eigene Ortspriorität | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 194 | Hausnummern bündeln | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 195 | Unsicherheit | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 196 | Geschäft/Gebäude | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 197 | Bestätigen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 198 | Ablehnen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 199 | Korrigieren | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 200 | Vereinen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 201 | Teilen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 202 | Besuchszahl | Ausbau | AppExportModels.Visit liefert Zeiten und optionale placeID. Besuchsverlauf mit stabiler Ortsidentität und eigener Ansicht ergänzen. |
| 203 | Verweildauer | Ausbau | AppExportModels.Visit liefert Zeiten und optionale placeID. Besuchsverlauf mit stabiler Ortsidentität und eigener Ansicht ergänzen. |
| 204 | Erstbesuch | Ausbau | AppExportModels.Visit liefert Zeiten und optionale placeID. Besuchsverlauf mit stabiler Ortsidentität und eigener Ansicht ergänzen. |
| 205 | Letzter Besuch | Ausbau | AppExportModels.Visit liefert Zeiten und optionale placeID. Besuchsverlauf mit stabiler Ortsidentität und eigener Ansicht ergänzen. |
| 206 | Neue Orte | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 207 | Besuchshistorie | Nicht gefunden | FavoriteEntry kennt Tage. Ortsprofil mit stabiler ID, Name, Radius und Priorität anlegen. Besuche per Zeitintervall verknüpfen. |
| 208 | Notizen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 209 | Sprachnotizen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 210 | Umkreissuche | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 211 | Besuche im Ausschnitt | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 212 | Eigene Gebiete | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 213 | Geofencing | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 214 | Ankunft/Abfahrt | Ausbau | AppExportModels.Visit liefert Zeiten und optionale placeID. Besuchsverlauf mit stabiler Ortsidentität und eigener Ansicht ergänzen. |
| 215 | Ortskombinationen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 216 | Wiederkehrende Wege | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 217 | Überschneidungen | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 218 | Lokale Ortsverwaltung | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |
| 220 | Privatbereiche | Nicht gefunden | FavoriteEntry speichert Tage. Eigene Ortsdaten, Radien, Korrekturen und Besuchsregeln lokal getrennt von Importen speichern. |

### Journal · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 221 | Tagesjournal | Ausbau | AppDayDetailView, AppDaySearch, AppExportModels – Tagesdaten und Typen vorhanden. Ereignisse durchsuchbar verbinden, mehrtägige Intervalle korrekt schneiden. |
| 222 | Chronologie | Ausbau | AppDayDetailView, AppDaySearch, AppExportModels – Tagesdaten und Typen vorhanden. Ereignisse durchsuchbar verbinden, mehrtägige Intervalle korrekt schneiden. |
| 230 | Stopps um Mitternacht | Ausbau | AppDayDetailView, AppDaySearch, AppExportModels – Tagesdaten und Typen vorhanden. Ereignisse durchsuchbar verbinden, mehrtägige Intervalle korrekt schneiden. |
| 231 | Fahrten um Mitternacht | Ausbau | AppDayDetailView, AppDaySearch, AppExportModels – Tagesdaten und Typen vorhanden. Ereignisse durchsuchbar verbinden, mehrtägige Intervalle korrekt schneiden. |
| 232 | Mehrtagesdauer | Ausbau | AppDayDetailView, AppDaySearch, AppExportModels – Tagesdaten und Typen vorhanden. Ereignisse durchsuchbar verbinden, mehrtägige Intervalle korrekt schneiden. |
| 236 | Kategorieübersetzung | Ausbau | AppDayDetailView, AppDaySearch, AppExportModels – Tagesdaten und Typen vorhanden. Ereignisse durchsuchbar verbinden, mehrtägige Intervalle korrekt schneiden. |
| 238 | Verkehrsmittel | Ausbau | Importierte activityType-Werte werden ausgewertet. Für eigene Aufnahmen fehlt der Nachweis einer gleichwertigen Klassifikation. |
| 239 | Auto | Nicht gefunden | Übernommene Aktivitätstypen sind keine eigene Klassifikation. Erkennung mit Konfidenz und manueller Korrektur ergänzen. |
| 240 | Rad | Nicht gefunden | Übernommene Aktivitätstypen sind keine eigene Klassifikation. Erkennung mit Konfidenz und manueller Korrektur ergänzen. |
| 241 | Fuß | Nicht gefunden | Übernommene Aktivitätstypen sind keine eigene Klassifikation. Erkennung mit Konfidenz und manueller Korrektur ergänzen. |
| 242 | Zug | Nicht gefunden | Übernommene Aktivitätstypen sind keine eigene Klassifikation. Erkennung mit Konfidenz und manueller Korrektur ergänzen. |
| 243 | Flug | Nicht gefunden | Übernommene Aktivitätstypen sind keine eigene Klassifikation. Erkennung mit Konfidenz und manueller Korrektur ergänzen. |
| 244 | Scheinbewegungen | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 246 | Journalsuche | Ausbau | AppDayDetailView, AppDaySearch, AppExportModels – Tagesdaten und Typen vorhanden. Ereignisse durchsuchbar verbinden, mehrtägige Intervalle korrekt schneiden. |
| 247 | Typfilter | Ausbau | AppDayDetailView, AppDaySearch, AppExportModels – Tagesdaten und Typen vorhanden. Ereignisse durchsuchbar verbinden, mehrtägige Intervalle korrekt schneiden. |
| 248 | Tagesberichte | Nicht gefunden | Rückblick aus belegten Tagesdaten, optional mit Notizen und ausgewählten Fotos. |
| 249 | Fotos | Nicht gefunden | Rückblick aus belegten Tagesdaten, optional mit Notizen und ausgewählten Fotos. |
| 250 | Erinnerungen | Nicht gefunden | Rückblick aus belegten Tagesdaten, optional mit Notizen und ausgewählten Fotos. |

### Statistik · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 257 | Wochenmittel | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 258 | Monatsmittel | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 259 | Vortag | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 260 | Vorwoche | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 261 | Vormonat | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 262 | Vorjahr | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 263 | Vorjahresmonat | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 264 | Identischer Vergleichszeitraum | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 265 | Jahreswahl | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 266 | Monatswahl | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 268 | Längste Fahrt | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 269 | Längste Reise | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 271 | Bereinigtes Spitzentempo | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 272 | Fahrzeit | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 273 | Bewegungszeit | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 274 | Geschätzte Ruhe | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 275 | Aufenthaltszeit | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 276 | Fahrtenzahl | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 277 | Ruhezonenanzahl | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 279 | Ortsnamenanzahl | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 281 | Heimatdistanz | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 282 | Radius | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 283 | Häufigste Routen | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 284 | Tageszeiten | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 286 | Saisons | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 287 | Zeit zu Hause | Nicht gefunden | Bestätigte Heimintervalle auswerten. Zeit ohne Messabdeckung separat führen, statt sie als außer Haus zu zählen. |
| 288 | Zeit außer Haus | Nicht gefunden | Bestätigte Heimintervalle auswerten. Zeit ohne Messabdeckung separat führen, statt sie als außer Haus zu zählen. |
| 289 | Abfahrtsmuster | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 290 | Rückkehrmuster | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 291 | Ziele | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 292 | Rekorde | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 293 | Länderzahl | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 294 | Städtezahl | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 295 | Städteliste | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 296 | Länderliste | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 297 | Regionen | Nicht gefunden | Ergänzende Kennzahlen mit eindeutigen Zeit-, Orts- und Aktivitätsdefinitionen. Lücken nicht als Ruhezeit zählen. |
| 298 | Monatsrückblick | Nicht gefunden | Rückblick aus belegten Tagesdaten, optional mit Notizen und ausgewählten Fotos. |
| 299 | Jahresrückblick | Nicht gefunden | Rückblick aus belegten Tagesdaten, optional mit Notizen und ausgewählten Fotos. |

### Diagramme · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 303 | Interaktive Balken | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 304 | GPS-Stunden | Nicht gefunden | AppInsightsContentView um Zeitreihen und Verteilungen erweitern. Messabdeckung je Diagramm angeben. |
| 305 | Trendlinien | Nicht gefunden | AppInsightsContentView um Zeitreihen und Verteilungen erweitern. Messabdeckung je Diagramm angeben. |
| 306 | Donut | Nicht gefunden | AppInsightsContentView um Zeitreihen und Verteilungen erweitern. Messabdeckung je Diagramm angeben. |
| 307 | Kalender-Heatmap | Nicht gefunden | Tage nach Aktivität einfärben, Tage ohne Messung kennzeichnen und zum Tagesdetail springen. Räumliche Heatmap bereits vorhanden. |
| 309 | 24-Stunden-Bewegung | Nicht gefunden | AppInsightsContentView um Zeitreihen und Verteilungen erweitern. Messabdeckung je Diagramm angeben. |
| 310 | Mehrjahrestrend | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 311 | Jahresüberlagerung | Ausbau | InsightsPeriodComparisonPresentation vergleicht den direkt vorausgehenden Zeitraum. Frei wählbaren zweiten Zeitraum und Kalendervergleiche ergänzen. |
| 312 | Rekordkarten | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 313 | Kartensprung | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 314 | Tempodiagramm | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 316 | Genauigkeitsverlauf | Nicht gefunden | AppInsightsContentView um Zeitreihen und Verteilungen erweitern. Messabdeckung je Diagramm angeben. |
| 317 | Akkuverlauf | Nicht gefunden | AppInsightsContentView um Zeitreihen und Verteilungen erweitern. Messabdeckung je Diagramm angeben. |
| 318 | Ortszeiten | Nicht gefunden | AppInsightsContentView um Zeitreihen und Verteilungen erweitern. Messabdeckung je Diagramm angeben. |
| 319 | Verkehrsmittelzeiten | Ausbau | ExportInsights und InsightsDrilldown bieten Aggregationen und Detailnavigation. Fahrten von Aktivitäten trennen, Diagrammauswahl mit Karte verbinden. |
| 320 | Visueller Jahresbericht | Nicht gefunden | Rückblick aus belegten Tagesdaten, optional mit Notizen und ausgewählten Fotos. |

### Qualität · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 321 | Übersicht | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 322 | Punkte gesamt | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 323 | Gültige Punkte | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 324 | Ungültige Punkte | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 325 | Gefilterte Punkte | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 326 | Erste Messung | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 327 | Letzte Messung | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 328 | Messalter | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 329 | Letzte Genauigkeit | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 330 | Median | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 331 | P95 | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 332 | Radius ≤10 m | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 333 | Typischer Abstand | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 334 | Maximalabstand | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 335 | Lückenzahl | Ausbau | LiveTrackRecorder.maximumGapSeconds und RouteQualitySummaryTests decken Teilfälle ab. Zeitlücken und räumliche Abstände separat testen und anzeigen. |
| 336 | Temposprünge | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 337 | Stundenverteilung | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 338 | Geozuordnung Anzahl | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 339 | Geozuordnung Anteil | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 340 | Fehlende Ortsinfos | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 341 | Dichtevergleich | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 342 | Quellenvergleich | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 343 | Qualitätsbericht | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 344 | Fehlpunktewarnung | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 345 | Anomalien | Ausbau | RouteQualitySummary liefert Punktzahl und räumliche Abstände, LiveStatusResolver Signalqualität. Quellenbezogene Qualitätsbilanz ergänzen. |
| 346 | Lücke auf Karte | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |
| 347 | Stopp/Fahrt-Abgleich | Nicht gefunden | Qualitätsbericht mit Perzentilen, Zeitlücken und Kartensprung. Fehlende Genauigkeit separat zählen. |

### Reisen · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 348 | Übersicht | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 349 | Reiseerkennung | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 350 | Vorschläge | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 351 | Mehrtagesgruppen | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 352 | Tagebuch | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 353 | Reiseeditor | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 354 | Vergleich | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 355 | Album | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 356 | Kartenbericht | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 357 | Fotobericht | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 358 | Flüge | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 359 | Weltkarte | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 360 | Länder einfärben | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 361 | Entdeckerkarte | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 362 | Fog of War | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 363 | Scratch Map | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 364 | Gebiete freilegen | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 365 | Unbekannte Gebiete | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 366 | Ausflugsziele | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 367 | Neue Gebiete je Monat | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 368 | Fortschritt | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 369 | Tageserinnerungen | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |
| 370 | Reiseerinnerungen | Nicht gefunden | Eigenes Reiseobjekt mit Tagesverweisen, manueller Bestätigung und optionaler Entdeckeransicht. |

### Medien · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 371 | Streckenfotos | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |
| 372 | Ortsgalerie | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |
| 374 | Apple Fotos | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |
| 375 | Zeitzuordnung | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |
| 376 | Abschnittsfotos | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |
| 377 | Ortsprofilfotos | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |
| 378 | Sprachnotizen | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |
| 379 | Medienerinnerungen | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |
| 380 | Bildtexte bestätigen | Nicht gefunden | Fotoauswahl und Sprachmedien mit Zeit-/Ortszuordnung. Nur freigegebene Medien verwenden. |

### KI · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 381 | Tagesüberblick | Nicht gefunden | Kennzahlen und Filtergründe lokal berechnen. Optional mit Foundation Models formulieren. Quellen und deterministische Alternative anzeigen. |
| 382 | Wochenrückblick | Nicht gefunden | Kennzahlen und Filtergründe lokal berechnen. Optional mit Foundation Models formulieren. Quellen und deterministische Alternative anzeigen. |
| 383 | Filter erklären | Nicht gefunden | Kennzahlen und Filtergründe lokal berechnen. Optional mit Foundation Models formulieren. Quellen und deterministische Alternative anzeigen. |
| 384 | Lücken erklären | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 385 | Ortsunsicherheit | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 386 | Statistik erklären | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 389 | Letzter Besuch | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 390 | Kurzfahrten | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 391 | Uhrzeitabfrage | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 392 | Fahrthäufigkeit | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 393 | Zeiträume | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 394 | Neue Orte | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 395 | Wiederkehrende Wege | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 396 | Auffälligkeiten | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 398 | Wochenänderung | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 399 | Siri-Kalendertag | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 400 | Kurzbefehl Wochenbericht | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 401 | Reisediktat | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 402 | Gesprochener Ortsname | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 403 | Markdown-Entwurf | Nicht gefunden | Markdown aus bestätigter Tagesbilanz erzeugen. Vorschau, Zielordner und Schutz vor doppelten Einträgen vorsehen. |
| 404 | Anonymisierter Text | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 406 | Fehlerbericht | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 408 | Diagramm-Intent | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 409 | Fotoreisebericht | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 410 | GPS-Kalibrierung | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 411 | Mehrsprachiger Rückblick | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 413 | Foundation Models | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 414 | Diktatzusammenfassung | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 415 | Verfügbarkeit | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 416 | Generable | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 418 | Lokale Statistiken | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 419 | Historienwerkzeuge | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 420 | Quellen | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 421 | Kartensprung | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 422 | Diagrammsprung | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 423 | Zahlen validieren | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 424 | Kontextlimit | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 426 | Datenschutzprüfung | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 428 | Fremdtexte isolieren | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 429 | Sitzungen | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 430 | Referenzfragen | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |

### Integrationen · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 432 | Sprachabfrage | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 433 | Interaktive KI-Karte | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 436 | Geodiktat | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 437 | Sprachtagebuch | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 438 | Sprachkarte | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 439 | Ortsaufgaben | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 440 | Strecken teilen | Ausbau | ExportSelectionContent, AppExportView und ExportPreviewMapView vorhanden. Pro Fahrt Vorschau, Ziel und Freigabe prüfen. |
| 441 | Berichte teilen | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 443 | Reise-ZIP | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 444 | Vorschau | Ausbau | ExportSelectionContent, AppExportView und ExportPreviewMapView vorhanden. Pro Fahrt Vorschau, Ziel und Freigabe prüfen. |
| 445 | Privatbereiche entfernen | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 460 | Sonntagsbericht | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 461 | Monatsbericht | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 462 | Lückenalarm | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 463 | Städte ergänzen | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 464 | Reisebericht | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 465 | Tagesbilanz | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 466 | Qualitätscheck | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 467 | Jahresarchiv | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 469 | Regelmäßiger Export | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 470 | Automationsschalter | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 471 | Tagesnotiz | Nicht gefunden | Markdown aus bestätigter Tagesbilanz erzeugen. Vorschau, Zielordner und Schutz vor doppelten Einträgen vorsehen. |
| 472 | Tagesverknüpfung | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 473 | Wochenbericht | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 474 | Monatsbericht | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 475 | Jahresbericht | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 476 | Reise-Markdown | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 477 | Ortsnotiz | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 478 | Besuchsverlauf | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 479 | Notizen nachtragen | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 480 | Fotoerinnerung | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 481 | Zusammenfassung ohne Rohdaten | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |

### iOS · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 542 | Sperrbildschirm | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 543 | Tagesstrecke | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 544 | Standortalter | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 545 | GPS-Qualität | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 547 | Siri-Ortsfragen | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 548 | Siri-Bericht | Nicht gefunden | Keine FoundationModels-Integration gefunden. Lokale Abfragen berechnen Fakten, Modell formuliert mit Quellen. Verfügbarkeit und Datenschutz testen. |
| 549 | Kurzbefehle | Ausbau | LH2GPXAppIntents öffnet App, Import und Einstellungen. Parametrisierte Abfragen und Aktionen ergänzen. |
| 550 | Abfrage-Intents | Ausbau | LH2GPXAppIntents öffnet App, Import und Einstellungen. Parametrisierte Abfragen und Aktionen ergänzen. |
| 551 | Aktionstaste | Ausbau | LH2GPXAppIntents öffnet App, Import und Einstellungen. Parametrisierte Abfragen und Aktionen ergänzen. |
| 552 | Kontrollzentrum | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 553 | Spotlight | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 556 | Benachrichtigungen | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 557 | Tracking-Warnung | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 558 | Watch-App | Nicht gefunden | Widget bietet letzte Aufnahme, Woche und Monat. Weitere Oberflächen separat und datensparsam ergänzen. |
| 559 | Automationen | Ausbau | LH2GPXAppIntents öffnet App, Import und Einstellungen. Parametrisierte Abfragen und Aktionen ergänzen. |

### Datenschutz · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 561 | Face ID | Nicht gefunden | Keine LAContext-Integration gefunden. Optionaler App-Schutz mit Gerätecode-Fallback. Laufende Aufnahme beim Sperren testen. |
| 562 | Privatmodus | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 563 | App-Umschalter | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 564 | Bildschirmfreigabe | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 565 | Ortsnamen verbergen | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 566 | Koordinaten maskieren | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 567 | Privatzonen | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 568 | Exportmaskierung | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 569 | Start/Ende maskieren | Nicht gefunden | LocalAuthentication, Szenenschutz und Exportkopie mit Privatzonen. Auch Metadaten, Vorschau und Endpunkte prüfen. |
| 573 | Geräte-Key | Ausbau | KeychainHelper verwendet AfterFirstUnlock. Bei gewünschter Gerätebindung ThisDeviceOnly inklusive Migration und Wiederherstellung prüfen. |
| 578 | Lokale KI | Nicht gefunden | Bei KI-Einführung nur notwendige lokale Aggregate übergeben. |
| 579 | KI-Minimierung | Nicht gefunden | Bei KI-Einführung nur notwendige lokale Aggregate übergeben. |
| 580 | Externe Freigabe bestätigen | Ausbau | ExportSelectionContent, AppExportView und ExportPreviewMapView vorhanden. Pro Fahrt Vorschau, Ziel und Freigabe prüfen. |
| 582 | Export/Teilen trennen | Ausbau | ExportSelectionContent, AppExportView und ExportPreviewMapView vorhanden. Pro Fahrt Vorschau, Ziel und Freigabe prüfen. |

### Export · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 585 | Tages-PDF | Nicht gefunden | ExportFormat enthält GPX, KMZ, KML, GeoJSON und CSV. KMZ ersetzt kein frei zusammengestelltes Archiv. |
| 586 | Reise-PDF | Nicht gefunden | ExportFormat enthält GPX, KMZ, KML, GeoJSON und CSV. KMZ ersetzt kein frei zusammengestelltes Archiv. |
| 587 | Jahres-PDF | Nicht gefunden | ExportFormat enthält GPX, KMZ, KML, GeoJSON und CSV. KMZ ersetzt kein frei zusammengestelltes Archiv. |
| 588 | Kartenbild | Nicht gefunden | Eigene Darstellung in Kartenebenen ergänzen. Für Bildexport ist ChartShareHelper allein unzureichend. |
| 589 | Einzelfahrten | Ausbau | ExportSelectionContent, AppExportView und ExportPreviewMapView vorhanden. Pro Fahrt Vorschau, Ziel und Freigabe prüfen. |
| 591 | Markdown | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 592 | ZIP | Nicht gefunden | ExportFormat enthält GPX, KMZ, KML, GeoJSON und CSV. KMZ ersetzt kein frei zusammengestelltes Archiv. |
| 593 | Automatisierung | Nicht gefunden | Native Intents, Dateien und Markdown als freiwillige Ausgabe. Automationen einzeln aktivieren, keine privaten Server voraussetzen. |
| 594 | Verschlüsseltes Archiv | Nicht gefunden | ExportFormat enthält GPX, KMZ, KML, GeoJSON und CSV. KMZ ersetzt kein frei zusammengestelltes Archiv. |
| 595 | Offline-Archiv | Ausbau | RecordedTrackStore und LocalTimelineStore liefern Bausteine. Versionierte Sicherung und Wiederherstellung mit Integritätsprüfung ergänzen. |
| 596 | Druckbericht | Nicht gefunden | ExportFormat enthält GPX, KMZ, KML, GeoJSON und CSV. KMZ ersetzt kein frei zusammengestelltes Archiv. |

### Technik · Lücken und Ausbau nach Bereich

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 621 | Großdaten | Ausbau | AppContentLoader.swift 483–600 sammelt entpackte JSONs im Fallback. Seriell begrenzen. Original-ZIP und JSON auf iPhone separat testen. |
| 622 | 500.000 Punkte | Nicht gefunden | 50.000 Punkte im Distanztest belegt. Für 500.000 Punkte zusätzlich Vollständigkeit, Peak-Speicher, Abbruch und Zeit bis zur ersten Karte messen. |
| 623 | Reduzierte Karte | Ausbau | AppOverviewTracksMapView begrenzt Routen. Auch Halo und jedes Temposegment budgetieren. Originalwerte für Statistiken erhalten. |
| 624 | Timeline-Teilladung | Ausbau | AppContentLoader und StoreBackedMapDataProvider – Streaming und Fortschritt vorhanden. ZIP-Fallback seriell begrenzen, Originalfall auf iPhone testen. |
| 625 | Duplikate | Ausbau | LiveTrackRecorder prüft Zeitfolge, Genauigkeit und Abstand. PathFilter prüft Sprünge. Import und Aufnahme getrennt mit identischen Referenzfällen prüfen. |
| 628 | Viewport-Abruf | Ausbau | AppContentLoader und StoreBackedMapDataProvider – Streaming und Fortschritt vorhanden. ZIP-Fallback seriell begrenzen, Originalfall auf iPhone testen. |
| 629 | Fortschritt | Ausbau | AppContentLoader und StoreBackedMapDataProvider – Streaming und Fortschritt vorhanden. ZIP-Fallback seriell begrenzen, Originalfall auf iPhone testen. |
| 630 | Historie nachladen | Ausbau | AppContentLoader und StoreBackedMapDataProvider – Streaming und Fortschritt vorhanden. ZIP-Fallback seriell begrenzen, Originalfall auf iPhone testen. |
| 632 | Speicher | Ausbau | AppContentLoader.swift 483–600 sammelt entpackte JSONs im Fallback. Seriell begrenzen. Original-ZIP und JSON auf iPhone separat testen. |
| 637 | Drifttest | Nicht gefunden | Reproduzierbare Tests mit Sollwerten ergänzen. Vorhandene kleinere oder verwandte Tests separat weiterverwenden. |
| 638 | Kurzfahrttest | Nicht gefunden | Reproduzierbare Tests mit Sollwerten ergänzen. Vorhandene kleinere oder verwandte Tests separat weiterverwenden. |
| 639 | Zeitumstellungstest | Ausbau | GoogleTimelineConverterTests enthält DST- und Mitternachtsfälle. Punktzeiten und Aufteilung mehrtägiger Aufenthalte zusätzlich testen. |
| 640 | Lückentest | Ausbau | LiveTrackRecorder.maximumGapSeconds und RouteQualitySummaryTests decken Teilfälle ab. Zeitlücken und räumliche Abstände separat testen und anzeigen. |
| 642 | Mitternachtstest | Ausbau | GoogleTimelineConverterTests enthält DST- und Mitternachtsfälle. Punktzeiten und Aufteilung mehrtägiger Aufenthalte zusätzlich testen. |
| 645 | Linux-Automatik | Ausbau | README beschreibt Linux-Tests im Swift-Container. Automatischen Lauf separat nachweisen. GitHub-Tests auf Nutzerwunsch deaktiviert lassen. |
| 649 | Geräte-/UI-Tests | Ausbau | README, wrapper/CI.xctestplan und UI-Tests vorhanden. GitHub-Tests bewusst deaktiviert. Linux-Lauf und Xcode-Cloud-Nachweise je Commit dokumentieren. |

## Weitere Referenzen

### Basis · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 001 | SwiftUI | Vorhanden | AppPreferences / LHGlassMaterial / AppDayMapView – native UI, Karten und gespeicherter Starttab. |
| 002 | iOS 27 | Prüfen | Wrapper-Ziel iOS 17.0. SDK 27 und Lauf auf iOS 27 getrennt testen. Mindestversion beibehalten, solange kompatibel. |
| 003 | Xcode 27 | Prüfen | Wrapper-Ziel iOS 17.0. SDK 27 und Lauf auf iOS 27 getrennt testen. Mindestversion beibehalten, solange kompatibel. |
| 004 | MapKit | Vorhanden | AppPreferences / LHGlassMaterial / AppDayMapView – native UI, Karten und gespeicherter Starttab. |
| 005 | Liquid Glass | Vorhanden | AppPreferences / LHGlassMaterial / AppDayMapView – native UI, Karten und gespeicherter Starttab. |
| 006 | Schaltwerk | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 007 | Dawarich-Key | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 008 | Keychain | Vorhanden | KeychainHelper und LiveLocationServerUploader – optionaler Bearer-Token im Authorization-Header. |
| 009 | Nur lesender Standortzugriff | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 010 | Dawarich-Login | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 012 | Pull-to-Refresh | Prüfen | Für lokale Dateien und Cloud getrennt prüfen, ob manuelles Neuladen sinnvoll und erreichbar ist. |
| 013 | Menü-Refresh | Prüfen | Für lokale Dateien und Cloud getrennt prüfen, ob manuelles Neuladen sinnvoll und erreichbar ist. |
| 014 | API-Key-Menü | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 015 | Signalweg | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 016 | U5-Aktionsleiste | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 018 | API-Seiten | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 019 | Über 10.000 Punkte | Vorhanden | PathDistanceCalculatorPerformanceTests mit 50.000 Punkten. Kein Beleg für unbegrenzte Last auf dem Gerät. |
| 021 | Parallele API-Abfragen | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 023 | Startansicht | Vorhanden | AppPreferences / LHGlassMaterial / AppDayMapView – native UI, Karten und gespeicherter Starttab. |
| 024 | Anzeigepräferenzen | Vorhanden | AppPreferences / LHGlassMaterial / AppDayMapView – native UI, Karten und gespeicherter Starttab. |
| 025 | KI-Dokumentation | Vorhanden | AGENTS.md und Übergabe in docs/REVIEW_2026-12-14.md sowie AI-Memory. |

### Karte · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 026 | Dunkle Karte | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 027 | Cyanroute | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 028 | Startmarker | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 029 | Letzter Standort | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |
| 030 | Vollbild | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 031 | Letzten Punkt zentrieren | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 032 | Gesamtroute einpassen | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 033 | Zoomen/Verschieben | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |
| 034 | Hybridkarte | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |
| 037 | Rotation | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 038 | Kompass | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 039 | Maßstab | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 040 | Ebenenmenü | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |
| 041 | Strecke schalten | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |
| 042 | Rohspur | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |
| 044 | Genauigkeitskreis | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |
| 053 | Heatmap | Vorhanden | HeatmapView, HeatmapGridBuilder und HeatmapLOD vorhanden. Kalender-Heatmap separat unter 307. |
| 061 | Marker entzerren | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 064 | Server-Vektorkacheln | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 066 | Kartenhöhe | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 067 | Glaswerkzeugleiste | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 068 | Vollbild mit Kennzahlen | Prüfen | AppDayMapView, AppOverviewTracksMapView und AppLiveTrackingView je Gerätegröße testen. MapKit-Standardverhalten und eigene Schalter unterscheiden. |
| 069 | Höhenprofil | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |

### Zeit · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 071 | Live | Vorhanden | AppLiveTrackingView, LiveStatusResolver und LiveLocationModels – Aufnahme, Folgefunktion, Messwerte und Hintergrundmodus. |
| 074 | 7 Tage | Vorhanden | HistoryDateRangeFilter und Tagesliste mit 7/30/90 Tagen, Einzeltag und Gesamtzeitraum. |
| 075 | 30 Tage | Vorhanden | HistoryDateRangeFilter und Tagesliste mit 7/30/90 Tagen, Einzeltag und Gesamtzeitraum. |
| 076 | 90 Tage | Vorhanden | HistoryDateRangeFilter und Tagesliste mit 7/30/90 Tagen, Einzeltag und Gesamtzeitraum. |
| 079 | Kalendertag | Vorhanden | HistoryDateRangeFilter und Tagesliste mit 7/30/90 Tagen, Einzeltag und Gesamtzeitraum. |
| 081 | Vortag | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 082 | Folgetag | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 086 | Gesamter Verlauf | Vorhanden | HistoryDateRangeFilter und Tagesliste mit 7/30/90 Tagen, Einzeltag und Gesamtzeitraum. |
| 094 | Zeitzonen | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 095 | Tageswechsel | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |

### GPS · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 096 | Großkreis | Vorhanden | PathDistanceCalculator, CoordinateValidation und AppPreferences – Entfernung, Koordinatenprüfung und Aufnahmeprofile. |
| 099 | Koordinatenvalidierung | Vorhanden | PathDistanceCalculator, CoordinateValidation und AppPreferences – Entfernung, Koordinatenprüfung und Aufnahmeprofile. |
| 116 | Filterstärke | Vorhanden | PathDistanceCalculator, CoordinateValidation und AppPreferences – Entfernung, Koordinatenprüfung und Aufnahmeprofile. |
| 121 | Serverdistanz | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 123 | Valhalla | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 124 | OSRM | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 128 | Serveroriginale erhalten | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 129 | API-Vollständigkeit | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |

### Live · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 132 | 30-s-Serverabfrage | Fremdkontext | Server-Polling ist kein lokales Aufnahmeintervall. RecordingIntervalPreference ist bereits konfigurierbar. |
| 133 | Nur Vordergrundabfrage | Fremdkontext | Server-Polling ist kein lokales Aufnahmeintervall. RecordingIntervalPreference ist bereits konfigurierbar. |
| 134 | Messalter | Prüfen | Messalter, Kamera, Energie und Upload nach Flugmodus, Neustart und Netzwechsel am Gerät prüfen. |
| 137 | Kamerafolge | Vorhanden | AppLiveTrackingView enthält isFollowingLocation und Current Speed. Keine Neuentwicklung einplanen. |
| 138 | Markeranimation | Prüfen | Messalter, Kamera, Energie und Upload nach Flugmodus, Neustart und Netzwechsel am Gerät prüfen. |
| 139 | Autozoom | Prüfen | Messalter, Kamera, Energie und Upload nach Flugmodus, Neustart und Netzwechsel am Gerät prüfen. |
| 140 | Tempo | Vorhanden | AppLiveTrackingView enthält isFollowingLocation und Current Speed. Keine Neuentwicklung einplanen. |
| 142 | Höhe | Vorhanden | AppLiveTrackingView, LiveStatusResolver und LiveLocationModels – Aufnahme, Folgefunktion, Messwerte und Hintergrundmodus. |
| 147 | Signalqualität | Vorhanden | AppLiveTrackingView, LiveStatusResolver und LiveLocationModels – Aufnahme, Folgefunktion, Messwerte und Hintergrundmodus. |
| 148 | Aufnahmestatus | Vorhanden | AppLiveTrackingView, LiveStatusResolver und LiveLocationModels – Aufnahme, Folgefunktion, Messwerte und Hintergrundmodus. |
| 149 | Letzter Upload | Vorhanden | LiveLocationFeatureModel speichert lastSuccessfulUploadAt und die Anzahl übertragener Punkte. |
| 150 | 15-s-Abruf | Fremdkontext | Server-Polling ist kein lokales Aufnahmeintervall. RecordingIntervalPreference ist bereits konfigurierbar. |
| 151 | 60-s-Abruf | Fremdkontext | Server-Polling ist kein lokales Aufnahmeintervall. RecordingIntervalPreference ist bereits konfigurierbar. |
| 152 | 120-s-Abruf | Fremdkontext | Server-Polling ist kein lokales Aufnahmeintervall. RecordingIntervalPreference ist bereits konfigurierbar. |
| 158 | Live-Übersicht | Vorhanden | AppLiveTrackingView, LiveStatusResolver und LiveLocationModels – Aufnahme, Folgefunktion, Messwerte und Hintergrundmodus. |
| 159 | Fahrt-Live-Activity | Prüfen | TrackingLiveActivityWidget und ActivityManager vorhanden. Realen Aufnahmezyklus auf Sperrbildschirm und Dynamic Island prüfen. |
| 160 | Fahrt-Dynamic-Island | Prüfen | TrackingLiveActivityWidget und ActivityManager vorhanden. Realen Aufnahmezyklus auf Sperrbildschirm und Dynamic Island prüfen. |
| 161 | Energiebedarf | Prüfen | Messalter, Kamera, Energie und Upload nach Flugmodus, Neustart und Netzwechsel am Gerät prüfen. |
| 163 | Eigene Aufnahme | Vorhanden | AppLiveTrackingView, LiveStatusResolver und LiveLocationModels – Aufnahme, Folgefunktion, Messwerte und Hintergrundmodus. |
| 164 | Hintergrundaufnahme | Vorhanden | AppLiveTrackingView, LiveStatusResolver und LiveLocationModels – Aufnahme, Folgefunktion, Messwerte und Hintergrundmodus. |
| 165 | Offline und Nachsync | Prüfen | Messalter, Kamera, Energie und Upload nach Flugmodus, Neustart und Netzwechsel am Gerät prüfen. |

### Orte · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 219 | Dawarich-Ortssync | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |

### Journal · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 223 | Neueste zuerst | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 224 | Tageskarten klappen | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 225 | Stoppdetails | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 226 | Fahrtdetails | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 227 | Start/Ende | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 228 | Zeilendistanz | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 229 | Zeilendauer | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 233 | Ereigniskarte | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 234 | Deutsches Datum | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 235 | Deutsche Wochentage | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |
| 237 | Tagesbilanz | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 245 | Kurzzeitformat | Prüfen | Tagesnavigation, Darstellung und lokale Kalendergrenzen mit Reisefällen, Mitternacht und Sommerzeit prüfen. |

### Statistik · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 251 | Tagesstrecke | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 252 | Wochenstrecke | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 253 | Monatsstrecke | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 254 | Jahresstrecke | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 255 | Gesamtstrecke | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 256 | Tagesmittel | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 267 | Längster Tag | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 270 | Durchschnittstempo | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 278 | Journaltage | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 280 | Verkehrsmittelstatistik | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 285 | Aktive Wochentage | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 300 | Serien | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |

### Diagramme · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 301 | Swift Charts | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 302 | Monatsbalken | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 308 | Wochentage | Vorhanden | ExportInsights, AppInsightsContentView und InsightsStreakPresentation – Distanz, Tagesmittel, Aktivitätswerte, Balken und Serien je verfügbarer Quelle. |
| 315 | Höhendiagramm | Vorhanden | AppLiveTrackingView, AppMapStyleResolver, MapLayerMenu, HeatmapView und ElevationProfileView bieten entsprechende Grundlagen im UI. |

### Medien · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 373 | Immich | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |

### KI · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 387 | Telemetrie erklären | Fremdkontext | Betrifft den externen Serverbetrieb. Für LH2GPX wäre eine lokale Erklärung von Import- und Uploadfehlern eine eigene Anforderung. |
| 388 | API-Diagnose | Fremdkontext | Betrifft den externen Serverbetrieb. Für LH2GPX wäre eine lokale Erklärung von Import- und Uploadfehlern eine eigene Anforderung. |
| 397 | Langsame Serverzeiten | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 405 | Server/Hub-Vergleich | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 407 | Schaltwerk-Hilfe | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 412 | Private Cloud Compute | Option | Nur bei verfügbarer, dokumentierter Systemunterstützung bewerten. Kein allgemeiner eigener Cloud-Endpunkt. |
| 417 | Dawarich-Modul | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 425 | Fallback | Vorhanden | App-Kern funktioniert ohne KI. Keine automatische KI-Übertragung gefunden. Bei späterer Integration als Regression prüfen. |
| 427 | Keine automatische Übertragung | Vorhanden | App-Kern funktioniert ohne KI. Keine automatische KI-Übertragung gefunden. Bei späterer Integration als Regression prüfen. |

### Integrationen · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 431 | U4-Assistent | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 434 | Serverberichte | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 435 | U4-Hybrid | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 442 | Ablauflinks | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 446 | Dawarich-Status | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 447 | Hintergrundjobs | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 448 | Datenbank | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 449 | Redis | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 450 | Photon | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 451 | Geocoding-Dienst | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 452 | Offene Jobs | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 453 | Fehlerjobs | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 454 | Datenbankwachstum | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 455 | Letzte Verarbeitung | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 456 | Neue Punkte 24 h | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 457 | Dawarich-Version | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 458 | Dawarich-Updates | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 459 | Ressourcen/Latenz | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 468 | API-Diagnose | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |

### Telemetrie · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 482 | Dienste | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 483 | 24 h | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 484 | 6 h | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 485 | 1 h | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 486 | Latenz-Heatmap | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 487 | 48 Felder | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 488 | Historie | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 489 | Prüfungen | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 490 | Abdeckung | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 491 | Erfolg | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 492 | Eingeschränkt | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 493 | Fehler | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 494 | Gestoppt | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 495 | Unbekannt | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 496 | HTTP-Status | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 497 | Prüfzeit | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 498 | Latenz | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 499 | Minimum | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 500 | Maximum | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 501 | Mittel | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 502 | Median | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 503 | P95 | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 504 | Fehlende Messung | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 505 | Details | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 506 | Letzter API-Abruf | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 507 | Ladezeit | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 508 | Anfragen | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 509 | Fehlanfragen | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 510 | Punktseiten | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 511 | Journalfenster | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 512 | Statistikaufrufe | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 513 | Datenmenge | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 514 | Mittlere Dauer | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 515 | Langsamste Anfrage | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 516 | Hub-Trennung | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 517 | Servermessung | Fremdkontext | Betrifft den externen Serverbetrieb. Für LH2GPX wäre eine lokale Erklärung von Import- und Uploadfehlern eine eigene Anforderung. |
| 518 | App geschlossen | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 519 | 7 Tage | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 520 | 30 Tage | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 521 | 90 Tage | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 522 | 365 Tage | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 523 | Verfügbarkeit | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 524 | Ausfälle | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 525 | Ausfalldauer | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 526 | P90 | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 527 | P99 | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 528 | Trend | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 529 | Diensteranking | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 530 | CPU | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 531 | RAM | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 532 | Netz | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 533 | Laufzeiten | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 534 | Neustarts | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 535 | Versionen | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 536 | Updates | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 537 | Fehlerhistorie | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 538 | Betriebsbericht | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 539 | KI-Diagnose | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 540 | Netdata | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |

### iOS · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 541 | Homescreen | Vorhanden | LH2GPXHomeWidget ist in drei Größen vorhanden. Zusätzliche Kennzahlen siehe 543–545. |
| 546 | Siri öffnen | Vorhanden | LH2GPXHomeWidget für small/medium/large und OpenLH2GPXAppIntent vorhanden. |
| 554 | Live Activities | Prüfen | TrackingLiveActivityWidget und ActivityManager vorhanden. Realen Aufnahmezyklus auf Sperrbildschirm und Dynamic Island prüfen. |
| 555 | Dynamic Island | Prüfen | TrackingLiveActivityWidget und ActivityManager vorhanden. Realen Aufnahmezyklus auf Sperrbildschirm und Dynamic Island prüfen. |
| 560 | Widget-Datenschutz | Prüfen | Widget und Live Activity im gesperrten Zustand, Dateischutz aller Speicher und Logausgaben prüfen. |

### Datenschutz · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 570 | Cache-Verschlüsselung | Prüfen | Widget und Live Activity im gesperrten Zustand, Dateischutz aller Speicher und Logausgaben prüfen. |
| 571 | Nutzer-Key | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 572 | Nutzerwechsel | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 574 | Nur Header | Vorhanden | KeychainHelper und LiveLocationServerUploader – optionaler Bearer-Token im Authorization-Header. |
| 575 | Standortfreie Logs | Prüfen | Widget und Live Activity im gesperrten Zustand, Dateischutz aller Speicher und Logausgaben prüfen. |
| 576 | Keine Rohdatenpersistenz | Fremdkontext | Lokale Historie und eigene Aufzeichnung sind Produktfunktionen. Statt pauschalem Verbot Löschbarkeit und Aufbewahrungsoptionen prüfen. |
| 577 | Leseschlüssel | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 581 | Sperrbildschutz | Prüfen | Widget und Live Activity im gesperrten Zustand, Dateischutz aller Speicher und Logausgaben prüfen. |

### Export · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 583 | GPX | Vorhanden | ExportFormat und AppExportView unterstützen GPX, GeoJSON und Zeitraumfilter. |
| 584 | GeoJSON | Vorhanden | ExportFormat und AppExportView unterstützen GPX, GeoJSON und Zeitraumfilter. |
| 590 | Zeiträume | Vorhanden | ExportFormat und AppExportView unterstützen GPX, GeoJSON und Zeitraumfilter. |

### Bedienung · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 597 | Schaltwerk-Design | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 598 | Glasbuttons | Vorhanden | LHGlassMaterial, LHMapFloatingChrome und LGTabContainerView enthalten native Glasoberflächen. |
| 599 | Glasmenüs | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 600 | Gemeinsame Auswahl | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 601 | Adaptive Menüs | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 602 | Kartensteuerung | Vorhanden | LHGlassMaterial, LHMapFloatingChrome und LGTabContainerView enthalten native Glasoberflächen. |
| 603 | Tabbar-Minimierung | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 604 | Glasnavigation | Vorhanden | LHGlassMaterial, LHMapFloatingChrome und LGTabContainerView enthalten native Glasoberflächen. |
| 605 | Kontrast | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 606 | U5-Navigation | Fremdkontext | U5-spezifische Dienste, Nutzerrollen oder Gestaltung. LH2GPX arbeitet mit Dateien, eigener Aufzeichnung und optionalem Upload. |
| 607 | Kompakter Kopf | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 608 | Kopf reduzieren | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 609 | Zeitraumsteuerung | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 610 | Cyan-Kontrast | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 611 | Glasfarbe | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 612 | Dezente Ruhebereiche | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 613 | Telemetrie klappen | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 614 | Info-Menü | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 615 | Dynamic Type | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 616 | VoiceOver | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 617 | Transparenz reduzieren | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 618 | Querformat | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |
| 619 | Anzeigeoptionen | Vorhanden | AppPreferences / LHGlassMaterial / AppDayMapView – native UI, Karten und gespeicherter Starttab. |
| 620 | Deutsche Formate | Prüfen | Visuelle Prüfung mit großer Schrift, VoiceOver, reduzierter Transparenz und Querformat. Keine pauschale Neuentwicklung ableiten. |

### Technik · Weitere Referenzen

| Nr. | Funktion | Status | Befund oder Prüfauftrag |
|---|---|---|---|
| 626 | Servercache | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 627 | ETags | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 631 | Serveraggregate | Option | Optionaler externer Dienst mit eigener Einwilligung, Datenminimierung und Offline-Fallback. |
| 633 | GPS-Modul | Prüfen | Package.swift enthält Core und AppSupport. Fachliche Trennung anhand von Abhängigkeiten prüfen, keine zusätzlichen Targets allein für Katalogtreue. |
| 634 | Journalmodul | Prüfen | Package.swift enthält Core und AppSupport. Fachliche Trennung anhand von Abhängigkeiten prüfen, keine zusätzlichen Targets allein für Katalogtreue. |
| 635 | Analysemodul | Prüfen | Package.swift enthält Core und AppSupport. Fachliche Trennung anhand von Abhängigkeiten prüfen, keine zusätzlichen Targets allein für Katalogtreue. |
| 636 | Test >10.000 | Vorhanden | PathDistanceCalculatorPerformanceTests mit 50.000 Punkten. Kein Beleg für unbegrenzte Last auf dem Gerät. |
| 641 | API-Seitentest | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 643 | Telemetrietest | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 644 | API-Latenztest | Fremdkontext | Schaltwerk-, Server- oder API-Betrieb. Für LH2GPX genügen lokale Import-, Karten- und Upload-Diagnosen ohne Standortinhalte. |
| 646 | Simulatortests | Prüfen | Xcode-Cloud-Lauf, Archiv und TestFlight-Auslieferung am aktuellen Commit separat belegen. Keine Aussage über die veröffentlichte App. |
| 647 | Release-Build | Prüfen | Xcode-Cloud-Lauf, Archiv und TestFlight-Auslieferung am aktuellen Commit separat belegen. Keine Aussage über die veröffentlichte App. |
| 648 | TestFlight | Prüfen | Xcode-Cloud-Lauf, Archiv und TestFlight-Auslieferung am aktuellen Commit separat belegen. Keine Aussage über die veröffentlichte App. |
| 650 | KI-Übergabe | Vorhanden | AGENTS.md und Übergabe in docs/REVIEW_2026-12-14.md sowie AI-Memory. |
