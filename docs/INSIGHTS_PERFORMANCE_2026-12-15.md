# Insights: Performance und Interaktion (2026-12-15)

Entwicklungsbranch, Basis main 13719fd. Kein Release- oder TestFlight-Status.

## Änderungen

- Beide Insights-Router verwenden einen asynchronen Query-Host mit 80 ms Debounce,
  kooperativem Abbruch, exaktem Request-Key (Import-UUID, Filter, Zeitraum) und
  Cache für bis zu drei Ergebnisse. Kein Zugriff auf mutable Session-Caches
  im Worker. Bei neuen Filtern erscheint ein Ladezustand statt alter Kennzahlen.
- Gemeinsame Query für Tageszusammenfassungen und Insights; Monatsdistanz nutzt
  bereits berechnete Tageswerte. Reine Metadatenfilter übernehmen Day-Werte,
  statt Visit-/Activity-/Path-Arrays erneut zu kopieren.
- Abgeleitete Chartdaten und Ranglisten je Kennzahl werden außerhalb des
  UI-Threads berechnet; Karte erst nach Statistikmodell, lazy Inhaltsstacks.
- Tagesdiagramm bis 120 erfasste Tage, darüber Monatsaggregation ohne Sampling.
  Monatsliste initial zwölf Einträge, vollständig aufklappbar.
- Neue Kennzahlen: Routenpunkte (Geometrievertices), Tage mit Routen,
  Anteil aktiver Tage an erfassten Tagen. Interaktive Monatsdiagramme:
  kumulierte Distanz, aktive Tage und Routenpunkte; Auswahl per Chart/Picker,
  Monatsdetails, Zeitraumwechsel; Tagesdiagramm mit Auswahl und Drilldown.
- iPhone-Router wendet den gemeinsamen Zeitraum auch auf Insights an.
  Drilldowns in Tagesliste, Tageskarte und Export sind angeschlossen;
  Tageslisten-Drilldown kann zurückgesetzt werden.
- Insights beziehen sich ausschließlich auf importierte Daten, damit
  Zähler, Distanz, Karte und Aufschlüsselungen denselben Bestand auswerten.
  Separate Live-Aufzeichnungen verbleiben in Live/Tage.
- Vergleichszeitraum basiert auf denselben lokalen Datumsschlüsseln wie der
  Query-Filter; leere Tage werden nicht künstlich ergänzt.

## Validierung

Drei neue XCTest-Methoden: Monatsaggregation (inkl. Lücke/Schalttag),
Vergleichszeitraum und Query-Parität. Bestehender Periodentest auf lokale
Kalendertage angepasst. `git diff --check` erfolgreich.
SwiftPM-Volltest blockiert: kein Swift im Host-PATH, Podman meldet
`cannot re-exec process to join the existing user namespace`.
Keine Änderung an CI, Container-Konfiguration oder Main. Kein Apple-Build,
keine UI-/Hardware-Verifikation und keine gemessenen Beschleunigungswerte.

Vor Merge: SwiftPM-Volltest, Xcode-Build und Simulatorprüfung; auf iPhone
mit identischem großen Import vor/nach Änderung messen: Öffnen bis zur
ersten Anzeige, Charts bereit, Filterwechsel kalt/warm, Peak-RAM,
Main-Thread-Hänger und Scroll-Hitches. Filterwechsel, Importwechsel,
leere Bereiche, Zeitzonen, Drilldowns und Live-Abgrenzung prüfen.
