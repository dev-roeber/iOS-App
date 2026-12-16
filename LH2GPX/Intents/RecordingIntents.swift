import AppIntents
import Foundation
import SwiftData

/// Siri und Kurzbefehle: Aufnahme steuern, Strecken abfragen.
nonisolated struct StartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufnahme starten"
    static let description = IntentDescription("Startet in LH2GPX die Aufnahme eines Weges.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let recorder = LocationRecorder.shared
        if recorder.isRecording {
            return .result(dialog: "Die Aufnahme läuft bereits.")
        }
        guard !ImportCoordinator.shared.busy else {
            return .result(dialog:"Während des Imports kann keine neue Aufnahme gestartet werden.")
        }
        recorder.start()
        guard recorder.isRecording else { return .result(dialog: "Aufnahme konnte nicht gestartet werden.") }
        return .result(dialog: "Aufnahme gestartet.")
    }
}

nonisolated struct StopRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufnahme beenden"
    static let description = IntentDescription("Beendet die laufende Aufnahme und speichert den Weg.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let recorder = LocationRecorder.shared
        guard recorder.isRecording else {
            return .result(dialog: "Es läuft keine Aufnahme.")
        }
        let distance = Formatting.distance(recorder.distanceMeters)
        if recorder.stop(in: try DataStore.require().mainContext) == nil {
            return .result(dialog: "Aufnahme nicht bestätigt. Prüfe den Entwurf in der App.")
        }
        return .result(dialog: "Aufnahme gespeichert: \(distance).")
    }
}

nonisolated enum DistancePeriod: String, AppEnum {
    case today, week, month, year

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Zeitraum"
    static let caseDisplayRepresentations: [DistancePeriod: DisplayRepresentation] = [
        .today: "Heute",
        .week: "Diese Woche",
        .month: "Diesen Monat",
        .year: "Dieses Jahr",
    ]

    var localizedTitle: LocalizedStringResource {
        switch self {
        case .today: "Heute"
        case .week: "Diese Woche"
        case .month: "Diesen Monat"
        case .year: "Dieses Jahr"
        }
    }

    var interval: DateInterval? {
        let component: Calendar.Component = switch self {
        case .today: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
        return Calendar.current.dateInterval(of: component, for: .now)
    }
}

struct DistanceIntent: AppIntent {
    static let title: LocalizedStringResource = "Zurückgelegte Strecke"
    static let description = IntentDescription("Sagt, wie weit du in einem Zeitraum unterwegs warst.")

    @Parameter(title: "Zeitraum", default: .today)
    var period: DistancePeriod

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard let interval = period.interval else {
            return .result(value: 0, dialog: "Keine Daten.")
        }
        let start = interval.start, end = interval.end
        let descriptor = FetchDescriptor<Day>(predicate: #Predicate { $0.date >= start && $0.date < end })
        let stats = try await StatsModel.load(container: DataStore.require(), year: nil, interval: interval)
        let recording = LocationRecorder.shared.isRecording ? LocationRecorder.shared.distanceMeters : 0
        let total = stats.totalMeters + recording
        let label = String(localized: period.localizedTitle)
        let text = Formatting.distance(total)
        return .result(value: total / 1000, dialog: "\(label): \(text) an \(stats.dayCount) Tagen.")
    }
}

nonisolated struct LH2GPXShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRecordingIntent(),
            phrases: [
                "Starte eine Aufnahme mit \(.applicationName)",
                "Aufnahme starten in \(.applicationName)",
            ],
            shortTitle: "Aufnahme starten",
            systemImageName: "record.circle"
        )
        AppShortcut(
            intent: StopRecordingIntent(),
            phrases: [
                "Beende die Aufnahme in \(.applicationName)",
                "Aufnahme beenden in \(.applicationName)",
            ],
            shortTitle: "Aufnahme beenden",
            systemImageName: "stop.circle"
        )
        AppShortcut(
            intent: DistanceIntent(),
            phrases: [
                "Wie weit war ich unterwegs mit \(.applicationName)",
                "Strecke \(\.$period) in \(.applicationName)",
            ],
            shortTitle: "Strecke abfragen",
            systemImageName: "point.topleft.down.to.point.bottomright.curvepath"
        )
        AppShortcut(
            intent: AskAssistantIntent(),
            phrases: [
                "Frag \(.applicationName)",
                "Frag meine Wege in \(.applicationName)",
            ],
            shortTitle: "Frag deine Wege",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: LastVisitIntent(),
            phrases: [
                "Wann war ich zuletzt in \(\.$place) laut \(.applicationName)",
                "Letzter Besuch in \(.applicationName)",
            ],
            shortTitle: "Letzter Besuch",
            systemImageName: "mappin.and.ellipse"
        )
    }
}
