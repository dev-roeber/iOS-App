# GitHub → Xcode Cloud · GPS Tracker

Nutzerentscheidung 16.12.2026: Die bestehende Pipeline bleibt erhalten. Der neue Tracker bewahrt Repository, Projektpfad LH2GPX.xcodeproj, Target LH2GPX mit bisheriger Target-ID, Shared Schemes LH2GPX und LH2GPXWrapper, Bundle-ID de.roeber.LH2GPXWrapper und Team XAGR3K7XDJ. Die Apple-Marketingversion 2.0 bleibt vorläufig erhalten, während die neue Codebasis als Entwicklungsstufe 0.1.0 bezeichnet wird. ci_scripts/ci_pre_xcodebuild.sh übernimmt CI_BUILD_NUMBER. Keine neuen Provisioning-Profile oder CloudKit-Entitlements.

Die historische Workflow-Dokumentation im Archivbranch archive/lh2gpx-v2-2026-12-16 beschreibt Branch Changes auf claude/lh2gpx-v2 und Archive-Scheme LH2GPXWrapper. Die aktuelle Apple-Konfiguration ist nicht live bestätigt. Vor nächstem ausdrücklich angeforderten TestFlight-Build Workflow und Trigger auf den neuen Codezweig prüfen bzw. in App Store Connect umstellen; alte v2-Branches nicht automatisch verschieben. Alte Builds bleiben unverändert. Kein Store-Submit.

GitHub Actions prüfen unabhängig vom Apple-Archiv Core und Simulator. Xcode Cloud Archiv/Signing/TestFlight und physische Geräteprüfung sind gesonderte Nachweise. Eine aktualisierte App mit identischer Bundle-ID kann die alte Installation ersetzen; Alt-Daten nicht durch den Tracker löschen, Migration und Nutzerkommunikation vor produktiver Freigabe prüfen.
