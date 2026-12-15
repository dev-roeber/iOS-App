import LH2GPXCore
import SwiftUI

struct MotionSettings: View {
    @Environment(\.motionPolicy) private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MotionKeys.preference) private var preference = MotionPreference.automatic
    @AppStorage(MotionKeys.haptics) private var haptics = true
    @AppStorage(MotionKeys.charts) private var charts = true
    @AppStorage(MotionKeys.camera) private var camera = true
    @AppStorage(MotionKeys.respectLowPower) private var respectLowPower = true
    @State private var preview = false

    var body: some View {
        Form {
            Section {
                Picker("Animationsintensität", selection: $preference) {
                    Text("Automatisch").tag(MotionPreference.automatic)
                    Text("Erweitert").tag(MotionPreference.expanded)
                    Text("Ausgewogen").tag(MotionPreference.balanced)
                    Text("Minimal").tag(MotionPreference.minimal)
                    Text("Deaktiviert").tag(MotionPreference.off)
                }
                LabeledContent("Aktive Intensität") {
                    switch motion.level {
                    case .off: Text("Deaktiviert")
                    case .minimal: Text("Minimal")
                    case .balanced: Text("Ausgewogen")
                    case .expanded: Text("Erweitert")
                    }
                }
                if reduceMotion { Label("iOS: Bewegungsreduktion ist aktiv", systemImage: "figure.walk") }
            } footer: {
                Text("Geräteschutz und iOS-Bedienungshilfen haben Vorrang. Systemübergänge werden von iOS gesteuert.")
            }
            Section {
                Toggle("Haptisches Feedback", isOn: $haptics)
                Toggle("Animierte Diagramme", isOn: $charts)
                Toggle("Karten-Kamerafahrten", isOn: $camera)
                Toggle("Stromsparmodus berücksichtigen", isOn: $respectLowPower)
            } footer: {
                Text("Diagramm- und Zahlenübergänge beachten diese Einstellung. Haptik ist unabhängig von der Animationsintensität.")
            }
            Section {
                NavigationLink("Motion-Diagnose") { MotionBenchmarkView() }
            }
            Section("Vorschau") {
                Button {
                    withAnimation(motion.animation(.content)) { preview.toggle() }
                } label: {
                    HStack {
                        Label("Effekt testen", systemImage: "sparkles")
                        Spacer()
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.accent)
                            .opacity(preview ? 1 : 0.25)
                            .accessibilityHidden(true)
                    }
                }
                .motionFeedback(.selection, trigger: preview, enabled: motion.haptics)
                .accessibilityValue(preview ? Text("Aktiv") : Text("Inaktiv"))
                Button("Standardeinstellungen wiederherstellen") {
                    preference = .automatic; haptics = true; charts = true; camera = true; respectLowPower = true
                }
            }
        }
        .screenBackground()
        .navigationTitle("Animationen & Effekte")
    }
}
