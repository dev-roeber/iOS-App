import AppIntents

/// Start and stop by Siri, Shortcuts, the Action button or an automation.
struct StartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufnahme starten"
    static let description = IntentDescription("Startet eine GPS-Aufnahme in LH2GPX.")
    // iOS allows a new location session only while the app is open.
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = TrackerModel.shared else { return .result(dialog: "LH2GPX ist noch nicht bereit.") }
        if model.tracking { return .result(dialog: "Die Aufnahme läuft bereits.") }
        // Same as the button without a paired account: live sending stays a decision made in the app.
        model.start()
        return .result(dialog: model.tracking ? "Aufnahme gestartet." : "Bitte die Standortfreigabe in der App prüfen.")
    }
}

struct StopRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufnahme stoppen"
    static let description = IntentDescription("Beendet die laufende GPS-Aufnahme in LH2GPX.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = TrackerModel.shared, model.tracking else { return .result(dialog: "Es läuft keine Aufnahme.") }
        model.stop()
        return .result(dialog: "Aufnahme beendet.")
    }
}

struct RecordingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartRecordingIntent(), phrases: ["Aufnahme mit \(.applicationName) starten", "Starte \(.applicationName)"],
                    shortTitle: "Aufnahme starten", systemImageName: "record.circle")
        AppShortcut(intent: StopRecordingIntent(), phrases: ["Aufnahme mit \(.applicationName) stoppen", "Stoppe \(.applicationName)"],
                    shortTitle: "Aufnahme stoppen", systemImageName: "stop.circle")
    }
}
