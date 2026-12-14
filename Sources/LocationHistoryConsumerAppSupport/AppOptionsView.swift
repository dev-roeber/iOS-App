#if canImport(SwiftUI)
import SwiftUI

// MARK: - AppOptionsView

/// Options main page. Each settings group appears as a dark card row that navigates
/// to the dedicated sub-page. No settings are edited directly on this screen.
public struct AppOptionsView: View {
    @ObservedObject private var preferences: AppPreferences
    private let liveActivityAvailability: LiveActivityFeatureAvailability

    public init(preferences: AppPreferences) {
        self._preferences = ObservedObject(wrappedValue: preferences)
        self.liveActivityAvailability = .current()
    }

    public var body: some View {
        ScrollView {
            LHPageScaffold {
                LHXInfoCard(
                    kind: .info,
                    title: t("Privacy at a glance"),
                    message: t("Your imported location history stays on this device. iCloud sync is off by default. LiveTracks can be backed up to your private iCloud only when you explicitly enable the iCloud LiveTrack options. Exports leave the app only when you actively save or share a file."),
                    systemImage: "lock.shield",
                    accessibilityIdentifier: "options.privacyCenter.summary"
                )

                sectionLink(
                    icon: "gearshape",
                    title: t("General"),
                    description: t("Display, language and import options"),
                    color: LH2GPXTheme.primaryBlue,
                    identifier: "options.general"
                ) {
                    AppGeneralOptionsView(preferences: preferences)
                }

                sectionLink(
                    icon: "map",
                    title: t("Maps"),
                    description: t("Default style for all map views"),
                    color: .teal,
                    identifier: "options.maps"
                ) {
                    AppMapsOptionsView(preferences: preferences)
                }

                sectionLink(
                    icon: "square.and.arrow.down",
                    title: t("Import"),
                    description: t("Auto-restore and import behaviour"),
                    color: .indigo,
                    identifier: "options.import"
                ) {
                    AppImportOptionsView(preferences: preferences)
                }

                sectionLink(
                    icon: "record.circle",
                    title: t("Live Recording"),
                    description: t("Accuracy, interval and background recording"),
                    color: LH2GPXTheme.liveMint,
                    identifier: "options.liveRecording"
                ) {
                    AppLiveRecordingOptionsView(preferences: preferences)
                }

                sectionLink(
                    icon: "arrow.up.circle",
                    title: t("Upload"),
                    description: t("Optional self-hosted upload (off by default)"),
                    color: LH2GPXTheme.warningOrange,
                    identifier: "options.upload"
                ) {
                    AppUploadOptionsView(preferences: preferences)
                }

                sectionLink(
                    icon: "dot.radiowaves.left.and.right",
                    title: t("Widget & Live Activity"),
                    description: t("Dynamic Island value and home widget"),
                    color: LH2GPXTheme.liveMint,
                    identifier: "options.widgetLiveActivity"
                ) {
                    AppWidgetLiveActivityOptionsView(
                        preferences: preferences,
                        availability: liveActivityAvailability
                    )
                }

                sectionLink(
                    icon: "hand.raised",
                    title: t("Privacy"),
                    description: t("Storage location and optional upload disclosure"),
                    color: LH2GPXTheme.successGreen,
                    identifier: "options.privacy"
                ) {
                    AppPrivacyOptionsView(preferences: preferences)
                }

                sectionLink(
                    icon: "icloud",
                    title: t("iCloud"),
                    description: t("Optional private LiveTrack backup"),
                    color: LH2GPXTheme.VariantBPro.terra300,
                    identifier: "options.icloud"
                ) {
                    AppICloudOptionsView(preferences: preferences)
                }

                sectionLink(
                    icon: "wrench.and.screwdriver",
                    title: t("Technical"),
                    description: t("Reset all options to defaults"),
                    color: LH2GPXTheme.dangerRed,
                    identifier: "options.technical"
                ) {
                    AppTechnicalOptionsView(preferences: preferences)
                }
            }
        }
        .navigationTitle(t("Options"))
        .accessibilityIdentifier("options.title")
        // Train 8.5: Clamp Dynamic Type to ≤ .xxxLarge so the Settings
        // root stays scrollable and legible even at AX5. Each Sub-View
        // is free to relax further (.accessibility5) once its layout
        // has been individually validated; the root cap protects the
        // sectionLink grid from running out of vertical room.
        .dynamicTypeSize(.xSmall ... .xxxLarge)
    }

