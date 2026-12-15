# LH2GPX 2.0 – Karten und Heatmap

Referenzcode 9ceaccb (15.12.2026). Anzeigegeometrie ist von Originaldaten, Statistik, Import und Export getrennt.

## Normale Tracks
- TerrainMapView/MKMapView und AdaptiveTrackOverlay/Renderer. PointCodec-Decode und neun Web-Mercator-Detailstufen 0/3/6/9/12/15/18/21/24 im Hintergrund. 256-Punkt-Chunks mit gemeinsamen Endpunkten, letzte Stufe Originalkoordinaten (abgesehen von renderbedingter Teilung). Sichtbarkeitsprüfung per Chunk-Bounds; kein räumlicher Vollindex oder garantierter konstanter RAM-Verbrauch. Keine erfundenen Straßen oder Map-Matching.
- Bekannte Zeitlücken >30 min, rückläufige Zeit, ungültige Punkte unterbrechen aufgezeichnete Pfade; Datumsgrenze wird geteilt. Google-Aktivitätsendpunkte sind separat gestrichelt, optional ausblendbar. Linienbreite im Bildschirm 1,15–2,85 pt GPS, 0,9–1,9 pt geschätzte Verbindung; Kontrastkontur +1,5 bzw. +0,9 pt. Je Datenart ein Kontur- und ein Kern-Stroke, statt deckender Einzelstrokes pro Track. Farbkontrast für helle, dunkle und Satellitenkarte. Keine Änderung der Distanzstatistik.
- Async-Vorbereitung mit Abbruch/Revision; sichtbare Kamera nicht nach Nutzerbewegung ungefragt neu zentrieren. Metadatenbasierter Cache-Key, keine Garantie der Erkennung jeder gleich großen Geometrieänderung. Live-Aufnahme separat.

## Heatmap
- HeatmapIndex aus aufgezeichneten Pfaden, keine Google-Endpunktverbindungen. Kacheln 256 px, Zoom 0–24, Radius 5/4/3/2 px in Gruppen 0–5/6–9/10–14/15–24. Padding und Weltwrap, feste logarithmische Häufigkeitsskala 1–≥64 verschiedene Quellwege je Rasterpixel, weicher Rand; Kernopacity 175–250/255. Zählung pro Quellweg, keine exakte Verkehrszählung, Aufenthaltsdauer oder physische Dichte. Auflösung ändert sich mit Zoom, nicht der Zeitfilter. Farbpalette und Legende hell/dunkel, separate GPS-Quellweganzahl, Zeitraumstatistik getrennt.
- In Heatmap normale Besuchsmarker unter Zoom 13 ausblenden; Wegpunkte bleiben. Normale Karte verwendet kompakte native Clusterzuordnung und eigene Markerbilder; Tap auf Cluster vergrößert Mitgliedsbereich. Kartenaktionen KI-Chat/Heatmap, Wetter, Ebenen und Aufnahme mit kontrastreichen Flächen; Systemtabbar unverändert. Attribution aus Kontrollhöhe positioniert, Sichtbarkeit/Antippbarkeit am Gerät prüfen.
- Während Import aufwendige Neuberechnungen zurückstellen, Abschluss aktualisiert Daten. Kein garantierter FPS-/Speicherwert.

## Abnahme
Core-Tests zu Detailstufen, Zeitlücken, Datumsgrenze, Chunk-Enden, Rundwegen, Kachelrändern, Dichteskala und Kontrast sind Teil der grünen CI 49584888633. Simulator-Kompilierung erfolgreich, keine visuelle Simulator- oder Geräteabnahme dadurch. Nutzer-Screenshots des vorherigen Kartenstands zeigen sichtbare Aktionen und Heatmap/Cluster, schwachen Dark-Mode-Kontrast; das nachfolgende Karten-Finish ist noch separat zu prüfen. Welt bis Straßenzoom, alle Zeiträume, mehrere hunderttausend/millionen Punkte, Panning, Umschalten, Dark/Light/Hybrid/Satellit, große Schrift, VoiceOver, Kartenattribution, Aufzeichnung und Import parallel auf Hardware profilieren. Kein Rückschluss aus dem Core-Importbenchmark auf Karten-FPS.
