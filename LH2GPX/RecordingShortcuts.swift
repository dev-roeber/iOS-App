import AppIntents

struct RecordingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartRecordingIntent(), phrases: ["Aufnahme mit \(.applicationName) starten", "Starte \(.applicationName)"],
                    shortTitle: "Aufnahme starten", systemImageName: "record.circle")
        AppShortcut(intent: StopRecordingIntent(), phrases: ["Aufnahme mit \(.applicationName) stoppen", "Stoppe \(.applicationName)"],
                    shortTitle: "Aufnahme stoppen", systemImageName: "stop.circle")
        AppShortcut(intent: PauseRecordingIntent(), phrases: ["\(.applicationName) pausieren", "\(.applicationName) fortsetzen"],
                    shortTitle: "Pause und Weiter", systemImageName: "playpause.circle")
    }
}
