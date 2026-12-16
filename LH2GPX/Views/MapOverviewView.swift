import LH2GPXCore
import CoreLocation
import CoreData
import SwiftData
import SwiftUI

/// Karte mit den Wegen der letzten 30 erfassten Tage, Wetter und Aufnahme-Knopf.
struct MapOverviewView: View {
    @Environment(\.motionPolicy) private var motion
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppSettings.weatherEnabledKey) private var weatherEnabled = true
    @AppStorage(AppSettings.mapWeatherKey) private var showMapWeather = true
    @State private var weather = LiveWeatherModel()
    @State private var showWeather = false
    private let recorder = LocationRecorder.shared

    @State private var heatEnabled = false
    @State private var totals: StatsRollup?
    @State private var dataRevision = UUID()
    private struct SelectionKey: Equatable {
        let ids: [PersistentIdentifier]
        let revision: UUID
        let busy: Bool
    }
    @State private var fitRequest = 0
    @State private var heat: HeatmapIndex?
    @State private var heatRevision: UUID?
    @State private var heatMessage: String?
    @State private var unreadableGeometry = 0
    @State private var totalsFailed = false
    @State private var controlsHeight: CGFloat = 155
    private struct HeatRequest: Equatable { let keys:[HeatSourceKey]; let revision:UUID }
    private struct HeatSourceKey: Equatable {
        let id:PersistentIdentifier
        let count:Int
        let start:Date?
        let end:Date?
        let meters:Double
    }
    @State private var options = false
    @State private var period = 0
    @State private var anchor = Date.now
    @AppStorage("overview.tracks") private var showTracks = true
    @AppStorage("overview.estimatedTracks") private var showEstimated = true
    @AppStorage("overview.visits") private var showVisits = true
    @AppStorage(AppSettings.mapStyleKey) private var style = MapStyle.terrain
    @AppStorage(AppSettings.contoursKey) private var contours = true
    private var de: Bool { Locale.current.language.languageCode == .german }

    private var bounds: Range<Date>? {
        let cal = Calendar.current
        if period == 0 { return nil }
        if period < 0 {
            guard let span = cal.dateInterval(of: period == -1 ? .day : .month, for: anchor) else { return nil }
            return span.start..<span.end
        }
        let today = cal.startOfDay(for: .now)
        guard let start = cal.date(byAdding: .day, value: 1-period, to: today),
              let end = cal.date(byAdding: .day, value: 1, to: today) else { return nil }
        return start..<end
    }

    var body: some View {
        let range = bounds
        let recent = range.map { span in days.filter { span.contains($0.date) } } ?? Array(days.prefix(30))
        let actual = range ?? recent.last.flatMap { first in
            Calendar.current.date(byAdding: .day, value: 1, to: recent.first?.date ?? first.date).map { first.date..<$0 }
        }
        let resetting = DataResetCoordinator.shared.busy
        let selection = SelectionKey(ids:recent.map(\.persistentModelID),revision:dataRevision,busy:ImportCoordinator.shared.busy || resetting)
        let label = actual.map { HistoryFilter(interval: $0).caption } ?? (de ? "Keine Daten" : "No data")
        let heatDays = heatEnabled ? recent.map(\.persistentModelID) : nil
        let heatKey = heatEnabled && !selection.busy ? recent.flatMap { day in
            (day.tracks ?? []).filter { !$0.isGoogleActivity }.map {
                HeatSourceKey(id:$0.persistentModelID,count:$0.pointCount,start:$0.startDate,end:$0.endDate,
                              meters:$0.distanceMeters.isFinite ? $0.distanceMeters : 0)
            }
        } : nil
        let layer = heatEnabled && !resetting ? heat : nil
        let importing = ImportCoordinator.shared.busy
        // Only the map extends under the tab bar. Controls keep the safe layout.
        GeometryReader { _ in
            TerrainMapView(
                tracks: showTracks && !importing && !resetting ? recent.flatMap(\.displayTracks).filter { showEstimated || !$0.isGoogleActivity } : [],
                visits: showVisits && !importing && !resetting ? recent.flatMap { $0.visits ?? [] } : [],
                livePoints: recorder.points,
                showsUserLocation: recorder.isRecording,
                bottomPadding: controlsHeight + (recorder.isRecording ? 110 : 40),
                heatmap: layer,
                heatRevision: layer == nil ? nil : heatRevision,
                contentRevision: dataRevision,
                onGeometryIssue: { unreadableGeometry = $0 },
                deferContentUpdates:importing,
                fitRequest:fitRequest,
                attributionInset: controlsHeight + (recorder.isRecording ? 98 : 20),
                onRegionChange: { OfflineAreaStore.shared.visibleRect = $0 }
            )
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .onReceive(NotificationCenter.default.publisher(for:ModelContext.didSave).receive(on:RunLoop.main)) { _ in
            if !ImportCoordinator.shared.busy && !DataResetCoordinator.shared.busy { dataRevision = UUID() }
        }
        .onReceive(NotificationCenter.default.publisher(for:.NSPersistentStoreRemoteChange).receive(on:RunLoop.main)) { _ in dataRevision = UUID() }
        .task(id:selection) {
            totals = nil; totalsFailed = false; unreadableGeometry = 0
            guard !selection.busy else { return }
            do {
                let value = try await StatsModel.checkedSelection(container:context.container,ids:Set(selection.ids))
                try Task.checkCancellation()
                totals = value
            } catch { if !Task.isCancelled { totalsFailed = true } }
        }
        .onChange(of:resetting) { _, busy in if !busy { dataRevision = UUID() } }
        .task(id:heatKey.map { HeatRequest(keys:$0,revision:dataRevision) }) {
            if resetting { heat = nil; heatMessage = nil; return }
            if ImportCoordinator.shared.busy && heatEnabled { return }
            heat = nil
            heatMessage = nil
            guard let heatDays else { return }
            do {
                let index = try await HeatmapView.load(context.container, year:nil, days:heatDays)
                try Task.checkCancellation()
                if index.count > 0 {
                    heatRevision = UUID()
                    heat = index
                } else {
                    heatMessage = de ? "Keine GPS-Spuren im Zeitraum" : "No GPS paths in this period"
                }
            } catch {
                if !Task.isCancelled { heatMessage = de ? "Heatmap nicht verfügbar" : "Heatmap unavailable" }
            }
        }
        .toolbarBackground(.hidden, for: .tabBar)
        .overlay(alignment: .topLeading) {
            if weatherEnabled && showMapWeather {
                MapWeatherChip(model: weather) { showWeather = true }
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.top, Theme.Spacing.s)
            }
        }
        .overlay(alignment: .topTrailing) {
            VStack(spacing:8) {
                Button { fitRequest += 1 } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size:19,weight:.semibold))
                        .foregroundStyle(MapChrome.ink(colorScheme))
                        .frame(width:48,height:48)
                        .mapChrome(in:.circle)
                }
                .disabled(importing || recorder.isRecording || (heatEnabled && heat == nil))
                .accessibilityLabel("Karteninhalt einpassen")
                Button { options = true } label: {
                    Image(systemName:"square.3.layers.3d")
                        .font(.system(size:19,weight:.semibold))
                        .foregroundStyle(MapChrome.ink(colorScheme))
                        .frame(width:48,height:48)
                        .mapChrome(in:.circle)
                }
                .disabled(importing)
                .accessibilityLabel(de ? "Zeitraum und Ebenen" : "Period and layers")
            }
            .buttonStyle(MotionPressStyle())
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.s)
        }
        .overlay(alignment: .bottomLeading) {
            VStack(alignment:.leading,spacing:8) {
                // Always visible above the map summary, independently of weather.
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:8) { mapChatButton; mapHeatButton }
                    VStack(alignment:.leading,spacing:8) { mapChatButton; mapHeatButton }
                }
                Button { options = true } label: {
                    VStack(alignment:.leading,spacing:7) {
                        HStack(spacing:6) {
                            Image(systemName:heatEnabled ? "flame.fill" : "calendar")
                                .foregroundStyle(heatEnabled ? MapChrome.heat(colorScheme) : MapChrome.muted(colorScheme))
                            Text(heatEnabled ? (heatMessage ?? (heat == nil ? (de ? "Heatmap lädt …" : "Loading heatmap …") : "Heatmap")) : (de ? "Zeitraum" : "Period"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(MapChrome.ink(colorScheme))
                            Spacer(minLength:4)
                            Image(systemName:"chevron.up.chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(MapChrome.muted(colorScheme))
                        }
                        if heatEnabled, let heat, heat.count > 0 {
                            HeatmapLegend()
                            Text(String(heat.count) + (de ? " GPS-Wege" : " GPS tracks"))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(MapChrome.muted(colorScheme))
                        }
                        Text(label)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(MapChrome.ink(colorScheme))
                            .fixedSize(horizontal:false,vertical:true)
                        if importing { Text(de ? "Kartendaten nach Import aktualisiert" : "Map data refreshes after import").font(.caption2).foregroundStyle(MapChrome.muted(colorScheme)) }
                        Text(String(totals?.days.count ?? recent.count) + (de ? " Tage · " : " days · ") + (totals?.measuredMeters.map { Formatting.distance($0) } ?? "—"))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(MapChrome.ink(colorScheme))
                        Text(totalsFailed ? LocalizedStringKey("Strecke nicht verfügbar") : (totals == nil ? LocalizedStringKey("Strecke wird geprüft") : LocalizedStringKey("Geprüfte Streckensumme"))).font(.caption2).foregroundStyle(MapChrome.muted(colorScheme))
                        if unreadableGeometry > 0 {
                            Label(de ? "\(unreadableGeometry) Wege nicht lesbar" : "\(unreadableGeometry) unreadable tracks",systemImage:"exclamationmark.triangle")
                                .font(.caption2).foregroundStyle(MapChrome.muted(colorScheme))
                        }
                    }
                    .frame(maxWidth:220,alignment:.leading)
                    .padding(12)
                    .mapChrome(in:.rect(cornerRadius:20))
                }
                .buttonStyle(MotionPressStyle())
                .disabled(importing)
                .accessibilityHint(de ? "Zeitraum und Kartenebenen ändern" : "Change period and map layers")
            }
            .onGeometryChange(for:CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
            .padding(.leading, 14)
            .padding(.trailing, 96)
            .padding(.bottom, recorder.isRecording ? 98 : 20)
        }
        .sheet(isPresented: $options) {
            NavigationStack {
                Form {
                    Section {
                        Picker(de ? "Zeitraum" : "Period", selection: $period) {
                            Text(de ? "Letzte 30 Datentage" : "Last 30 recorded days").tag(0)
                            Text(de ? "Heute" : "Today").tag(1)
                            Text(de ? "Letzte 7 Tage" : "Last 7 days").tag(7)
                            Text(de ? "Letzte 30 Tage" : "Last 30 days").tag(30)
                            Text(de ? "Kalendertag" : "Calendar day").tag(-1)
                            Text(de ? "Kalendermonat" : "Calendar month").tag(-2)
                        }
                        if period < 0 {
                            DatePicker(de ? "Datum" : "Date", selection: $anchor, displayedComponents: .date)
                        }
                        if let actual {
                            NavigationLink {
                                HistoryMapResult(filter: HistoryFilter(interval: actual))
                            } label: { Text(label) }
                        }
                    }
                    Section(de ? "Ebenen" : "Layers") {
                        Picker(de ? "Kartenstil" : "Map style", selection: $style) {
                            ForEach(MapStyle.allCases) { item in Text(item.title).tag(item) }
                        }
                        Toggle("Heatmap",isOn:$heatEnabled)
                        Toggle(de ? "Strecken" : "Tracks", isOn: $showTracks).disabled(heatEnabled)
                        Toggle(de ? "Start–Ziel-Verbindungen" : "Endpoint connections",isOn:$showEstimated)
                            .disabled(heatEnabled || !showTracks)
                        Text(de ? "Gestrichelte Verbindungen zeigen nur bekannte Start- und Zielpunkte, keine aufgezeichneten Straßenverläufe." : "Dashed connections only show known endpoints, not recorded road paths.")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle(de ? "Aufenthalte und Wegpunkte" : "Visits and waypoints", isOn: $showVisits)
                        Toggle("Höhenlinien auf der Karte", isOn: $contours).disabled(heat != nil)
                        if weatherEnabled { Toggle(de ? "Aktuelles Wetter" : "Current weather", isOn: $showMapWeather) }
                    }
                    NavigationLink {
                        OfflineAreasView(rect: OfflineAreaStore.shared.visibleRect)
                    } label: { Label("Gebiet offline laden", systemImage: "arrow.down.circle") }
                }
                .navigationTitle(de ? "Karte" : "Map")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(de ? "Fertig" : "Done") { options = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .overlay(alignment: .bottomTrailing) {
            RecordControl(recorder: recorder)
                .padding(Theme.Spacing.l)
        }
        .sheet(isPresented: $showWeather) {
            LiveWeatherSheet(model: weather, fallback: fallbackLocation)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("Aufnahme", isPresented: Binding(
            get: { recorder.message != nil },
            set: { if !$0 { recorder.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(recorder.message ?? "")
        }
        .task(id:ImportCoordinator.shared.busy) {
            if !ImportCoordinator.shared.busy && !AppSettings.uiTestMode { await recorder.recoverDraft(in:context) }
        }
        .task(id: weatherEnabled && showMapWeather) {
            guard weatherEnabled && showMapWeather else { return }
            await weather.refresh(fallback: fallbackLocation)
        }
    }

    private var mapChatButton: some View {
        Button { AppNavigation.shared.ask() } label: {
            Label(de ? "KI-Chat" : "AI chat",systemImage:"sparkles")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(MapChrome.actionInk(colorScheme))
                .padding(.horizontal,16)
                .frame(minHeight:48)
                .background(MapChrome.action(colorScheme),in:.capsule)
        }
        .buttonStyle(MotionPressStyle())
        .accessibilityLabel("Frag deine Wege")
    }

    private var mapHeatButton: some View {
        Button { heatEnabled.toggle() } label: {
            HStack(spacing:5) {
                if heatEnabled && heat == nil && heatMessage == nil {
                    if motion.level >= .balanced { ProgressView().accessibilityHidden(true) }
                    else { Image(systemName: "hourglass").accessibilityHidden(true) }
                }
                else { Image(systemName:heatEnabled ? "flame.fill" : "flame").motionSymbol(heatEnabled, policy: motion) }
                Text("Heatmap")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(heatEnabled ? MapChrome.heat(colorScheme) : MapChrome.ink(colorScheme))
            .padding(.horizontal,16)
            .frame(minHeight:48)
            .mapChrome(in:.capsule)
            .overlay { Capsule().strokeBorder(heatEnabled ? MapChrome.heat(colorScheme).opacity(0.75) : .clear,lineWidth:1.5) }
        }
        .buttonStyle(MotionPressStyle())
        .motionFeedback(.selection, trigger: heatEnabled, enabled: motion.haptics)
        .disabled(ImportCoordinator.shared.busy)
        .accessibilityLabel("Heatmap")
        .accessibilityAddTraits(heatEnabled ? .isSelected : [])
        .accessibilityValue(heatEnabled && heat == nil && heatMessage == nil ? Text("Heatmap lädt …") : Text(heatEnabled ? "Aktiv" : "Inaktiv"))
    }

    /// Ohne Standortfreigabe: letzter bekannter Punkt aus den Daten.
    private var fallbackLocation: CLLocation? {
        for day in days.prefix(7) {
            if let location = DayWeatherService.representativeLocation(of: day) { return location }
        }
        return nil
    }
}
