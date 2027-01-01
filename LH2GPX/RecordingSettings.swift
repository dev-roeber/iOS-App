import SwiftUI
import UIKit

// How a recording works: profile, background check. Used by the tabs "Aufnahme" and "Konto".

/// Every profile with one sentence; a tap chooses it.
@MainActor
struct ProfileListView: View {
    @ObservedObject var model: TrackerModel

    var body: some View {
        List {
            Section {
                ForEach(TrackingProfile.allCases) { profile in
                    Button { model.profile = profile } label: {
                        HStack(spacing: 14) {
                            Image(systemName: profile.icon).font(.title3).foregroundStyle(LHTheme.accent).frame(width: 30)
                            Explained(profile.title, profile.explanation)
                            Spacer()
                            if model.profile == profile { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(LHTheme.accent) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.profile == profile ? .isSelected : [])
                }
                if model.profile == .individual {
                    Stepper("Alle \(model.recordingInterval) s", value: Binding(
                        get: { model.recordingInterval }, set: { model.setRecordingInterval($0) }
                    ), in: 1...300)
                    .disabled(model.tracking)
                }
            } footer: {
                Text("Öfter messen zeigt mehr Einzelheiten und braucht mehr Akku. Im Stand kommt mindestens alle 2 Minuten ein Punkt.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(LHTheme.bg)
        .navigationTitle("Profil")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: model.profile)
    }
}

/// Everything on this iPhone that can interrupt a recording or make it useless.
@MainActor
struct BackgroundCheck {
    struct Item: Identifiable {
        let id: String
        let ready: Bool
        let text: String
        let button: String
        let fix: () -> Void
    }

    static func items(_ model: TrackerModel) -> [Item] {
        let settings = {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
        let canAsk = model.authStatus == .authorizedWhenInUse || model.authStatus == .notDetermined
        let saving = ProcessInfo.processInfo.isLowPowerModeEnabled
        return [
            Item(id: "Standort „Immer“", ready: model.hasAlwaysPermission,
                 text: "Damit läuft die Aufnahme weiter, auch wenn iOS die App beendet.",
                 button: canAsk ? "Erlauben" : "Einstellungen", fix: canAsk ? { model.requestAlwaysPermission() } : settings),
            Item(id: "Genauer Standort", ready: model.preciseLocation,
                 text: "Ohne ihn liegt jeder Punkt kilometerweit daneben, deshalb wird dann nichts gespeichert.", button: "Einstellungen", fix: settings),
            Item(id: "Hintergrundaktualisierung", ready: UIApplication.shared.backgroundRefreshStatus == .available,
                 text: "Gleicht Aufnahmen auch bei geschlossener App ab.", button: "Einstellungen", fix: settings),
            Item(id: "Mitteilungen", ready: model.notificationsAllowed != false,
                 text: "Meldet sich, wenn eine Aufnahme unterbrochen wurde.", button: "Einstellungen", fix: settings),
            Item(id: "Stromsparmodus aus", ready: !saving,
                 text: saving ? "Gerade an: iOS liefert Standorte seltener. Ausschalten im Kontrollzentrum." : "iOS liefert alle Standorte.",
                 button: "", fix: {})
        ]
    }

    static func summary(_ items: [Item]) -> String {
        let open = items.filter { !$0.ready }.count
        return open == 0 ? "Alles bereit" : open == 1 ? "1 Punkt offen" : "\(open) Punkte offen"
    }
}

@MainActor
struct BackgroundCheckView: View {
    @ObservedObject var model: TrackerModel
    @Environment(\.scenePhase) private var phase

    var body: some View {
        // Read again when one comes back from the settings.
        let _ = phase
        let items = BackgroundCheck.items(model), ready = items.allSatisfy(\.ready)
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: ready ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 38)).foregroundStyle(ready ? .green : .orange)
                    Explained(BackgroundCheck.summary(items), ready ? "Du kannst das iPhone sperren und einstecken. Die Aufnahme läuft weiter."
                                                                    : "Behebe die offenen Punkte, damit keine Lücken entstehen.")
                }
                .padding(.vertical, 4)
            }
            Section {
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: item.ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(item.ready ? .green : .orange).padding(.top, 2)
                            .accessibilityLabel(item.ready ? "In Ordnung" : "Offen")
                        Explained(item.id, item.text)
                        Spacer(minLength: 4)
                        if !item.ready, !item.button.isEmpty {
                            Button(item.button, action: item.fix).buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
            } footer: {
                Text("Wische die App während einer Aufnahme nicht aus der App-Übersicht. Sonst entsteht eine Lücke.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(LHTheme.bg)
        .navigationTitle("Hintergrund-Check")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refreshNotificationStatus() }
    }
}
