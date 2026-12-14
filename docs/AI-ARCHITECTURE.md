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
