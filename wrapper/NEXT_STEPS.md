# NEXT_STEPS

Abgeleitet aus der ROADMAP. Nur die aktuell offenen, fachlich sinnvoll priorisierten Folgepakete.
Der Repo-Truth- und Audit-Sync vom 2026-03-31 ist in diesem Batch bewusst geschlossen und taucht hier nicht mehr als offener Punkt auf.

## WeatherKit Follow-up 2026-05-27

Status: **lokal vorbereitet, extern zu verifizieren**

Bereits drin:
- App-Target-Entitlement `com.apple.developer.weatherkit = true`
- App-Target-`SystemCapabilities` Key `com.apple.WeatherKit`
- Widget bleibt ohne WeatherKit
- Live-Wetter-Pill nutzt Current Weather; Day/Overview/Export-Wetterlayer sind als „Wetter vorbereitet“ gekennzeichnet

Fehlt noch:
- Apple Developer Portal: App ID `de.roeber.LH2GPXWrapper` in App Services + App Capabilities fuer WeatherKit aktivieren/bestaetigen
- Provisioning Profile refreshen, App neu installieren, `codesign -d --entitlements :- LH2GPXWrapper.app` pruefen
- Device/TestFlight-Smoke der Live-Wetter-Pill

## Abgeschlossen 2026-04-12

- [x] App Groups Entitlements: `LH2GPXWrapper.entitlements` + `LH2GPXWidget.entitlements` mit `group.de.roeber.LH2GPXWrapper`; `CODE_SIGN_ENTITLEMENTS` in `project.pbxproj` fuer alle 4 Build-Konfigurationen gesetzt — Widget-Datenaustausch via `WidgetDataStore` (UserDefaults App Group) funktioniert jetzt korrekt
- [x] fileImporter GPX/TCX: `allowedContentTypes` in `ContentView.swift` auf `[.json, .zip, .gpx, .tcx]` erweitert; `UTType.tcx` Extension in Core hinzugefuegt
- [x] Deep Link `lh2gpx://live`: `CFBundleURLTypes` in `Info.plist`, `onOpenURL`-Handler, `navigateToLiveTabRequested` + `AppContentSplitView` onChange-Observer
- [x] Widget-/Live-Activity-Lokalisierung: harte deutsche Texte ersetzt; Widget bevorzugt via App Group gespiegelte `AppLanguagePreference`, Geraetesprache als Fallback
- [x] Wrapper-/Widget-Build in CI: `wrapper/.github/workflows/xcode-test.yml` baut `LH2GPXWrapper` inkl. eingebettetem `LH2GPXWidget` (Core-Tests laufen separat in `.github/workflows/swift-test.yml`) — **ueberholt 2026-12-12:** `xcode-test.yml` wurde von GitHub nie ausgefuehrt (nicht im Repo-Root-`.github/`), `swift-test.yml` ist auf GitHub deaktiviert; auf GitHub laufen keine Tests mehr
- [x] Widget-/Dynamic-Island-Einstellungen im Optionen-Menue sichtbar verdrahtet

## 1. Phase 19.51 – Live / Upload / Insights / Days auf Apple verifizieren

Status: **teilweise umgesetzt**

Bereits drin:
- `Days` ist repo-wahr standardmaessig `neu -> alt` sortiert; Initialauswahl und Fallbacks bevorzugen den neuesten inhaltshaltigen Tag
- der dedizierte `Live`-Tab wurde visuell und funktional deutlich ausgebaut: klarere Map-/Recording-/Upload-/Library-Hierarchie, Status-Chips, Quick Actions und mehr Live-Metriken
- der optionale Server-Upload zeigt Queue-, Failure- und Last-Success-Zustaende und unterstuetzt Pause/Resume sowie manuellen Queue-Flush
- die Insights-Seite bietet segmentierte Oberflaechen (`Overview`, `Patterns`, `Breakdowns`) sowie KPI-Karten, Highlight-Karten, `Top Days`, Monatstrends und umschaltbare Distanz-/Route-/Event-Muster
- frischer macOS-lokaler Nachweis fuer den eingebundenen Core-Stand liegt vor: `swift test` mit `1521` Tests, `4` Skips und `0` Failures (HEAD `aa145b4`, 2026-05-13; vorher 964/2/0 unter HEAD post-`70254ff`, 2026-05-06)

Fehlt noch:
- frische Apple-UI-Verifikation fuer den neuen `Live`-Tab inklusive Upload-Zustaenden, Quick Actions und groesserem Stat-Set
- frische Apple-UI-Verifikation fuer die neue `Insights`-Informationsarchitektur und Chart-Lesbarkeit
- frische Apple-UI-Verifikation fuer die absteigende `Days`-Default-Sortierung im echten iPhone-/macOS-Flow
- kein echtes Road-/Path-Matching; aktueller Day-Detail-Switch ist nur Pfadvereinfachung

## 2. Phase 19.52 – Heatmap testen und auf Apple verifizieren

Status: **teilweise umgesetzt**

Bereits drin:
- `AppHeatmapView` ist implementiert und als eigenes Heatmap-Sheet verdrahtet
- das Heatmap-Sheet bietet lokale Display-Controls fuer Deckkraft, Radius-Presets, `Auf Daten zoomen` und eine kleine Dichte-Legende
- der Renderer nutzt geglaettete aggregierte Polygon-Zellen, viewport-basierte Zellselektion und wiederverwendbares LOD-/Viewport-Caching
- die spaeteren Detail-Visibility-Polishes machen niedrige und mittlere Dichte frueher sichtbar und farbiger, ohne die LOD-/Viewport-Architektur aufzugeben
- kleine dedizierte Heatmap-Regressionstests liegen im Core-Repo vor
- echter iPhone-15-Pro-Max-AX-Snapshot aus dem Wrapper zeigt `Heatmap` bei geladenem Import sichtbar verdrahtet

