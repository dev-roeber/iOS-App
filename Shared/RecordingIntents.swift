import AppIntents

/// Set by TrackerModel. The widget extension also contains these intents for its buttons, but iOS
/// runs them in the app: one opens the app, the other belongs to the Live Activity.
@MainActor
enum RecordingCommand {
    static var start: (() -> String)?
    static var stop: (() -> String)?
    static var pause: (() -> String)?
}

/// Start and stop by widget, Control Center, Siri, Shortcuts, the Action button or an automation.
struct StartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufnahme starten"
    static let description = IntentDescription("Startet eine GPS-Aufnahme in LH2GPX.")
    // iOS allows a new location session only while the app is open.
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(RecordingCommand.start?() ?? "LH2GPX ist noch nicht bereit.")")
    }
}

struct StopRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Aufnahme stoppen"
    static let description = IntentDescription("Beendet die laufende GPS-Aufnahme in LH2GPX.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(RecordingCommand.stop?() ?? "LH2GPX ist noch nicht bereit.")")
    }
}

/// Pauses a running recording and continues a paused one.
struct PauseRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Aufnahme pausieren oder fortsetzen"
    static let description = IntentDescription("Pausiert die laufende GPS-Aufnahme in LH2GPX oder setzt sie fort.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(RecordingCommand.pause?() ?? "LH2GPX ist noch nicht bereit.")")
    }
}