    @ViewBuilder
    private func sectionLink<D: View>(
        icon: String,
        title: String,
        description: String,
        color: Color,
        identifier: String,
        @ViewBuilder destination: @escaping () -> D
    ) -> some View {
        NavigationLink { destination() } label: {
            LHOptionsSectionRow(icon: icon, title: title, description: description, color: color)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(14)
        .background(LH2GPXTheme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(LH2GPXTheme.cardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityIdentifier(identifier)
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

// MARK: - AppGeneralOptionsView

struct AppGeneralOptionsView: View {
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        Form {
            Section {
                Picker(t("Distance Units"), selection: $preferences.distanceUnit) {
                    ForEach(AppDistanceUnitPreference.allCases) { unit in
                        Text(t(unit.title)).tag(unit)
                    }
                }
                Picker(t("Start Tab"), selection: $preferences.startTab) {
                    ForEach(AppStartTabPreference.allCases) { tab in
                        Text(t(tab.title)).tag(tab)
                    }
                }
                Toggle(t("Show Technical Import Details"), isOn: $preferences.showsTechnicalImportDetails)
                Picker(t("App Language"), selection: $preferences.appLanguage) {
                    ForEach(AppLanguagePreference.allCases) { language in
                        Text(t(language.title)).tag(language)
                    }
                }
            } header: { Text(t("General")) }
        }
        .navigationTitle(t("General"))
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

// MARK: - AppMapsOptionsView

struct AppMapsOptionsView: View {
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        Form {
            Section {
                Picker(t("Default Map Style"), selection: $preferences.preferredMapStyle) {
                    ForEach(AppMapStylePreference.allCases) { style in
                        Text(t(style.title)).tag(style)
                    }
                }
            } header: { Text(t("Maps")) }
              footer: { Text(t("Applies to the day-detail map and live-location map.")) }

            // Train 9.2: Realistic 3-D terrain toggle. Routes through
            // AppMapStyleResolver — purely visual, no altitude is captured
            // or transmitted because of this preference.
            Section {
                Toggle(isOn: $preferences.mapShowsRealisticElevation) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Realistic 3D terrain"))
                            .font(.subheadline.weight(.semibold))
                        Text(t("Renders mountains and topography with MapKit's `.realistic` elevation. Off falls back to flat 2-D rendering for battery-conscious sessions."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityIdentifier("options.maps.realisticElevation.toggle")
                .accessibilityHint(Text(t("Visual MapKit terrain only — does not add altitude values to imported history or to GPX exports.")))
            } header: { Text(t("Terrain")) }
              footer: { Text(t("3-D terrain is a MapKit rendering feature. No external elevation API is contacted, and no data leaves the device.")) }

            // Phase 19.30 — Weather layer master switch. Off by default; when
            // enabled the Live view will fetch the current snapshot through
            // `WeatherCacheManager`. Failures bubble back into
            // `weatherLayerError` and auto-disable the toggle.
            Section {
                Toggle(isOn: $preferences.weatherLayerEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Show weather data"))
                            .font(.subheadline.weight(.semibold))
                        Text(t("Uses data · Apple WeatherKit · Location required"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityIdentifier("options.maps.weatherLayer.toggle")

                if let weatherError = preferences.weatherLayerError {
                    Button(role: .destructive) {
                        preferences.clearWeatherLayerError()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(weatherError)
                                    .font(.caption)
                                    .multilineTextAlignment(.leading)
                                Text(t("Technische Diagnose: Entitlement/Profile prüfen, im Apple Developer Portal App Services und App Capabilities für WeatherKit aktivieren, danach Profil aktualisieren und App neu installieren."))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(t("Reset weather error"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.red)
                    }
                    .accessibilityIdentifier("options.maps.weatherLayer.errorReset")
                }
            } header: { Text(t("Weather")) }
        }
        .navigationTitle(t("Maps"))
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

// MARK: - AppImportOptionsView

struct AppImportOptionsView: View {
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        Form {
            Section {
                Toggle(t("Restore Last Import on Launch"), isOn: $preferences.autoRestoreLastImport)
            } header: { Text(t("Import")) }
              footer: { Text(t("When enabled, the app tries to reopen the last imported file on startup. Missing or stale files are skipped automatically.")) }

            // iCloud-Sync für Import-Dateien. Lädt nach erfolgreichem
            // Import die Original-Datei (ZIP/JSON/GPX/KML) als CKAsset
            // in die private CloudKit-Datenbank. Default AUS — enthält
            // typischerweise Standortdaten.
            Section {
                Toggle(isOn: $preferences.autoUploadImportToICloud) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Upload imported file to iCloud after import"))
                        Text(t("Default off · May contain location data"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .disabled(!preferences.iCloudSyncEnabled || !preferences.syncCloudFilesEnabled)
                .accessibilityIdentifier("import.icloud.autoUpload.toggle")

                Toggle(isOn: $preferences.autoUploadImportWifiOnly) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Wi-Fi only for auto-upload"))
                        Text(t("Skip upload on cellular networks"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .disabled(!preferences.autoUploadImportToICloud)
                .accessibilityIdentifier("import.icloud.autoUpload.wifiOnly")

                if !preferences.iCloudSyncEnabled || !preferences.syncCloudFilesEnabled {
                    Label(t("Enable iCloud sync and the Cloud Files toggle in iCloud options first."),
                          systemImage: "icloud.slash")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: { Text(t("iCloud Sync")) }
              footer: { Text(t("Uploads the original imported file as a CKAsset to your private iCloud database after the import completes. Deduplicated via SHA-256, so re-importing the same file does not upload again. Files imported from iCloud Drive are never uploaded back automatically.")) }
        }
        .navigationTitle(t("Import"))
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

// MARK: - AppLiveRecordingOptionsView

struct AppLiveRecordingOptionsView: View {
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        ScrollView {
            LHPageScaffold {
                // Preset selector card
                LHCard {
                    LHSectionHeader(t("Recording Preset"))
                    LHLiveRecordingPresetSelector(
                        preset: Binding(
                            get: { preferences.recordingPreset },
                            set: { preferences.recordingPreset = $0 }
                        ),
                        t: t
                    )
                    Text(presetHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Settings card
                LHCard {
                    LHSectionHeader(t("Settings"))

                    Divider().foregroundStyle(LH2GPXTheme.separator)

                    accuracyRow
                    Divider().foregroundStyle(LH2GPXTheme.separator)
                    motionFilterRow
                    Divider().foregroundStyle(LH2GPXTheme.separator)
                    updateIntervalRow

                    if preferences.recordingPreset == .custom {
                        Divider().foregroundStyle(LH2GPXTheme.separator)
                        minimumDistanceRow
                        Divider().foregroundStyle(LH2GPXTheme.separator)
                        maximumGapRow
                    }

                    Divider().foregroundStyle(LH2GPXTheme.separator)
                    foregroundRecordingRow
                    Divider().foregroundStyle(LH2GPXTheme.separator)
                    backgroundToggle
                }
            }
        }
        .navigationTitle(t("Live Recording"))
    }

    private var accuracyRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(t("High-Accuracy Location"))
                    .font(.subheadline)
                Text(t(preferences.liveTrackingAccuracy.detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if preferences.recordingPreset == .custom {
                Picker("", selection: $preferences.liveTrackingAccuracy) {
                    ForEach(AppLiveTrackingAccuracyPreference.allCases) { mode in
                        Text(t(mode.title)).tag(mode)
                    }
                }
                .labelsHidden()
                .accessibilityIdentifier("options.live.highAccuracy")
            } else {
                Text(t(preferences.liveTrackingAccuracy.title))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var motionFilterRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(t("Motion Filter"))
                    .font(.subheadline)
                Text(t(preferences.liveTrackingDetail.detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if preferences.recordingPreset == .custom {
                Picker("", selection: $preferences.liveTrackingDetail) {
                    ForEach(AppLiveTrackingDetailPreference.allCases) { mode in
                        Text(t(mode.title)).tag(mode)
                    }
                }
                .labelsHidden()
                .accessibilityIdentifier("options.live.motionFilter")
            } else {
                Text(t(preferences.liveTrackingDetail.title))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var updateIntervalRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("Update Interval"))
                .font(.subheadline)
            HStack(spacing: 4) {
                Text(localizedMinimumTimeGapDescription)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { preferences.recordingInterval.unit },
                    set: { preferences.recordingInterval = .validated(value: preferences.recordingInterval.value, unit: $0) }
                )) {
                    ForEach(RecordingIntervalUnit.allCases) { unit in
                        Text(t(unit.displayName)).tag(unit)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Stepper(onIncrement: incrementMinimumTimeGap, onDecrement: decrementMinimumTimeGap) { EmptyView() }
            }
            .accessibilityIdentifier("options.live.interval")
        }
    }

    private var minimumDistanceRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(t("Minimum Distance Filter"))
                    .font(.subheadline)
                Text("\(Int(preferences.liveTrackingDetail.minimumDistanceDeltaM)) m")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .accessibilityIdentifier("options.live.minimumDistance")
    }

    private var maximumGapRow: some View {
        HStack {
            Text(t("Maximum Time Gap"))
                .font(.subheadline)
            Spacer()
            Picker("", selection: $preferences.maximumRecordingGapSeconds) {
                Text(t("1 min")).tag(60)
                Text(t("5 min")).tag(300)
                Text(t("15 min")).tag(900)
                Text(t("30 min")).tag(1800)
                Text(t("Unlimited")).tag(0)
            }
            .labelsHidden()
        }
    }

    private var foregroundRecordingRow: some View {
        HStack {
            Text(t("Foreground recording"))
                .font(.subheadline)
            Spacer()
            LHStatusChip(
                title: t("Active"),
                systemImage: "checkmark.circle.fill",
                color: LH2GPXTheme.liveMint
            )
        }
        .accessibilityIdentifier("options.live.foregroundOnly")
    }

    private var backgroundToggle: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(t("Allow Background Recording"), isOn: $preferences.allowsBackgroundLiveTracking)
                .accessibilityIdentifier("options.live.background")
            Text(t("Background recording requires Always Allow permission and only affects local live-track recording."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        }
    }

    private var presetHint: String {
        switch preferences.recordingPreset {
        case .battery:  return t("Fewer stored points, larger movement threshold.")
        case .balanced: return t("Default spacing for local live tracks.")
        case .precise:  return t("Keeps more movement detail with tighter thresholds.")
        case .custom:   return t("Advanced settings active. Choosing a preset will overwrite current values.")
        }
    }

    private var localizedMinimumTimeGapDescription: String {
        let interval = preferences.recordingInterval
        guard !interval.hasNoMinimum else { return t(interval.displayString) }
        let unitKey = interval.value == 1 ? interval.unit.singularKey : interval.unit.rawValue
        return "\(interval.value) \(t(unitKey))"
    }

    private func incrementMinimumTimeGap() {
        let current = preferences.recordingInterval
        let nextValue = current.value == Int.max ? Int.max : current.value + 1
        preferences.recordingInterval = .validated(value: nextValue, unit: current.unit)
    }

    private func decrementMinimumTimeGap() {
        let current = preferences.recordingInterval
        preferences.recordingInterval = .validated(value: current.value - 1, unit: current.unit)
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

// MARK: - AppUploadOptionsView

struct AppUploadOptionsView: View {
    @ObservedObject var preferences: AppPreferences
    @State private var connectionTestResult: UploadConnectionTestResult? = nil
    @State private var isTestingConnection = false

    var body: some View {
        ScrollView {
            LHPageScaffold {
                LHCard {
                    LHSectionHeader(t("Upload"))
                    LHUploadSettingsCard(preferences: preferences, t: t)
                }

                if preferences.sendsLiveLocationToServer,
                   preferences.liveLocationServerUploadConfiguration.endpointURL != nil {
                    LHCard {
                        if isTestingConnection {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text(t("Testing…")).foregroundStyle(.secondary)
                            }
                        } else if let result = connectionTestResult {
                            LHStatusChip(
                                title: result == .reachable ? t("Reachable") : t("Unreachable"),
                                systemImage: result == .reachable
                                    ? "checkmark.circle.fill" : "xmark.circle.fill",
                                color: result == .reachable
                                    ? LH2GPXTheme.successGreen : LH2GPXTheme.dangerRed
                            )
                        }
                        Button(t("Test Connection"), action: testConnection)
                            .foregroundStyle(LH2GPXTheme.primaryBlue)
                    }
                }

                LHInsightBanner(
                    title: t("Upload"),
                    message: t("Accepted live-recording points only. Use an HTTP(S) endpoint you control."),
                    systemImage: "info.circle",
                    tint: LH2GPXTheme.warningOrange
                )
            }
        }
        .navigationTitle(t("Upload"))
    }

    private func testConnection() {
        guard let url = preferences.liveLocationServerUploadConfiguration.endpointURL else { return }
        isTestingConnection = true
        connectionTestResult = nil

        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "HEAD"
        if !preferences.liveLocationServerUploadBearerToken.isEmpty {
            request.setValue(
                "Bearer \(preferences.liveLocationServerUploadBearerToken)",
                forHTTPHeaderField: "Authorization"
            )
        }

        Task { @MainActor in
            defer { isTestingConnection = false }
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode < 500 {
                    connectionTestResult = .reachable
                } else {
                    connectionTestResult = .unreachable
                }
            } catch {
                connectionTestResult = .unreachable
            }
        }
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

private enum UploadConnectionTestResult {
    case reachable
    case unreachable
}

// MARK: - AppWidgetLiveActivityOptionsView

struct AppWidgetLiveActivityOptionsView: View {
    @ObservedObject var preferences: AppPreferences
    let availability: LiveActivityFeatureAvailability

    init(preferences: AppPreferences, availability: LiveActivityFeatureAvailability) {
        self._preferences = ObservedObject(wrappedValue: preferences)
        self.availability = availability
    }

    var body: some View {
        ScrollView {
            LHPageScaffold {
                // Dynamic Island
                LHCard {
                    LHSectionHeader(t("Dynamic Island Primary Value"))

                    LHDynamicIslandPreviewCard(
                        display: preferences.dynamicIslandCompactDisplay,
                        availability: availability,
                        t: t
                    )

                    if availability.isConfigurable {
                        Divider().foregroundStyle(LH2GPXTheme.separator)
                        Picker(t("Dynamic Island Primary Value"), selection: $preferences.dynamicIslandCompactDisplay) {
                            ForEach(DynamicIslandCompactDisplay.allCases, id: \.self) { display in
                                Text(t(display.localizedName)).tag(display)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("options.dynamicIsland.value")
                    }

                    Text(t("Active only during recording"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Home Widget
                LHCard {
                    LHSectionHeader(t("Home Widget"))

                    LHWidgetPreviewCard(distanceUnit: preferences.distanceUnit, t: t)

                    Divider().foregroundStyle(LH2GPXTheme.separator)

                    Toggle(t("Automatic Widget Update"), isOn: $preferences.widgetAutoUpdate)

                    Text(t("The widget updates automatically after each recording."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !availability.isConfigurable {
                    LHInsightBanner(
                        title: t("Live Activity"),
                        message: t(availability.detailMessage),
                        systemImage: "exclamationmark.circle",
                        tint: .secondary
                    )
                }
            }
        }
        .navigationTitle(t("Widget & Live Activity"))
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

// MARK: - AppPrivacyOptionsView

struct AppPrivacyOptionsView: View {
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        Form {
            PrivacyOptionsView(german: preferences.appLanguage.isGerman)
            Section {
                privacyRow(label: t("Location Data"), value: t("Stored locally on this device"))
                privacyRow(label: t("Server Upload"), value: serverUploadPrivacyValue)
                privacyRow(
                    label: t("Live Recording"),
                    value: preferences.allowsBackgroundLiveTracking
                        ? t("Foreground + optional background")
                        : t("Foreground only")
                )
                privacyRow(
                    label: t("iCloud"),
                    value: preferences.iCloudSyncEnabled
                        ? t("Optional private LiveTrack backup")
                        : t("Off")
                )
                privacyRow(
                    label: t("History Sync"),
                    value: t("Never — imported histories stay on this device")
                )
            } header: { Text(t("Privacy")) }
              footer: { Text(t("This app keeps imports and live tracks local by default. Server upload is optional, user-controlled and only sends accepted live-recording points to the configured endpoint. iCloud LiveTrack backup is opt-in and uses the private CloudKit database only; imported histories and export files are not uploaded automatically.")) }
        }
        .navigationTitle(t("Privacy"))
        .accessibilityIdentifier("options.privacy.form")
    }

    private func privacyRow(label: String, value: String) -> some View {
        HStack {
            Text(label).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }

    private var serverUploadPrivacyValue: String {
        guard preferences.sendsLiveLocationToServer else { return t("Disabled") }
        return preferences.liveLocationServerUploadConfiguration.endpointURL == nil
            ? t("Enabled (invalid URL)") : t("Enabled")
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

// MARK: - AppTechnicalOptionsView

struct AppTechnicalOptionsView: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var technicalTestSettings: LocalTimelineTechnicalTestSettings
        = .shared
    @State private var localTimelineDeleteState: LocalTimelineDeleteState = .idle
    @State private var localTimelineDeleteMessage: String?

    private enum LocalTimelineDeleteState: Equatable {
        case idle, running, succeeded, failed
    }

    private var featureFlags: LocalTimelineFeatureFlags {
        LocalTimelineFeatureFlags.resolveFromProcess(settings: technicalTestSettings)
    }

    var body: some View {
        Form {
            Section {
                Button(t("Reset Options")) {
                    preferences.reset()
                }
                .foregroundStyle(LH2GPXTheme.dangerRed)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            } header: { Text(t("Technical")) }
              footer: { Text(t("Resets all app preferences to their default values. Live tracks and imported data are not affected.")) }

            Section {
                LabeledContent(t("Version")) { Text(AppBuildInfo.shared.marketingVersion) }
                LabeledContent(t("Build")) { Text(AppBuildInfo.shared.buildNumber) }
                if let sha = AppBuildInfo.shared.gitCommitSHA {
                    LabeledContent(t("Commit")) { Text(sha).font(.system(.body, design: .monospaced)) }
                }
                LabeledContent(t("Memory Logging")) {
                    Text(AppBuildInfo.shared.isMemoryLoggingEnabled ? t("Enabled") : t("Disabled"))
                        .foregroundStyle(AppBuildInfo.shared.isMemoryLoggingEnabled
                                         ? LH2GPXTheme.successGreen
                                         : .secondary)
                }
            } header: { Text(t("Build Info")) }
              footer: { Text(t("Shown so testers can verify which build is running on the device when reproducing memory or import issues. Memory Logging is enabled by setting LH2GPX_IMPORT_MEMORY_LOG=1 as a launch argument or environment variable.")) }

            // Phase-9A — Local Timeline Store technical surface. Read-only
            // status (feature-flag, pre-production) plus controlled delete
            // for testers. Shows nothing about Map/Heatmap UI — those hooks
            // remain Phase-9B work.
            Section {
                LabeledContent(t("Local Timeline Store")) {
                    Text(featureFlags.isLocalTimelineStoreEnabled ? t("Enabled") : t("Disabled"))
                        .foregroundStyle(featureFlags.isLocalTimelineStoreEnabled
                                         ? LH2GPXTheme.successGreen
                                         : .secondary)
                }
                .accessibilityIdentifier("technical.localTimelineStore.flag")
                LabeledContent(t("Status")) {
                    Text(t("Pre-production / Feature-flagged"))
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("technical.localTimelineStore.status")

                Button(role: .destructive) {
                    deleteLocalTimelineData()
                } label: {
                    Text(t("Delete imported local data"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(localTimelineDeleteState == .running)
                .accessibilityIdentifier("technical.localTimelineStore.delete")

                if let localTimelineDeleteMessage {
                    Text(localTimelineDeleteMessage)
                        .font(.footnote)
                        .foregroundStyle(localTimelineDeleteState == .failed ? LH2GPXTheme.dangerRed : .secondary)
                        .accessibilityIdentifier("technical.localTimelineStore.delete.status")
                }
            } header: { Text(t("Local Timeline Store")) }
              footer: { Text(t("The local store is feature-flagged via LH2GPX_LOCAL_TIMELINE_STORE and disabled by default. Delete is idempotent and never touches live-upload credentials or app preferences.")) }

            // Build-158 — Internal/TestFlight technical toggles. Args/ENV
            // are not available through TestFlight, so testers need an
            // in-app switch to opt into the feature-flagged Local Timeline
            // Store path and to enable Memory Logging for diagnostics.
            // Only Booleans are stored; no location data, no paths, no tokens.
            Section {
                Toggle(isOn: $technicalTestSettings.localTimelineStoreTestModeEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Local Timeline Store Test Mode"))
                        Text(t("Default off · Pre-production"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("technical.testToggle.localTimelineStore")

                Toggle(isOn: $technicalTestSettings.importMemoryLoggingEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Import Memory Logging"))
                        Text(t("Default off · Internal diagnostics"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("technical.testToggle.importMemoryLogging")

                LabeledContent(t("Memory Logging Resolved")) {
                    Text(ImportMemoryProbe.isLoggingEnabled ? t("Enabled") : t("Disabled"))
                        .foregroundStyle(ImportMemoryProbe.isLoggingEnabled
                                         ? LH2GPXTheme.successGreen
                                         : .secondary)
                }
                .accessibilityIdentifier("technical.testToggle.memoryLogging.resolved")
            } header: { Text(t("Internal Test Toggles")) }
              footer: { Text(t("Internal/TestFlight only · Pre-production · Default off · No location data is stored in these settings. Toggles activate the feature-flagged Local Timeline Store and Memory Logging in addition to launch arguments and environment variables.")) }
        }
        .navigationTitle(t("Technical"))
    }

    private func deleteLocalTimelineData() {
        localTimelineDeleteState = .running
        localTimelineDeleteMessage = t("Deleting…")
        guard let presenter = LH2GPXAppFlow.makeProductionDeletionPresentation() else {
            localTimelineDeleteState = .failed
            localTimelineDeleteMessage = t("Local store is not available on this platform.")
            return
        }
        let result = presenter.performDelete()
        switch result {
        case let .deleted(report):
            localTimelineDeleteState = .succeeded
            localTimelineDeleteMessage = String(format: t("Deleted. Files: %d, Dirs: %d"),
                                                report.removedDBFiles.count,
                                                report.removedDirectories.count)
        case let .failed(reason):
            localTimelineDeleteState = .failed
            localTimelineDeleteMessage = "\(t("Failed:")) \(reason)"
        }
    }

    private func t(_ english: String) -> String { preferences.localized(english) }
}

#endif
