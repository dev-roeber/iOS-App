import LH2GPXCore
import CoreLocation
import SwiftUI

/// Erster Start in drei Schritten: Daten holen, Standort, iCloud.
struct OnboardingView: View {
    @Environment(\.motionPolicy) private var motion
    @AppStorage(AppSettings.onboardingDoneKey) private var done = false
    @AppStorage(AppSettings.iCloudSyncKey) private var iCloudSyncEnabled = true
    @State private var page = 0
    @State private var location = LocationPermission()

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                importStep.tag(0)
                locationStep.tag(1)
                iCloudStep.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            HStack {
                Button("Überspringen") { done = true }
                    .foregroundStyle(Theme.ink2)
                Spacer()
                Button {
                    if page < 2 { withAnimation(motion.animation(.navigation)) { page += 1 } } else { done = true }
                } label: {
                    Text(page < 2 ? "Weiter" : "Los geht’s")
                        .font(.headline)
                        .padding(.horizontal, Theme.Spacing.l)
                        .padding(.vertical, Theme.Spacing.xs)
                }
                .buttonStyle(.glassProminent)
            }
            .padding(Theme.Spacing.l)
        }
        .background(Theme.background)
        .interactiveDismissDisabled()
    }

    private var importStep: some View {
        step(symbol: "square.and.arrow.down.on.square",
             title: "Deine Wege an einem Ort",
             text: "Importiere deine Google-Zeitachse oder GPX-Dateien. Du kannst auch gleich selbst Wege aufnehmen und später importieren.") {
            List {
                ImportSection()
            }
            .scrollContentBackground(.hidden)
            .frame(height: 390)
        }
    }

    private var locationStep: some View {
        step(symbol: "location.circle",
             title: "Standort für Aufnahmen",
             text: "LH2GPX nutzt deinen Standort nur, wenn du eine Aufnahme startest, und dann auch im Hintergrund. Für das Wetter auf der Karte reicht die ungefähre Position.") {
            switch location.status {
            case .notDetermined:
                Button {
                    location.request()
                } label: {
                    Label("Standort erlauben", systemImage: "location.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            case .authorizedAlways, .authorizedWhenInUse:
                Label("Standort ist freigegeben", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.accent)
            default:
                Label("Standort ist aus. Du kannst ihn jederzeit in den Einstellungen erlauben.", systemImage: "location.slash")
                    .foregroundStyle(Theme.ink2)
            }
        }
    }

    private var iCloudStep: some View {
        step(symbol: "icloud",
             title: "Auf allen Geräten",
             text: "Mit iCloud werden deine Tage und Wege in deinem privaten iCloud-Container zwischen unterstützten Geräten synchronisiert. Die Einstellung wirkt nach einem Neustart der App.") {
            VStack(spacing: Theme.Spacing.m) {
                Toggle("iCloud-Sync", isOn: $iCloudSyncEnabled)
                    .padding(Theme.Spacing.m)
                    .background(Theme.surface, in: .rect(cornerRadius: Theme.Radius.card))
                if FileManager.default.ubiquityIdentityToken == nil {
                    Label("Du bist auf diesem Gerät nicht bei iCloud angemeldet.", systemImage: "exclamationmark.icloud")
                        .font(.footnote)
                        .foregroundStyle(Theme.ink2)
                }
            }
        }
    }

    private func step<Content: View>(symbol: String, title: LocalizedStringKey, text: LocalizedStringKey,
                                     @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                Image(systemName: symbol)
                    .font(.system(size: 52, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .symbolRenderingMode(.hierarchical)
                    .padding(.top, Theme.Spacing.xxl)
                Text(title)
                    .font(.display(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text(text)
                    .font(.body)
                    .foregroundStyle(Theme.ink2)
                content()
                    .padding(.top, Theme.Spacing.s)
            }
            .padding(Theme.Spacing.xl)
            .padding(.bottom, Theme.Spacing.xxl)
        }
    }
}

/// Fragt die Standortfreigabe an und meldet Änderungen.
@Observable
final class LocationPermission: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var status: CLAuthorizationStatus

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    func request() {
        manager.requestWhenInUseAuthorization()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.status = status }
    }
}
