# Hinweise für Agents – LH2GPX 2.0

- Einziges aktives Repo: `dev-roeber/iOS-App`. Der Stand 1.x ist Geschichte und wird nicht weiterentwickelt.
- Einfach halten: wenige Dateien, keine zusätzlichen Abhängigkeiten ohne Absprache.
- Logik ohne Apple-Frameworks gehört in `Packages/LH2GPXCore` und bekommt Tests (`swift test --package-path Packages/LH2GPXCore`).
- SwiftData-Modelle folgen den CloudKit-Regeln: alle Felder optional oder mit Default, keine Unique-Constraints, Beziehungen optional. Nach dem ersten Production-Deploy nur noch additive Änderungen.
- Punkte eines Weges immer als Blob über `PointCodec`, nie als einzelne Datensätze.
- Ohne Mac nie behaupten, dass die App gebaut oder auf einem Gerät getestet wurde. Die CI baut die App mit Xcode 27.2 (Runner `xcode-27`), wie Xcode Cloud. Für schnelle Bau-Iterationen auf einen Branch `claude/…-wip` pushen: dort läuft nur GitHub Actions, kein Xcode-Cloud-Build.
- Neue Daten möglichst nicht in SwiftData/CloudKit: jedes neue Feld braucht einen Schema-Deploy in der CloudKit Console. Wetterdetails liegen deshalb nur im lokalen Cache.
- Doku knapp halten: README beschreibt Stand und offene Punkte, kein Änderungsprotokoll.