Fehlt noch:
- echtes Oeffnen des Heatmap-Sheets auf Apple-Hardware
- visuelle Apple-Verifikation des neuen Polygon-/Aggregations-Renderers inklusive der spaeteren Detail-Visibility-Polishes auf echter Apple-Hardware
- Performance-Nachweis fuer groessere Imports auf Apple-Hardware

## 3. Phase 19.53 – Frischen Apple-CLI-Gegenlauf fuer den aktuellen Stand nachziehen

Status: **abgeschlossen**

- macOS-lokal frisch verifiziert (2026-05-13, HEAD `aa145b4`):
  - `swift test`: `1521` Tests, `4` Skips, `0` Failures (vorher 964/2/0 unter HEAD post-`70254ff`, 2026-05-06)
  - `xcodebuild -scheme LH2GPXWrapper -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.3.1' build`: BUILD SUCCEEDED
  - `xcodebuild -scheme LH2GPXWrapper -destination 'platform=iOS,id=00008130-00163D0A0461401C' build`: BUILD SUCCEEDED (iPhone 15 Pro Max, iOS 26.4, Apple Development cert, 0 warnings)
  - `xcodebuild test -only-testing:LH2GPXWrapperUITests` auf iPhone 15 Pro Max: 8/8 UI-Tests + 4× LaunchTest passed, TEST SUCCEEDED in 379 s
- Apple-only Heatmap-Renderingstests sind fuer non-Apple-Plattformen korrekt gegated
- die frueheren Test-vs-Code-Drifts (`minimumBatchSize`, Keychain-first, Gedankenstrich-Formatierung) sind repo-wahr bereinigt

## 4. Phase 19.54 – Background-Recording auf echtem iPhone verifizieren

Status: **teilweise umgesetzt**

Bereits drin:
- Background-Recording-Codepfad
- `Always Allow`-Upgrade im Live-Location-Modell
- Wrapper-Deklarationen fuer `NSLocationAlwaysAndWhenInUseUsageDescription` und `UIBackgroundModes=location`
- echter iPhone-15-Pro-Max-Lauf bestaetigt stabilen Wrapper-Launch; der eigentliche Recording-/Background-Pfad wurde dabei noch nicht bedient

Fehlt noch:
- echte Device-Verifikation fuer Permission-Upgrade, laufende Aufnahme im Hintergrund und Stop-/Persistenzverhalten
- separater dokumentierter Nachweis im Apple-/Wrapper-Runbook

## 5. Phase 19.55 – Wrapper-Auto-Restore auf echtem iPhone erneut verifizieren

Status: **teilweise umgesetzt**

Bereits drin:
- Core-App-Shell haelt Auto-Restore bewusst geparkt
- der Wrapper ruft `restoreBookmarkedFile()` beim Start wieder auf
- README und Runbooks beschreiben den Status repo-wahr
- echter iPhone-15-Pro-Max-Lauf zeigte beim App-Start bereits wiederhergestellte Quelle `Imported file: location-history.zip`

Fehlt noch:
- kontrollierte Device-Verifikation fuer den seit 2026-03-20 wieder aktiven Restore-Pfad
- dokumentierter Nachweis fuer positiven Restore, Datei-fehlt-Fallback und Clear-nach-Restore

## 6. Phase 19.56 – Server-Upload / Review / Privacy finalisieren

Status: **teilweise umgesetzt**

Bereits drin:
- HTTPS-Endpunktvalidierung
- optionaler Bearer-Token
- Retry-on-next-sample
- Upload-Batching
- Pause/Resume, manueller Flush sowie Queue-/Failure-/Last-Success-Status
- repo-wahre Review-/Runbook-Wording-Basis ohne finale Apple-Freigabeclaims

Fehlt noch:
- End-to-End-Device-Verifikation mit echtem HTTPS-Endpunkt
- Apple-Review-/Privacy-Einordnung fuer den optionalen Upload-Pfad ueber die jetzt korrigierten lokalen Texte hinaus
- Entscheidung, ob Privacy-Dokumentation ueber den aktuellen Manifest-/Runbook-Stand hinaus erweitert werden muss

## 7. Phase 19.57 – Erst danach weitere Feature-Arbeit

Status: **bewusst nachgelagert** (Repo-Truth-Patch 2026-05-19: CSV und KMZ sind längst implementiert; Aufzählung bereinigt)

Bereits implementiert (Repo-Truth 2026-05-19):
- `CSV`-Export — `Sources/LocationHistoryConsumer/CSVBuilder.swift`
- `KMZ`-Export — `Sources/LocationHistoryConsumerAppSupport/KMZBuilder.swift`
- `KML`- und `GeoJSON`-Export — produktiv im Export-Tab

Kommt erst nach den Verifikations- und Wahrheitsthemen oben:
- weitere Importformate (z. B. `FIT`, `GeoJSON`-Import) — nicht produktiv im Repo
- weiterer Insights-Ausbau ueber den aktuellen Batch hinaus sowie Zeitraumsauswahl
- breitere Lokalisierungsabdeckung

Contract-Files werden weiterhin ausschliesslich vom Producer-Repo aus aktualisiert.
