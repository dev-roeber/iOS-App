#if canImport(SwiftUI)
import SwiftUI
import CoreLocation
import LocationHistoryConsumer
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(Charts)
import Charts
#endif

public struct AppInsightsContentView: View {
    private struct RefreshInput: Equatable {
        let insights: ExportInsights
        let summaries: [DaySummary]
        let allSummaries: [DaySummary]
        let range: HistoryDateRangeFilter
        let locale: Locale
    }

    private enum HistoryMetric: String, CaseIterable {
        case cumulative = "Cumulative distance"
        case coverage = "Active days per month"
        case points = "Recorded route points"
        case monthlyDistance = "Monthly distance"
    }

    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    let insights: ExportInsights
    let daySummaries: [DaySummary]
    /// Summaries from the original import covering the preceding comparison period.
    /// May contain the full unfiltered history or only the prior period.
    let allDaySummaries: [DaySummary]
    let activeFilterDescriptions: [String]
    let onDrilldown: ((InsightsDrilldownAction) -> Void)?
    /// Optional session content used to render the cross-app Hero-Map at the top
    /// of the Insights screen on iPhone (compact). Pass `session.content` from the
    /// router; nil falls back to a no-hero layout (used in tests / unit previews).
    let heroContent: AppSessionContent?
    /// Optional projected query filter combined into the Hero-Map. Use the same
    /// projected filter that produces `daySummaries` so the map shows exactly
    /// the routes the rest of the screen analyses.
    let heroQueryFilter: AppExportQueryFilter?
    /// Compact width-class flag. When `true`, the Hero-Map workspace (map +
    /// filter strip) is pinned via `safeAreaInset(.top)` matching the Days /
    /// Overview / Live treatment. iPad / regular layouts keep the legacy stack.
    let heroEnabled: Bool
    @Binding private var rangeFilter: HistoryDateRangeFilter

    @State private var activityMetric: ActivityMetric = .count
    @State private var topDayMetric: InsightsTopDayMetric = .events
    @State private var trendMetric: InsightsTrendMetric = .distance
    @State private var weekdayMetric: InsightsWeekdayMetric = .events
    @State private var periodMetric: InsightsPeriodMetric = .events
    @State private var surfaceMode: InsightsSurfaceMode = .overview
    @State private var pendingDrilldownTitle = ""
    @State private var pendingDrilldownTargets: [InsightsDrilldownTarget] = []
    @State private var shareSheetPayload: InsightsRenderedSharePayload?
    @State private var shareError: String?
    @State private var derivedModel: InsightsStatisticsSnapshot?
    @State private var completedInput: RefreshInput?
    @State private var historyMetric: HistoryMetric = .cumulative
    @State private var selectedHistoryMonth: String?
    @State private var selectedDistanceMonth: String?
    @State private var selectedDistanceDay: String?
    @State private var showAllMonthlyRows = false
    // Phase 3b: Insights-Hero-Map multi-layer overlay state.
    // These flags drive the LiveLayerPanel shown as a top-leading overlay on
    // the hero map. They are display-only today (mirroring the Live tab's
    // initial multi-layer pass) — the Overview tracks map currently renders
    // by activity colour regardless of these toggles. Wiring the panel state
    // here keeps the visual pattern identical across Live / Tage / Einblicke
    // / Karte without changing track rendering semantics in this phase.
    @State private var insightsShowWeatherLayer: Bool = false
    @State private var insightsShowElevationLayer: Bool = false
    @State private var insightsMapHeaderState = LHMapHeaderState(
        visibility: .compact,
        compactHeight: LHHeroMapLayout.compactHeight,
        expandedHeight: LHHeroMapLayout.expandedHeight,
        isSticky: true
    )
    /// Insights-Hero-Map-Camera-Controller — gibt dem rechten Floating-
    /// Control-Stack (compass / + / − / target) Zugriff auf die gleiche
    /// `MapCameraPosition`, die der MapLayerMenu-fitToData nutzt. Eigene
    /// Instanz pro Insights-View; Lifecycle ueber `onAppear`/`onDisappear`
    /// im `AppOverviewTracksMapView`.
    @StateObject private var insightsHeroMapCamera = AppDayMapCameraController()

    public init(
        insights: ExportInsights,
        daySummaries: [DaySummary] = [],
        allDaySummaries: [DaySummary] = [],
        rangeFilter: Binding<HistoryDateRangeFilter> = .constant(.default),
        activeFilterDescriptions: [String]? = nil,
        onDrilldown: ((InsightsDrilldownAction) -> Void)? = nil,
        heroContent: AppSessionContent? = nil,
        heroQueryFilter: AppExportQueryFilter? = nil,
        heroEnabled: Bool = false
    ) {
        self.insights = insights
        self.daySummaries = daySummaries
        self.allDaySummaries = allDaySummaries
        self.activeFilterDescriptions = activeFilterDescriptions ?? insights.activeFilterDescriptions
        self.onDrilldown = onDrilldown
        self.heroContent = heroContent
        self.heroQueryFilter = heroQueryFilter
        self.heroEnabled = heroEnabled
        self._rangeFilter = rangeFilter
    }

    private enum InsightsSurfaceMode: String, CaseIterable {
        case overview = "Overview"
        case patterns = "Patterns"
        case breakdowns = "Breakdowns"
    }

    private var refreshInput: RefreshInput {
        RefreshInput(insights: insights, summaries: daySummaries, allSummaries: allDaySummaries,
                     range: rangeFilter, locale: preferences.appLocale)
    }

    private var modelReady: Bool { derivedModel != nil && completedInput == refreshInput }
    private var trendItems: [InsightsMonthlyTrendItem] { derivedModel?.trendItems ?? [] }
    private var availableWeekdayMetrics: [InsightsWeekdayMetric] { derivedModel?.availableWeekdayMetrics ?? [] }
    private var weekdayStats: [InsightsWeekdayMetricStat] { derivedModel?.weekdayStatsByMetric[weekdayMetric] ?? [] }
    private var availablePeriodMetrics: [InsightsPeriodMetric] { derivedModel?.availablePeriodMetrics ?? [] }
    private var availableTopDayMetrics: [InsightsTopDayMetric] { derivedModel?.availableTopDayMetrics ?? [] }
    private var topDays: [DaySummary] { derivedModel?.topDaysByMetric[topDayMetric] ?? [] }
    private var highlightItems: [InsightsHighlightItem] { buildHighlightItems() }
    private var streakStat: InsightsStreakStat { derivedModel?.streakStat ?? InsightsStreakPresentation.streak(from: []) }
    private var periodComparisonStat: InsightsPeriodComparisonStat? { derivedModel?.periodComparisonStat }

    private var hasAnyMeaningfulInsightSection: Bool {
        !daySummaries.isEmpty &&
        (
            daySummaries.contains(where: { $0.totalPathDistanceM > 0 }) ||
            !insights.activityBreakdown.isEmpty ||
            !insights.visitTypeBreakdown.isEmpty ||
            !insights.periodBreakdown.isEmpty ||
            !highlightItems.isEmpty
        )
    }

    public var body: some View {
        let requested = refreshInput
        Group {
            if daySummaries.isEmpty {
                insightsFullEmptyState
            } else if heroEnabled {
                // Phase B-3 (Train F.7): scaffolded layout on iOS 26+.
                // The legacy `heroLoadedBody` stays as the iOS-17/25 fallback
                // and as a one-line revert path.
                if #available(iOS 26.0, *) {
                    scaffoldedInsightsLayout
                } else {
                    heroLoadedBody
                }
            } else {
                loadedBody
            }
        }
        .task(id: requested) {
            guard !requested.summaries.isEmpty, completedInput != requested else { return }
            await refreshDerivedModel(for: requested)
        }
    }

    // MARK: - Phase B-3 (Train F.7): Scaffolded Insights Layout (iOS 26+)
    //
    // Mounts `LHMapFirstPageScaffold` with the existing `insightsHeroMap`
    // as the map slot and the existing `insightsHeroFilterPanel` plus
    // `insightsBodyContent` inside an `LHGlassBottomSheetDashboard`.
    //
    // Floating chrome slot is intentionally an `EmptyView()` because
    // `insightsHeroMap` (via `LHCollapsibleMapHeader` + the F.5-finish
    // additions) already embeds its own `LiveLayerPanel` and
    // `DayDetailControlStack` overlays. Mounting another
    // `LHMapFloatingChrome` would double the affordances — documented
    // exception in the F.7 Phase B-3 entry of CHANGELOG.md.
    //
    // SurfaceMode / RangeFilter / Drilldown / Share / Chart semantics are
    // 1:1 reused from `heroLoadedBody` via the same side-effect modifiers.

    @available(iOS 26.0, *)
    @ViewBuilder
    private var scaffoldedInsightsLayout: some View {
        let bottomSafe = lhDeviceBottomSafeInset()
        let clearance = LHMapBase.bottomSheetTabBarClearance(
            deviceBottomSafeInset: bottomSafe
        )
        LHMapFirstPageScaffold(
            topSafeInset: lhDeviceTopSafeInset(),
            bottomSafeInset: bottomSafe,
            sheetBottomClearance: clearance
        ) {
            // B-5.5 Visual Hardening: direkt `AppOverviewTracksMapView`
            // statt `LHCollapsibleMapHeader`-Wrapper. Der Collapsible-
            // Header haelt eine eigene compact-/expanded-Hoehe + Color-
            // BG, was im Scaffold zu einer sichtbaren grauen Lucke
            // zwischen Karte und Sheet fuehrte. Direktes Mount fuellt
            // den Map-Slot edge-to-edge.
            scaffoldedInsightsMapContent
        } floatingChrome: {
            EmptyView()
        } sheet: {
            LHGlassBottomSheetDashboard(
                detents: .insights,
                initialDetent: .medium,
                bottomClearance: clearance,
                topSafeInset: lhDeviceTopSafeInset(),
                accessibilityPrefix: "insights.scaffold.sheet"
            ) {
                scaffoldedInsightsSheetHeader
            } body: {
                scaffoldedInsightsSheetBody
            }
        }
        .confirmationDialog(
            pendingDrilldownTitle,
            isPresented: Binding(
                get: { !pendingDrilldownTargets.isEmpty },
                set: { if !$0 { pendingDrilldownTargets = [] } }
            ),
            titleVisibility: .visible
        ) {
            ForEach(pendingDrilldownTargets) { target in
                Button(t(target.label)) {
                    pendingDrilldownTargets = []
                    onDrilldown?(target.action)
                }
            }
            Button(t("Cancel"), role: .cancel) {
                pendingDrilldownTargets = []
            }
        } message: {
            Text(t("Choose where to continue with this insight."))
        }
        .sheet(item: $shareSheetPayload) { payload in
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    Text(payload.title)
                        .font(.headline)
                    Text(payload.filename)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ShareLink(item: payload.url) {
                        Label(t("Share Chart"), systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("insights.share.chart")
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
                .padding()
                .navigationTitle(t("Share"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t("Done")) {
                            shareSheetPayload = nil
                        }
                    }
                }
            }
        }
        .alert(
            t("Share Failed"),
            isPresented: Binding(
                get: { shareError != nil },
                set: { if !$0 { shareError = nil } }
            )
        ) {
            Button(t("OK"), role: .cancel) {
                shareError = nil
            }
            .accessibilityIdentifier("insights.shareFailed.ok")
        } message: {
            Text(shareError ?? "")
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var scaffoldedInsightsMapContent: some View {
        if !modelReady {
            insightsMapLoading
        } else if #available(macOS 14.0, *) {
            AppOverviewTracksMapView(
                daySummaries: daySummaries,
                content: heroContent,
                queryFilter: heroQueryFilter,
                fixedHeight: nil,
                showsFullscreenControl: false,
                mapControlTopPadding: lhDeviceTopSafeInset()
                    + LHMapBase.floatingControlTopGap,
                cameraController: insightsHeroMapCamera
            )
            .overlay(alignment: .top) {
                LGGlassEffectGroup(spacing: 8) {
                    HStack(alignment: .top, spacing: 0) {
                        insightsHeroLayerPanel
                            .padding(.leading, LHMapBase.floatingControlSideInset)
                        Spacer(minLength: 0)
                        DayDetailControlStack(
                            onFitToData: { insightsHeroMapCamera.fitToData?() },
                            onZoomIn:    { insightsHeroMapCamera.adjustZoom?(0.5) },
                            onZoomOut:   { insightsHeroMapCamera.adjustZoom?(2.0) },
                            compassLabel: t("Fit to Data"),
                            zoomInLabel:  t("Zoom in"),
                            zoomOutLabel: t("Zoom out"),
                            fitLabel:     t("Fit to Data")
                        )
                        .padding(.trailing, LHMapBase.floatingControlSideInset)
                        .accessibilityIdentifier("insights.scaffold.map.controlStack")
                    }
                    .padding(.top, LHMapBase.floatingControlTopInset(deviceTopSafeInset: lhDeviceTopSafeInset()))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("insights.scaffold.map")
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var scaffoldedInsightsSheetHeader: some View {
        // Phase D-0: mapGlass-Tokens fuer Sheet-Caption + Headline.
        VStack(alignment: .leading, spacing: 2) {
            Text(t("INSIGHTS"))
                .font(.caption2.weight(.heavy))
                .tracking(0.7)
                .foregroundStyle(LH2GPXTheme.LiquidGlass.mapGlassCaptionText)
            Text(t("Insights"))
                .font(.title3.weight(.bold))
                .foregroundStyle(LH2GPXTheme.LiquidGlass.mapGlassPrimaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var scaffoldedInsightsSheetBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            insightsHeroFilterPanel
            insightsBodyContent(isLandscape: verticalSizeClass == .compact)
        }
        .accessibilityIdentifier("insights.scaffold.sheet.body")
    }

    /// Compact-width body wrapped in the cross-app Hero-Map workspace.
    /// Map is pinned to the top via `safeAreaInset(.top)`; the inner ScrollView
    /// of `loadedBody` is replaced by an outer ScrollView that owns the
    /// `ignoresSafeArea(.top)` layout so the map fills the status-bar region
    /// edge-to-edge — identical to the Overview / Days / Live treatment.
    @ViewBuilder
    private var heroLoadedBody: some View {
        ScrollView {
            // Prompt 06 LANDSCAPE §A6: in compact-vertical (iPhone landscape)
            // run the two-column charts/KPIs layout the legacy loadedBody used
            // to gate on width>600 only. The Hero path is the live one in
            // LGTabContainerView so we have to wire the size class here too.
            insightsBodyContent(isLandscape: verticalSizeClass == .compact)
        }
        .scrollContentBackground(.hidden)
        .background(Color(.systemBackground))
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                insightsHeroMap
                insightsHeroFilterPanel
            }
            .background(Color(.systemBackground))
        }
        .ignoresSafeArea(edges: .top)
        .confirmationDialog(
            pendingDrilldownTitle,
            isPresented: Binding(
                get: { !pendingDrilldownTargets.isEmpty },
                set: { if !$0 { pendingDrilldownTargets = [] } }
            ),
            titleVisibility: .visible
        ) {
            ForEach(pendingDrilldownTargets) { target in
                Button(t(target.label)) {
                    pendingDrilldownTargets = []
                    onDrilldown?(target.action)
                }
            }
            Button(t("Cancel"), role: .cancel) {
                pendingDrilldownTargets = []
            }
        } message: {
            Text(t("Choose where to continue with this insight."))
        }
        .sheet(item: $shareSheetPayload) { payload in
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    Text(payload.title)
                        .font(.headline)
                    Text(payload.filename)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ShareLink(item: payload.url) {
                        Label(t("Share Chart"), systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("insights.share.chart")
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
                .padding()
                .navigationTitle(t("Share"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t("Done")) {
                            shareSheetPayload = nil
                        }
                    }
                }
            }
        }
        .alert(
            t("Share Failed"),
            isPresented: Binding(
                get: { shareError != nil },
                set: { if !$0 { shareError = nil } }
            )
        ) {
            Button(t("OK"), role: .cancel) {
                shareError = nil
            }
            .accessibilityIdentifier("insights.shareFailed.ok")
        } message: {
            Text(shareError ?? "")
        }
    }

    private var insightsMapLoading: some View {
        ProgressView(t("Preparing map"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LH2GPXTheme.card)
    }

    /// Edge-to-edge tracks Hero-Map. Reuses `AppOverviewTracksMapView` so the
    /// route rendering and viewport-aware overlay simplification stay identical
    /// to Overview / Days. Map controls go vertical and land BELOW the
    /// LHCollapsibleMapHeader chevron via the shared layout offset.
    ///
    /// Phase 3b: a top-leading `LiveLayerPanel` overlay is added so the
    /// Standard / Tempo / Höhe / Wetter layer affordance matches the Live
    /// tab. The top-trailing `MapLayerMenu` (provided by
    /// `AppOverviewTracksMapView`) keeps the unified map-style / palette
    /// trigger. KPI tiles below the map are not touched.
    @ViewBuilder
    private var insightsHeroMap: some View {
        LHCollapsibleMapHeader(
            state: $insightsMapHeaderState,
            language: preferences.appLanguage,
            overlayControls: true,
            persistenceKey: LHMapHeightPersistenceKey.insights,
            safeAreaTopInset: lhDeviceTopSafeInset()
        ) {
            if !modelReady {
                insightsMapLoading
            } else if #available(iOS 17.0, macOS 14.0, *) {
                AppOverviewTracksMapView(
                    daySummaries: daySummaries,
                    content: heroContent,
                    queryFilter: heroQueryFilter,
                    fixedHeight: nil,
                    showsFullscreenControl: false,
                    mapControlTopPadding: lhDeviceTopSafeInset() + LHHeroMapLayout.mapControlTopOffset,
                    cameraController: insightsHeroMapCamera
                )
                .overlay(alignment: .top) {
                    LGGlassEffectGroup(spacing: 8) {
                        HStack(alignment: .top, spacing: 0) {
                            insightsHeroLayerPanel
                                .padding(.leading, LHMapBase.floatingControlSideInset)
                            Spacer(minLength: 0)
                            DayDetailControlStack(
                                onFitToData: { insightsHeroMapCamera.fitToData?() },
                                onZoomIn:    { insightsHeroMapCamera.adjustZoom?(0.5) },
                                onZoomOut:   { insightsHeroMapCamera.adjustZoom?(2.0) },
                                compassLabel: t("Fit to Data"),
                                zoomInLabel:  t("Zoom in"),
                                zoomOutLabel: t("Zoom out"),
                                fitLabel:     t("Fit to Data")
                            )
                            .padding(.trailing, LHMapBase.floatingControlSideInset)
                            .accessibilityIdentifier("insights.map.controlStack")
                        }
                        .padding(.top, lhDeviceTopSafeInset() + LHHeroMapLayout.mapControlTopOffset)
                    }
                }
            }
        }
        .accessibilityIdentifier("insights.map.header")
    }

    /// Top-leading multi-layer panel, mirrors Live's `LiveLayerPanel`.
    /// Standard / Tempo bind to the shared `preferences.mapTrackColorMode`;
    /// Höhe / Wetter remain local display flags (the Insights tracks map
    /// does not render elevation/weather overlays yet — same situation as
    /// the Live tab's initial multi-layer pass).
    @available(iOS 17.0, macOS 14.0, *)
    @ViewBuilder
    private var insightsHeroLayerPanel: some View {
        LiveLayerPanel(
            selected: $preferences.mapTrackColorMode,
            showWeather: $insightsShowWeatherLayer,
            showElevation: $insightsShowElevationLayer,
            layersLabel: insightsLayersPanelLabel
        )
        .accessibilityIdentifier("insights.map.layerPanel")
    }

    /// "LAYERS n/4" label — same shape as the Live tab so users see
    /// matching affordances across tabs.
    private var insightsLayersPanelLabel: String {
        let standardActive = preferences.mapTrackColorMode != .speed
        let speedActive = preferences.mapTrackColorMode == .speed
        let count =
            (standardActive ? 1 : 0)
            + (speedActive ? 1 : 0)
            + (insightsShowElevationLayer ? 1 : 0)
            + (insightsShowWeatherLayer ? 1 : 0)
        return LHMapBase.layersBadge(localizedLayersWord: t("LAYERS"), activeCount: count)
    }

    /// Compact filter strip pinned directly under the Hero-Map. Mirrors the
    /// Overview hero filter so the user can re-scope the active range without
    /// scrolling down to `AppHistoryDateRangeControl`.
    @ViewBuilder
    private var insightsHeroFilterPanel: some View {
        VStack(spacing: 6) {
            Text(t("Insights"))
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)

            // Phase D-1: Aktiver Kontext (Zeitraum + Surface-Mode) ist
            // immer sichtbar, damit der User nicht raten muss, welche
            // Datenscheibe gerade auf dem Sheet liegt. Reine UI-
            // Anzeige — keine Datenlogik wird hier veraendert, und ein
            // SurfaceMode-Wechsel laesst den rangeFilter unangetastet.
            insightsContextStatusLine
                .padding(.bottom, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    insightsHeroRangeChip(.last7Days, identifier: "insights.hero.range.last7Days")
                    insightsHeroRangeChip(.last30Days, identifier: "insights.hero.range.last30Days")
                    insightsHeroRangeChip(.last90Days, identifier: "insights.hero.range.last90Days")
                    insightsHeroRangeChip(.thisYear, identifier: "insights.hero.range.thisYear")
                    if rangeFilter.isActive {
                        Button(t("Reset")) {
                            rangeFilter.reset()
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(LH2GPXTheme.primaryBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(LH2GPXTheme.elevatedCard)
                        .clipShape(Capsule())
                        .accessibilityIdentifier("insights.hero.range.reset")
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    /// Phase D-1: persistente Status-Zeile im Insights-Sheet, die den
    /// aktiven Zeitraum und SurfaceMode klar kommuniziert. Bewusst rein
    /// anzeigend — keine Reset-/Switch-Logik, die hier heimlich greifen
    /// koennte. Tap-/Drilldown-Verhalten bleibt unveraendert.
    @ViewBuilder
    private var insightsContextStatusLine: some View {
        HStack(spacing: 8) {
            Label {
                Text("\(t("Range active")): \(t(rangeFilter.preset.title))")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            } icon: {
                Image(systemName: "calendar")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(LH2GPXTheme.primaryBlue)
            }
            .accessibilityIdentifier("insights.context.range")

            Spacer(minLength: 6)

            Label {
                Text("\(t("Mode")): \(t(surfaceMode.rawValue))")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            } icon: {
                Image(systemName: "chart.xyaxis.line")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(LH2GPXTheme.insightPurple)
            }
            .accessibilityIdentifier("insights.context.mode")
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(LH2GPXTheme.chipBackground, in: Capsule())
        .accessibilityIdentifier("insights.context.statusLine")
        .accessibilityElement(children: .combine)
    }

    private func insightsHeroRangeChip(
        _ preset: HistoryDateRangePreset,
        identifier: String
    ) -> some View {
        LHFilterChip(
            title: t(preset.title),
            systemImage: "calendar",
            isActive: rangeFilter.preset == preset
        ) {
            rangeFilter.preset = preset
        }
        .accessibilityIdentifier(identifier)
    }

    /// Common scroll-content body shared by both `loadedBody` and `heroLoadedBody`.
    /// Excludes the outer ScrollView so the caller can either provide its own
    /// (Hero pattern) or the legacy GeometryReader-driven layout.
    @ViewBuilder
    private func insightsBodyContent(isLandscape: Bool) -> some View {
        let twoColumnGrid: [GridItem] = [GridItem(.flexible()), GridItem(.flexible())]
        let oneColumnGrid: [GridItem] = [GridItem(.flexible())]
        LazyVStack(alignment: .leading, spacing: 22) {
            if modelReady { headerSection }
            if !heroEnabled {
                AppHistoryDateRangeControl(filter: $rangeFilter)
                    .accessibilityIdentifier("insights.range")
            }
            if !modelReady {
                ProgressView(t("Preparing charts"))
                    .frame(maxWidth: .infinity, minHeight: 140)
                    .accessibilityIdentifier("insights.derived.loading")
            } else {
            if !hasAnyMeaningfulInsightSection {
                insightsEmptyCard(
                    title: t("Limited Insight Data"),
                    message: t("The import loaded correctly, but it does not contain enough structured data for the current insight views yet."),
                    systemImage: "chart.bar.xaxis"
                )
            }
            insightsLayerCards
            Picker("", selection: $surfaceMode) {
                ForEach(InsightsSurfaceMode.allCases, id: \.self) { mode in
                    Text(t(mode.rawValue)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("insights.surface.picker")
            if isLandscape {
                LazyVGrid(columns: twoColumnGrid, alignment: .leading, spacing: 16) {
                    insightsModeContent
                }
            } else {
                LazyVGrid(columns: oneColumnGrid, spacing: 16) {
                    insightsModeContent
                }
            }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }

    @ViewBuilder
    private var insightsFullEmptyState: some View {
        let message = rangeFilter.isActive
            ? t("No days match the current filter. Adjust the range or reset it to see insights.")
            : t("This import contains no day entries, so there is nothing meaningful to analyze yet.")
        LHXEmptyState(
            systemImage: "chart.line.text.clipboard",
            title: t("No Insights Yet"),
            message: message,
            primaryActionTitle: rangeFilter.isActive ? t("Reset Filter") : nil,
            primaryAction: rangeFilter.isActive
                ? { rangeFilter.reset() }
                : nil,
            primaryActionAccessibilityIdentifier: rangeFilter.isActive ? "insights.empty.resetFilter" : nil,
            accessibilityIdentifier: "insights.emptyState"
        )
        .frame(maxWidth: .infinity, minHeight: 240)
    }

    @ViewBuilder
    private var loadedBody: some View {
        GeometryReader { geometry in
            let isLandscape: Bool = geometry.size.width > geometry.size.height && geometry.size.width > 600
            insightsScrollContent(isLandscape: isLandscape)
        }
            .confirmationDialog(
                pendingDrilldownTitle,
                isPresented: Binding(
                    get: { !pendingDrilldownTargets.isEmpty },
                    set: { if !$0 { pendingDrilldownTargets = [] } }
                ),
                titleVisibility: .visible
            ) {
                ForEach(pendingDrilldownTargets) { target in
                    Button(t(target.label)) {
                        pendingDrilldownTargets = []
                        onDrilldown?(target.action)
                    }
                }
                Button(t("Cancel"), role: .cancel) {
                    pendingDrilldownTargets = []
                }
            } message: {
                Text(t("Choose where to continue with this insight."))
            }
            .sheet(item: $shareSheetPayload) { payload in
                NavigationStack {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(payload.title)
                            .font(.headline)
                        Text(payload.filename)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ShareLink(item: payload.url) {
                            Label(t("Share Chart"), systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .accessibilityIdentifier("insights.share.chart")
                        .buttonStyle(.borderedProminent)
                        Spacer()
                    }
                    .padding()
                    .navigationTitle(t("Share"))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(t("Done")) {
                                shareSheetPayload = nil
                            }
                        }
                    }
                }
            }
            .alert(
                t("Share Failed"),
                isPresented: Binding(
                    get: { shareError != nil },
                    set: { if !$0 { shareError = nil } }
                )
            ) {
                Button(t("OK"), role: .cancel) {
                    shareError = nil
                }
            } message: {
                Text(shareError ?? "")
            }
    }

    @ViewBuilder
    private func insightsScrollContent(isLandscape: Bool) -> some View {
        ScrollView {
            insightsBodyContent(isLandscape: isLandscape)
        }
    }

    @ViewBuilder
    private var insightsModeContent: some View {
        switch surfaceMode {
        case .overview:
            overviewSections
        case .patterns:
            patternSections
        case .breakdowns:
            breakdownSections
        }
    }

    private func refreshDerivedModel(for input: RefreshInput) async {
        let worker = Task.detached(priority: .userInitiated) {
            InsightsStatisticsSnapshot.build(summaries: input.summaries, allSummaries: input.allSummaries,
                                             insights: input.insights, range: input.range, locale: input.locale)
        }
        let result = await withTaskCancellationHandler(operation: {
            await worker.value
        }, onCancel: { worker.cancel() })
        guard !Task.isCancelled, let result else { return }

        let trendMetrics = InsightsMonthlyTrendPresentation.availableMetrics(for: result.trendItems)
        withTransaction(Transaction(animation: nil)) {
            if let first = result.availableTopDayMetrics.first, !result.availableTopDayMetrics.contains(topDayMetric) {
                topDayMetric = first
            }
            if let first = trendMetrics.first, !trendMetrics.contains(trendMetric) { trendMetric = first }
            if let first = result.availableWeekdayMetrics.first, !result.availableWeekdayMetrics.contains(weekdayMetric) {
                weekdayMetric = first
            }
            if let first = result.availablePeriodMetrics.first, !result.availablePeriodMetrics.contains(periodMetric) {
                periodMetric = first
            }
            selectedHistoryMonth = nil
            selectedDistanceMonth = nil
            selectedDistanceDay = nil
            showAllMonthlyRows = false
            derivedModel = result
            completedInput = input
        }
    }

    private func buildHighlightItems() -> [InsightsHighlightItem] {
        var items: [InsightsHighlightItem] = []

        if let busiestDay = insights.busiestDay {
            items.append(
                InsightsCardPresentation.highlightItem(
                    id: "busiest",
                    title: t("Busiest Day"),
                    icon: "flame.fill",
                    color: .orange,
                    highlight: busiestDay,
                    summary: daySummaries.first(where: { $0.date == busiestDay.date }),
                    unit: preferences.distanceUnit
                )
            )
        }
        if let mostVisitsDay = insights.mostVisitsDay {
            items.append(
                InsightsCardPresentation.highlightItem(
                    id: "visits",
                    title: t("Most Visits"),
                    icon: "mappin.and.ellipse",
                    color: .blue,
                    highlight: mostVisitsDay,
                    summary: daySummaries.first(where: { $0.date == mostVisitsDay.date }),
                    unit: preferences.distanceUnit
                )
            )
        }
        if let mostRoutesDay = insights.mostRoutesDay {
            items.append(
                InsightsCardPresentation.highlightItem(
                    id: "routes",
                    title: t("Most Routes"),
                    icon: "point.topleft.down.curvedto.point.bottomright.up",
                    color: .green,
                    highlight: mostRoutesDay,
                    summary: daySummaries.first(where: { $0.date == mostRoutesDay.date }),
                    unit: preferences.distanceUnit
                )
            )
        }
        if let longestDistanceDay = insights.longestDistanceDay {
            items.append(
                InsightsCardPresentation.highlightItem(
                    id: "distance",
                    title: t("Longest Distance"),
                    icon: "road.lanes",
                    color: .purple,
                    highlight: longestDistanceDay,
                    summary: daySummaries.first(where: { $0.date == longestDistanceDay.date }),
                    unit: preferences.distanceUnit
                )
            )
        }

        return items
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Prompt 03 LG_ROOT: removed in-content "Insights" title — the
            // NavigationStack title in LGTabContainerView already supplies it.
            // The hero filter panel below still labels the chip strip.

            if !daySummaries.isEmpty {
                insightsDashboardHero
            }

            if !activeFilterDescriptions.isEmpty {
                LHContextBar(
                    message: activeFilterDescriptions.joined(separator: " · "),
                    systemImage: "line.3.horizontal.decrease.circle.fill",
                    tint: .orange
                )
            }

            kpiGrid
        }
    }

    private var insightsDashboardHero: some View {
        let activeDays = derivedModel?.activeDays ?? 0
        let dayLabel = t(activeDays == 1 ? "active day" : "active days")
        let rangeLabel: String
        if let range = insights.dateRange {
            rangeLabel = "\(AppDateDisplay.mediumDate(range.firstDate)) – \(AppDateDisplay.mediumDate(range.lastDate))"
        } else {
            rangeLabel = t("All Time")
        }
        return HStack(spacing: 0) {
            Label(rangeLabel, systemImage: "calendar")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text("\(activeDays) \(dayLabel)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(LH2GPXTheme.successGreen)
        }
        .accessibilityIdentifier("insights.hero.summary")
    }

    private var kpiGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            LHMetricCard(
                icon: "road.lanes",
                label: t("Distance"),
                value: formatDistance(insights.totalDistanceM, unit: preferences.distanceUnit),
                color: LH2GPXTheme.distancePurple
            )
            .accessibilityIdentifier("insights.kpi.distance")

            LHMetricCard(
                icon: "checkmark.circle",
                label: t("Active Days"),
                value: "\((derivedModel?.activeDays ?? 0))",
                color: LH2GPXTheme.successGreen
            )
            .accessibilityIdentifier("insights.kpi.activeDays")

            LHMetricCard(
                icon: "location.north.line",
                label: t("Routes"),
                value: "\((derivedModel?.routeCount ?? 0))",
                color: LH2GPXTheme.routeOrange
            )
            .accessibilityIdentifier("insights.kpi.routes")

            LHMetricCard(
                icon: "mappin.and.ellipse",
                label: t("Places"),
                value: "\((derivedModel?.visitCount ?? 0))",
                color: LH2GPXTheme.liveMint
            )
            .accessibilityIdentifier("insights.kpi.places")
        }
        .accessibilityIdentifier("insights.kpi.grid")
        .accessibilityHint(Text(t("Summary KPIs for the currently selected range. Change the range or surface above to recompute.")))
    }

    @ViewBuilder
    private var overviewSections: some View {
        if !highlightItems.isEmpty {
            insightSection(t("Highlights"), icon: "sparkles", shareCardType: .highlights) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                    ForEach(highlightItems) { item in
                        if onDrilldown != nil {
                            Button {
                                presentDrilldown(
                                    title: "\(t("Highlights")) · \(AppDateDisplay.mediumDate(item.date))",
                                    targets: dayDrilldownTargets(for: item.date)
                                )
                            } label: {
                                InsightsHighlightCardView(item: item, isInteractive: true)
                            }
                            .buttonStyle(.plain)
                        } else {
                            InsightsHighlightCardView(item: item, isInteractive: false)
                        }
                    }
                }
            }
        }

        historyStatisticsSection

        streakSection

        topDaysSection

        insightSection(t("Daily Averages"), icon: "chart.bar.fill") {
            if let dailyAverageHint = InsightsChartSupport.dailyAveragesSectionMessage(dayCount: daySummaries.count) {
                insightsEmptyCard(
                    title: t("Need More Than One Day"),
                    message: t(dailyAverageHint),
                    systemImage: "calendar.badge.plus"
                )
            } else {
                let averages = insights.averagesPerDay
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    avgCard(String(format: "%.1f", averages.avgVisitsPerDay), label: t("Visits / Day"), icon: "mappin.and.ellipse", color: .blue)
                    avgCard(String(format: "%.1f", averages.avgActivitiesPerDay), label: t("Activities / Day"), icon: "figure.walk", color: .green)
                    avgCard(String(format: "%.1f", averages.avgPathsPerDay), label: t("Routes / Day"), icon: "location.north.line", color: .orange)
                    avgCard(formatDistance(averages.avgDistancePerDayM, unit: preferences.distanceUnit), label: t("Distance / Day"), icon: "road.lanes", color: .purple)
                }
            }
        }
    }

    private var historyStatisticsSection: some View {
        insightSection(t("History statistics"), icon: "chart.xyaxis.line") {
            if let model = derivedModel {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 12)], spacing: 12) {
                    avgCard(model.points.formatted(), label: t("Recorded route points"), icon: "location.fill", color: .blue)
                    avgCard(model.routeDays.formatted(), label: t("Days with routes"), icon: "point.topleft.down.curvedto.point.bottomright.up", color: .orange)
                    avgCard((Double(model.activeDays) / Double(max(1, daySummaries.count))).formatted(.percent.precision(.fractionLength(0))), label: t("Active share of loaded days"), icon: "calendar.badge.checkmark", color: .teal)
                }
                #if canImport(Charts)
                Picker(t("Metric"), selection: $historyMetric) {
                    ForEach([HistoryMetric.cumulative, .coverage, .points], id: \.self) { metric in
                        Text(t(metric.rawValue)).tag(metric)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("insights.history.metric")
                historyChart(metric: historyMetric, selection: $selectedHistoryMonth)
                sectionHint(t("Tap a month to inspect its values. Missing days are not counted as recorded."))
                sectionHint(t("Imported history only"))
                #endif
            }
        }
    }

    #if canImport(Charts)
    private func historyValue(_ month: InsightsHistoryMonth, metric: HistoryMetric) -> Double {
        switch metric {
        case .cumulative: return distanceValue(month.cumulativeDistanceM, unit: preferences.distanceUnit)
        case .coverage: return Double(month.activeDays)
        case .points: return Double(month.points)
        case .monthlyDistance: return distanceValue(month.distanceM, unit: preferences.distanceUnit)
        }
    }

    private func historyChart(metric: HistoryMetric, selection: Binding<String?>) -> some View {
        let months = derivedModel?.historyMonths ?? []
        let selected = months.first { $0.id == selection.wrappedValue }
        return VStack(alignment: .leading, spacing: 10) {
            Chart {
                ForEach(months) { month in
                    if metric == .cumulative {
                        LineMark(x: .value(t("Month"), month.id), y: .value(t(metric.rawValue), historyValue(month, metric: metric)))
                            .foregroundStyle(Color.accentColor)
                        PointMark(x: .value(t("Month"), month.id), y: .value(t(metric.rawValue), historyValue(month, metric: metric)))
                            .foregroundStyle(Color.accentColor)
                            .symbolSize(12)
                    } else {
                        BarMark(x: .value(t("Month"), month.id), y: .value(t(metric.rawValue), historyValue(month, metric: metric)))
                            .foregroundStyle(Color.accentColor.opacity(selected == nil || selected?.id == month.id ? 1 : 0.35))
                    }
                }
                if let selected {
                    RuleMark(x: .value(t("Month"), selected.id))
                        .foregroundStyle(Color.secondary)
                }
            }
            .chartXSelection(value: selection)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
            .chartYAxis { AxisMarks(position: .leading) }
            .chartYAxisLabel(metric == .cumulative || metric == .monthlyDistance
                             ? distanceAxisLabel(unit: preferences.distanceUnit) : t(metric.rawValue))
            .frame(height: 180)
            .accessibilityIdentifier("insights.history.chart." + metric.rawValue)

            // Also provide a VoiceOver/keyboard accessible selection control.
            Picker(t("Month"), selection: selection) {
                Text(t("Select a month")).tag(nil as String?)
                ForEach(months) { month in
                    Text(month.id).tag(Optional(month.id))
                }
            }
            .pickerStyle(.menu)
            if let selected {
                Text(selected.id).font(.headline)
                Text("\(t("Distance")): \(formatDistance(selected.distanceM, unit: preferences.distanceUnit))")
                Text("\(t("Cumulative distance")): \(formatDistance(selected.cumulativeDistanceM, unit: preferences.distanceUnit))")
                Text("\(t("Active Days")): \(selected.activeDays) / \(selected.loadedDays) · \(t("Recorded route points")): \(selected.points.formatted())")
                Text("\(t("Days with routes")): \(selected.routeDays)")
                if let range = InsightsDrilldownBridge.monthDateRange(for: selected.id) {
                    Button(t("Show this month")) {
                        let formatter = DateFormatter()
                        formatter.locale = Locale(identifier: "en_US_POSIX")
                        formatter.calendar = Calendar(identifier: .gregorian)
                        formatter.timeZone = .autoupdatingCurrent
                        formatter.dateFormat = "yyyy-MM-dd"
                        if let start = formatter.date(from: range.fromDate), let end = formatter.date(from: range.toDate) {
                            var updated = rangeFilter
                            updated.preset = .custom
                            updated.customStart = start
                            updated.customEnd = end
                            rangeFilter = updated
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }
    #endif

    @ViewBuilder
    private var patternSections: some View {
        insightSection(t("Distance Over Time"), icon: "chart.bar.fill") {
            #if canImport(Charts)
            if InsightsChartSupport.hasDistanceData(in: daySummaries) {
                if daySummaries.count > 120 {
                    historyChart(metric: .monthlyDistance, selection: $selectedDistanceMonth)
                    sectionHint(t("Long ranges are grouped by month. Select a month or narrow the date range."))
                } else {
                    distanceChart
                    sectionHint(t(InsightsChartSupport.distanceSectionMessage(hasDays: true, canNavigateToDay: onDrilldown != nil)))
                }
            } else {
                insightsEmptyCard(
                    title: t("No Route Distances"),
                    message: t(InsightsChartSupport.distanceEmptyMessage()),
                    systemImage: "road.lanes"
                )
            }
            #else
            insightsEmptyCard(
                title: t("Charts Unavailable"),
                message: t("This platform build does not include chart rendering for the distance timeline."),
                systemImage: "chart.bar"
            )
            #endif
        }

        insightSection(t("Monthly Trends"), icon: "calendar.badge.clock", shareCardType: .monthlyTrend) {
            #if canImport(Charts)
            if !trendItems.isEmpty {
                Picker("", selection: $trendMetric) {
                    ForEach(InsightsMonthlyTrendPresentation.availableMetrics(for: trendItems), id: \.self) { metric in
                        Text(t(metric.rawValue)).tag(metric)
                    }
                }
                .pickerStyle(.segmented)

                monthlyTrendChart
                sectionHint(t("Spot month-to-month changes in visible route distance, visits, routes or total activity volume."))
                monthlyTrendRows
            } else {
                insightsEmptyCard(
                    title: t("No Monthly Trend Yet"),
                    message: t("At least one month with visible days is required before this trend becomes meaningful."),
                    systemImage: "calendar"
                )
            }
            #else
            insightsEmptyCard(
                title: t("Charts Unavailable"),
                message: t("This platform build does not include chart rendering for monthly trends."),
                systemImage: "chart.bar"
            )
            #endif
        }

        insightSection(t("By Day of Week"), icon: "chart.bar", shareCardType: .weekdayPattern) {
            #if canImport(Charts)
            if !weekdayStats.isEmpty {
                Picker("", selection: $weekdayMetric) {
                    ForEach(availableWeekdayMetrics, id: \.self) { metric in
                        Text(t(metric.rawValue)).tag(metric)
                    }
                }
                .pickerStyle(.segmented)

                weekdayChart
                if let message = InsightsChartSupport.weekdaySectionMessage(dayCount: daySummaries.count, bucketCount: weekdayStats.count) {
                    sectionHint(t(message))
                } else {
                    sectionHint(t(InsightsChartSupport.weekdaySectionHint(for: weekdayMetric)))
                }
            } else {
                insightsEmptyCard(
                    title: t("Need More Day Coverage"),
                    message: t("A weekday pattern is only shown once at least three separate day summaries are available."),
                    systemImage: "calendar"
                )
            }
            #else
            insightsEmptyCard(
                title: t("Charts Unavailable"),
                message: t("This platform build does not include chart rendering for the weekday view."),
                systemImage: "chart.bar"
            )
            #endif
        }

        periodComparisonSection
    }

    @ViewBuilder
    private var breakdownSections: some View {
        topDaysSection

        insightSection(t("Activity Types"), icon: "figure.walk", shareCardType: .activityBreakdown) {
            if !insights.activityBreakdown.isEmpty {
                #if canImport(Charts)
                Picker("", selection: $activityMetric) {
                    ForEach(InsightsChartSupport.availableActivityMetrics(for: insights.activityBreakdown), id: \.self) { metric in
                        Text(t(metric.rawValue)).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                activityTypeChart
                sectionHint(activityMetric == .distance ? t("Compare activities by covered distance.") : t("Compare activities by entry count."))
                #endif

                ForEach(insights.activityBreakdown, id: \.activityType) { item in
                    activityBreakdownCard(item)
                }
            } else {
                insightsEmptyCard(
                    title: t("No Activity Breakdown"),
                    message: t(InsightsChartSupport.activitySectionEmptyMessage()),
                    systemImage: "figure.walk.motion"
                )
            }
        }

        insightSection(t("Visit Types"), icon: "mappin.and.ellipse") {
            if !insights.visitTypeBreakdown.isEmpty {
                #if canImport(Charts)
                visitTypeChart
                #endif

                ForEach(insights.visitTypeBreakdown, id: \.semanticType) { item in
                    visitTypeRow(item)
                }
            } else {
                insightsEmptyCard(
                    title: t("No Visit Types"),
                    message: t(InsightsChartSupport.visitSectionEmptyMessage()),
                    systemImage: "mappin.slash"
                )
            }
        }

        insightSection(t("Period Breakdown"), icon: "calendar.badge.clock", shareCardType: .periodBreakdown) {
            if !insights.periodBreakdown.isEmpty {
                #if canImport(Charts)
                Picker("", selection: $periodMetric) {
                    ForEach(availablePeriodMetrics, id: \.self) { metric in
                        Text(t(metric.rawValue)).tag(metric)
                    }
                }
                .pickerStyle(.segmented)

                periodBreakdownChart
                sectionHint(t(InsightsChartSupport.periodSectionHint(for: periodMetric)))
                #endif

                ForEach(insights.periodBreakdown, id: \.label) { item in
                    if let targets = periodDrilldownTargets(for: item), onDrilldown != nil {
                        Button {
                            presentDrilldown(title: "\(t("Period Breakdown")) · \(item.label)", targets: targets)
                        } label: {
                            periodRow(item, isInteractive: true)
                        }
                        .buttonStyle(.plain)
                    } else {
                        periodRow(item, isInteractive: false)
                    }
                }
            } else {
                insightsEmptyCard(
                    title: t("No Period Stats"),
                    message: t(InsightsChartSupport.periodSectionEmptyMessage()),
                    systemImage: "calendar.badge.exclamationmark"
                )
            }
        }
    }

    @ViewBuilder
    private var streakSection: some View {
        insightSection(t("Activity Streak"), icon: "flame.fill", shareCardType: .streak) {
            if let hint = InsightsChartSupport.dailyAveragesSectionMessage(dayCount: daySummaries.count) {
                insightsEmptyCard(
                    title: t("Not Enough Days"),
                    message: t(hint),
                    systemImage: "flame"
                )
            } else if streakStat.activeDaysCount == 0 {
                insightsEmptyCard(
                    title: t("No Active Days"),
                    message: t(InsightsStreakPresentation.noDataMessage()),
                    systemImage: "flame"
                )
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    InsightsStreakCardView(
                        value: "\(streakStat.recentStreakDays)",
                        unit: t(streakStat.recentStreakDays == 1 ? "day" : "days"),
                        label: t("Recent Streak"),
                        icon: "flame",
                        color: .orange,
                        detail: streakStat.recentStreakStart.map { AppDateDisplay.mediumDate($0) }
                    )
                    .accessibilityIdentifier("insights.streak.recent")
                    InsightsStreakCardView(
                        value: "\(streakStat.longestStreakDays)",
                        unit: t(streakStat.longestStreakDays == 1 ? "day" : "days"),
                        label: t("Best Streak"),
                        icon: "trophy",
                        color: .yellow,
                        detail: streakDateRangeLabel(start: streakStat.longestStreakStart, end: streakStat.longestStreakEnd)
                    )
                    .accessibilityIdentifier("insights.streak.best")
                }
                sectionHint(t("Consecutive days with tracked activity in the visible range."))
            }
        }
    }

    @ViewBuilder
    private var periodComparisonSection: some View {
        insightSection(t("Period Comparison"), icon: "arrow.left.arrow.right", shareCardType: .periodComparison) {
            if let comparison = periodComparisonStat {
                periodComparisonRows(comparison)
                sectionHint(t(InsightsPeriodComparisonPresentation.sectionHint()))
            } else if !rangeFilter.isActive {
                // All Time is selected — period comparison requires a bounded range.
                insightsEmptyCard(
                    title: t("All Time Selected"),
                    message: t(InsightsPeriodComparisonPresentation.allTimeMessage()),
                    systemImage: "calendar.badge.minus"
                )
            } else {
                insightsEmptyCard(
                    title: t("No Range Active"),
                    message: t(InsightsPeriodComparisonPresentation.noRangeMessage()),
                    systemImage: "arrow.left.arrow.right"
                )
            }
        }
    }

    @ViewBuilder
    private func periodComparisonRows(_ stat: InsightsPeriodComparisonStat) -> some View {
        VStack(spacing: 0) {
            periodComparisonHeader(current: stat.current.label, prior: stat.prior.label)
            Divider()
            periodComparisonRow(
                label: t("Active Days"),
                icon: "checkmark.circle",
                current: Double(stat.current.activeDays),
                prior: Double(stat.prior.activeDays),
                format: { "\(Int($0))" }
            )
            Divider()
            periodComparisonRow(
                label: t("Events"),
                icon: "chart.bar",
                current: Double(stat.current.events),
                prior: Double(stat.prior.events),
                format: { "\(Int($0))" }
            )
            Divider()
            periodComparisonRow(
                label: t("Distance"),
                icon: "road.lanes",
                current: stat.current.distanceM,
                prior: stat.prior.distanceM,
                format: { formatDistance($0, unit: preferences.distanceUnit) }
            )
        }
        .background(LH2GPXTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func periodComparisonHeader(current: String, prior: String) -> some View {
        HStack {
            Spacer()
            Text(prior)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(current)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(minWidth: 80, alignment: .trailing)
            Text(t("Δ"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(minWidth: 50, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func periodComparisonRow(
        label: String,
        icon: String,
        current: Double,
        prior: Double,
        format: (Double) -> String
    ) -> some View {
        let delta = InsightsPeriodComparisonPresentation.deltaText(current: current, prior: prior)
        let isPositive = InsightsPeriodComparisonPresentation.isPositiveDelta(current: current, prior: prior)
        let deltaColor: Color = {
            guard let positive = isPositive else { return .secondary }
            return positive ? .green : .red
        }()

        return HStack {
            Label(label, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(format(prior))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(format(current))
                .font(.caption.weight(.semibold).monospacedDigit())
                .frame(width: 80, alignment: .trailing)
            Text(delta)
                .font(.caption.monospacedDigit())
                .foregroundStyle(deltaColor)
                .frame(width: 50, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func streakDateRangeLabel(start: String?, end: String?) -> String? {
        guard let start else { return nil }
        guard let end, end != start else { return AppDateDisplay.mediumDate(start) }
        return "\(AppDateDisplay.mediumDate(start)) – \(AppDateDisplay.mediumDate(end))"
    }

    @ViewBuilder
    private var topDaysSection: some View {
        insightSection(t("Top Days"), icon: "list.number", shareCardType: .topDays) {
            if !topDays.isEmpty {
                Picker("", selection: $topDayMetric) {
                    ForEach(availableTopDayMetrics, id: \.self) { metric in
                        Text(t(metric.rawValue)).tag(metric)
                    }
                }
                .pickerStyle(.segmented)

                sectionHint(t(InsightsTopDaysPresentation.sectionMessage(metric: topDayMetric, canNavigateToDay: onDrilldown != nil)))

                VStack(spacing: 10) {
                    ForEach(Array(topDays.enumerated()), id: \.offset) { index, summary in
                        let presentation = InsightsCardPresentation.topDayRow(
                            summary: summary,
                            rank: index + 1,
                            metric: topDayMetric,
                            unit: preferences.distanceUnit
                        )

                        if onDrilldown != nil {
                            Button {
                                presentDrilldown(
                                    title: "\(t("Top Days")) · \(AppDateDisplay.mediumDate(summary.date))",
                                    targets: dayDrilldownTargets(for: summary.date)
                                )
                            } label: {
                                InsightsTopDayRowView(
                                    presentation: presentation,
                                    accent: accentColor(for: topDayMetric),
                                    isInteractive: true
                                )
                            }
                            .buttonStyle(.plain)
                        } else {
                            InsightsTopDayRowView(
                                presentation: presentation,
                                accent: accentColor(for: topDayMetric),
                                isInteractive: false
                            )
                        }
                    }
                }
            } else {
                insightsEmptyCard(
                    title: t("No Ranked Days Yet"),
                    message: t("Visible day summaries need at least one visit, route or distance signal before they can be ranked."),
                    systemImage: "list.number"
                )
            }
        }
    }

    @ViewBuilder
    private func insightSection<Content: View>(
        _ title: String,
        icon: String,
        shareCardType: InsightsCardType? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Label(title, systemImage: icon)
                    .font(.title3.weight(.semibold))
                Spacer()
                if let shareCardType, supportsChartSharing {
                    Button {
                        prepareChartShare(
                            cardType: shareCardType,
                            title: title,
                            icon: icon,
                            content: content()
                        )
                    } label: {
                        Label(t("Share"), systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("insights.share.\(shareCardType.rawValue)")
                }
            }
            content()
        }
        .padding(18)
        .background(LH2GPXTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(LH2GPXTheme.cardBorder, lineWidth: 1)
        )
        .shadow(color: LH2GPXTheme.cardShadow, radius: 10, y: 3)
    }


    private func insightsEmptyCard(title: String, message: String, systemImage: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
                .font(.subheadline)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func sectionHint(_ text: String, systemImage: String = "info.circle") -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func summaryCard(_ card: InsightsSummaryCard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: card.icon)
                    .font(.caption2)
                    .foregroundStyle(card.color)
                Text(card.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(card.value)
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
            if let subtitle = card.subtitle {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(card.color.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(card.color.opacity(0.18), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([card.value, card.title, card.subtitle].compactMap { $0 }.joined(separator: ", "))
    }

    private func avgCard(_ value: String, label: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(color)
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(color.opacity(0.15), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value), \(label)")
    }

    private func activityBreakdownCard(_ item: ActivityBreakdownItem) -> some View {
        let color = colorForActivityType(item.activityType)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: iconForActivityType(item.activityType))
                    .foregroundColor(color)
                    .font(.subheadline)
                Text(t(displayNameForActivityType(item.activityType)))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(item.count)×")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(color.opacity(0.12))
                    .clipShape(Capsule())
            }
            HStack(spacing: 16) {
                if item.totalDistanceKM > 0 {
                    Label(formatDistance(item.totalDistanceKM * 1000, unit: preferences.distanceUnit), systemImage: "ruler")
                }
                if item.totalDurationH > 0 {
                    Label(formatDuration(item.totalDurationH), systemImage: "clock")
                }
                if item.avgSpeedKMH > 0 {
                    Label(formatSpeed(item.avgSpeedKMH, unit: preferences.distanceUnit), systemImage: "speedometer")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func visitTypeRow(_ item: VisitTypeItem) -> some View {
        HStack {
            Image(systemName: iconForVisitType(item.semanticType))
                .foregroundColor(.blue)
                .frame(width: 24)
            Text(t(item.semanticType.capitalized))
                .font(.subheadline)
            Spacer()
            Text("\(item.count)")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.blue.opacity(0.08))
                .clipShape(Capsule())
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var monthlyTrendRows: some View {
        LazyVStack(spacing: 10) {
            ForEach(Array(trendItems.reversed().prefix(showAllMonthlyRows ? trendItems.count : 12))) { item in
                if let targets = monthlyTrendDrilldownTargets(for: item), onDrilldown != nil {
                    Button {
                        presentDrilldown(title: "\(t("Monthly Trends")) · \(item.label)", targets: targets)
                    } label: {
                        monthlyTrendRow(item, isInteractive: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    monthlyTrendRow(item, isInteractive: false)
                }
            }
            if trendItems.count > 12 {
                Button(t(showAllMonthlyRows ? "Show fewer months" : "Show all months")) {
                    showAllMonthlyRows.toggle()
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func monthlyTrendRow(_ item: InsightsMonthlyTrendItem, isInteractive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(item.label)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if isInteractive {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Text(InsightsMonthlyTrendPresentation.summary(for: item, metric: trendMetric))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(LH2GPXTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func periodRow(_ item: PeriodBreakdownItem, isInteractive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(item.label)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if isInteractive {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 16) {
                Label(dayCountText(item.days), systemImage: "calendar")
                Label(visitCountText(item.visits), systemImage: "mappin.and.ellipse")
                Label(activityCountText(item.activities), systemImage: "figure.walk")
                if item.distanceM > 0 {
                    Label(formatDistance(item.distanceM, unit: preferences.distanceUnit), systemImage: "ruler")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(LH2GPXTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    #if canImport(Charts)
    private var distanceChart: some View {
        let ordered = daySummaries.sorted { $0.date < $1.date }
        let selected = ordered.first { $0.date == selectedDistanceDay }
        return VStack(alignment: .leading, spacing: 10) {
            Chart {
                ForEach(ordered, id: \.date) { summary in
                    BarMark(
                        x: .value(t("Date"), summary.date),
                        y: .value(distanceAxisLabel(unit: preferences.distanceUnit),
                                  distanceValue(summary.totalPathDistanceM, unit: preferences.distanceUnit))
                    )
                    .foregroundStyle(Color.accentColor.opacity(selected == nil || selected?.date == summary.date ? 1 : 0.35))
                    .cornerRadius(4)
                }
                if let selected {
                    RuleMark(x: .value(t("Date"), selected.date)).foregroundStyle(Color.secondary)
                }
            }
            .chartXSelection(value: $selectedDistanceDay)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
            .chartYAxis { AxisMarks(position: .leading) }
            .chartYAxisLabel(distanceAxisLabel(unit: preferences.distanceUnit), alignment: .trailing)
            .frame(height: 180)
            Picker(t("Date"), selection: $selectedDistanceDay) {
                Text(t("Select a day")).tag(nil as String?)
                ForEach(ordered, id: \.date) { summary in
                    Text(AppDateDisplay.mediumDate(summary.date)).tag(Optional(summary.date))
                }
            }
            .pickerStyle(.menu)
            if let selected {
                Text(AppDateDisplay.mediumDate(selected.date)).font(.headline)
                Text(formatDistance(selected.totalPathDistanceM, unit: preferences.distanceUnit))
                if onDrilldown != nil {
                    Button(t("Show this day")) {
                        presentDrilldown(title: AppDateDisplay.mediumDate(selected.date),
                                         targets: dayDrilldownTargets(for: selected.date))
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var monthlyTrendChart: some View {
        let displayItems = InsightsMonthlyTrendPresentation.chartItems(trendItems)
        // Show annotation labels only when there are few enough bars to avoid overlap.
        let showAnnotations = displayItems.count <= 12
        return Chart {
            ForEach(displayItems) { item in
                let rawValue = InsightsMonthlyTrendPresentation.value(for: item, metric: trendMetric)
                let plottedValue = trendMetric == .distance ? distanceValue(rawValue, unit: preferences.distanceUnit) : rawValue
                BarMark(
                    x: .value(t("Month"), item.label),
                    y: .value(t(axisLabel(for: trendMetric)), plottedValue)
                )
                .foregroundStyle(accentColor(for: trendMetric).gradient)
                .cornerRadius(4)
                .annotation(position: .top) {
                    if showAnnotations {
                        Text(trendMetric == .distance ? formatDistance(rawValue, unit: preferences.distanceUnit) : "\(Int(rawValue))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .chartYAxisLabel(t(axisLabel(for: trendMetric)), alignment: .trailing)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: min(displayItems.count, 8))) { _ in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(orientation: displayItems.count > 8 ? .verticalReversed : .horizontal)
            }
        }
        .chartPlotStyle { plotArea in
            // Padding so Y-axis labels do not overlap the first bar in the trend chart.
            plotArea
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .padding(.top, 6)
        }
        .frame(height: 220)
    }

    private var periodBreakdownChart: some View {
        Chart {
            ForEach(insights.periodBreakdown, id: \.label) { item in
                let rawValue = InsightsChartSupport.periodMetricValue(for: item, metric: periodMetric)
                let plottedValue = periodMetric == .distance ? distanceValue(rawValue, unit: preferences.distanceUnit) : rawValue
                BarMark(
                    x: .value(periodAxisLabel(for: periodMetric), plottedValue),
                    y: .value(t("Period"), item.label)
                )
                .foregroundStyle(periodAccentColor(for: periodMetric).gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text(periodMetric == .distance ? formatDistance(rawValue, unit: preferences.distanceUnit) : "\(Int(rawValue))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .chartXAxis {
            AxisMarks(position: .bottom)
        }
        .chartXAxisLabel(periodAxisLabel(for: periodMetric), alignment: .trailing)
        .frame(height: CGFloat(max(insights.periodBreakdown.count, 1)) * 42 + 12)
    }

    private var activityTypeChart: some View {
        Chart {
            ForEach(insights.activityBreakdown, id: \.activityType) { item in
                let rawValue = activityMetric == .distance ? item.totalDistanceKM * 1000 : Double(item.count)
                let plottedValue = activityMetric == .distance ? distanceValue(rawValue, unit: preferences.distanceUnit) : rawValue
                BarMark(
                    x: .value(activityMetric == .distance ? distanceAxisLabel(unit: preferences.distanceUnit) : t("Count"), plottedValue),
                    y: .value(t("Type"), t(item.activityType.capitalized))
                )
                .foregroundStyle(Color.green.gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text(activityMetric == .distance ? formatDistance(rawValue, unit: preferences.distanceUnit) : "\(item.count)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .chartXAxis {
            AxisMarks(position: .bottom)
        }
        .chartXAxisLabel(activityMetric == .distance ? distanceAxisLabel(unit: preferences.distanceUnit) : t("Count"), alignment: .trailing)
        .frame(height: CGFloat(max(insights.activityBreakdown.count, 1)) * 42 + 12)
    }

    private var visitTypeChart: some View {
        Chart {
            ForEach(insights.visitTypeBreakdown, id: \.semanticType) { item in
                BarMark(
                    x: .value(t("Count"), item.count),
                    y: .value(t("Type"), t(item.semanticType.capitalized))
                )
                .foregroundStyle(Color.blue.gradient)
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    Text("\(item.count)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .chartXAxis {
            AxisMarks(position: .bottom)
        }
        .chartXAxisLabel(t("Visit Count"), alignment: .trailing)
        .frame(height: CGFloat(max(insights.visitTypeBreakdown.count, 1)) * 42 + 12)
    }

    private var weekdayChart: some View {
        Chart {
            ForEach(weekdayStats) { stat in
                let rawValue = stat.averageValue
                let plottedValue = weekdayMetric == .distance ? distanceValue(rawValue, unit: preferences.distanceUnit) : rawValue
                BarMark(
                    x: .value(t("Day"), stat.label),
                    y: .value(weekdayAxisLabel(for: weekdayMetric), plottedValue)
                )
                .foregroundStyle(Color.indigo.gradient)
                .cornerRadius(4)
                .annotation(position: .top) {
                    Text(
                        weekdayMetric == .distance
                            ? formatDistance(rawValue, unit: preferences.distanceUnit)
                            : String(format: "%.1f", rawValue)
                    )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .chartYAxisLabel(weekdayAxisLabel(for: weekdayMetric), alignment: .trailing)
        .frame(height: 150)
    }
    #endif

    private var supportsChartSharing: Bool {
        #if os(iOS) || os(macOS)
        // iOS-17-minimum + macOS-13-minimum guarantee ImageRenderer is
        // available; the gate is kept as a single boolean so the
        // call-site fallback text can still surface if a future
        // platform reintroduces an explicit availability check.
        return true
        #else
        return false
        #endif
    }

    private func dayDrilldownTargets(for date: String) -> [InsightsDrilldownTarget] {
        InsightsDrilldownTarget.drilldownTargets(for: date)
    }

    private func monthlyTrendDrilldownTargets(for item: InsightsMonthlyTrendItem) -> [InsightsDrilldownTarget]? {
        guard let range = InsightsDrilldownBridge.monthDateRange(for: item.monthKey) else {
            return nil
        }
        return dateRangeDrilldownTargets(fromDate: range.fromDate, toDate: range.toDate)
    }

    private func periodDrilldownTargets(for item: PeriodBreakdownItem) -> [InsightsDrilldownTarget]? {
        guard let range = InsightsDrilldownBridge.dateRange(for: item) else {
            return nil
        }
        return dateRangeDrilldownTargets(fromDate: range.fromDate, toDate: range.toDate)
    }

    private func dateRangeDrilldownTargets(fromDate: String, toDate: String) -> [InsightsDrilldownTarget] {
        [
            InsightsDrilldownTarget(
                label: "Open in Days",
                systemImage: "calendar",
                action: .filterDaysToDateRange(fromDate: fromDate, toDate: toDate)
            ),
            InsightsDrilldownTarget(
                label: "Select for Export",
                systemImage: "square.and.arrow.up",
                action: .prefillExportForDateRange(fromDate: fromDate, toDate: toDate)
            ),
        ]
    }

    private func presentDrilldown(title: String, targets: [InsightsDrilldownTarget]) {
        guard !targets.isEmpty else {
            return
        }
        pendingDrilldownTitle = title
        pendingDrilldownTargets = targets
    }

    private func prepareChartShare<Content: View>(
        cardType: InsightsCardType,
        title: String,
        icon: String,
        content: Content
    ) {
        #if os(iOS) || os(macOS)
        guard supportsChartSharing else {
            shareError = t("Chart sharing requires a newer Apple platform version.")
            return
        }

        let payload = ChartShareHelper.payload(for: cardType, dateRange: rangeFilter)
        let captureView = InsightsShareCaptureView(
            title: title,
            icon: icon,
            content: content
        )
        let renderer = ImageRenderer(content: captureView)
        renderer.scale = 2
        guard let pngData = renderedPNGData(from: renderer) else {
            shareError = t("The chart image could not be rendered on this device.")
            return
        }

        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(payload.suggestedFilename)
            try pngData.write(to: url, options: .atomic)
            shareSheetPayload = InsightsRenderedSharePayload(
                title: payload.title,
                filename: payload.suggestedFilename,
                url: url
            )
        } catch {
            shareError = error.localizedDescription
        }
        #endif
    }

    #if os(iOS) || os(macOS)
    private func renderedPNGData<Content: View>(from renderer: ImageRenderer<Content>) -> Data? {
        #if os(iOS)
        return renderer.uiImage?.pngData()
        #elseif os(macOS)
        guard let nsImage = renderer.nsImage,
              let tiffData = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
        #else
        return nil
        #endif
    }
    #endif

    private func accentColor(for metric: InsightsTopDayMetric) -> Color {
        switch metric {
        case .events:
            return .orange
        case .visits:
            return .blue
        case .routes:
            return .green
        case .distance:
            return .purple
        }
    }

    private func accentColor(for metric: InsightsTrendMetric) -> Color {
        switch metric {
        case .distance:
            return .purple
        case .events:
            return .orange
        case .visits:
            return .blue
        case .routes:
            return .green
        }
    }

    private func weekdayAxisLabel(for metric: InsightsWeekdayMetric) -> String {
        switch metric {
        case .events:
            return t("Avg events")
        case .routes:
            return t("Avg routes")
        case .distance:
            return distanceAxisLabel(unit: preferences.distanceUnit)
        }
    }

    private func periodAxisLabel(for metric: InsightsPeriodMetric) -> String {
        switch metric {
        case .days:
            return t("Days")
        case .events:
            return t("Events")
        case .distance:
            return distanceAxisLabel(unit: preferences.distanceUnit)
        }
    }

    private func periodAccentColor(for metric: InsightsPeriodMetric) -> Color {
        switch metric {
        case .days:
            return .orange
        case .events:
            return .blue
        case .distance:
            return .purple
        }
    }

    private func axisLabel(for metric: InsightsTrendMetric) -> String {
        switch metric {
        case .distance:
            return preferences.distanceUnit.shortLabel
        case .events:
            return "Events"
        case .visits:
            return "Visits"
        case .routes:
            return "Routes"
        }
    }

    private func formatDuration(_ hours: Double) -> String {
        if hours < 1 {
            return preferences.appLanguage.isGerman ? String(format: "%.0f Min.", hours * 60) : String(format: "%.0f min", hours * 60)
        }
        let wholeHours = Int(hours)
        let remainingMinutes = Int((hours - Double(wholeHours)) * 60)
        return remainingMinutes > 0 ? "\(wholeHours)h \(remainingMinutes)m" : "\(wholeHours)h"
    }

    private func t(_ english: String) -> String {
        preferences.localized(english)
    }

    private var insightsChartDateFormatter: DateFormatter {
        Self.chartDateFormatter
    }

    private func dayCountText(_ count: Int) -> String {
        preferences.appLanguage.isGerman
            ? "\(count) \(count == 1 ? "Tag" : "Tage")"
            : "\(count) \(count == 1 ? "day" : "days")"
    }

    private func visitCountText(_ count: Int) -> String {
        preferences.appLanguage.isGerman
            ? "\(count) \(count == 1 ? "Besuch" : "Besuche")"
            : "\(count) \(count == 1 ? "visit" : "visits")"
    }

    private func activityCountText(_ count: Int) -> String {
        preferences.appLanguage.isGerman
            ? "\(count) \(count == 1 ? "Aktivität" : "Aktivitäten")"
            : "\(count) \(count == 1 ? "activity" : "activities")"
    }

    // MARK: - Multi-layer Insights cards (Tempo / Höhe)

    /// Cap on number of `PathPoint`s scanned when aggregating speed/elevation
    /// across the active range. Insights is a global summary view, so a very
    /// large import (~65k points/day) could otherwise stall the main thread.
    /// `30_000` covers realistic 30-day ranges of high-resolution recording.
    private static let insightsLayerPointBudget = 30_000

    /// Stack of optional layer affordance cards rendered under the KPI row.
    /// `AppSpeedBandView` shows when Tempo (i.e. `mapTrackColorMode == .speed`)
    /// is active; `AppElevationProfileView` shows when the Höhe-toggle is on.
    /// Both render an intrinsic empty-state placeholder when the active range
    /// contains no time-stamped speed samples / no `elevationM` data, so we
    /// never have to gate on data availability here.
    @ViewBuilder
    private var insightsLayerCards: some View {
        let showTempo = preferences.mapTrackColorMode == .speed
        if showTempo || insightsShowElevationLayer {
            VStack(spacing: 12) {
                if showTempo {
                    AppSpeedBandView(speeds: insightsSpeedBandSamples)
                        .accessibilityIdentifier("insights.layer.speedBand")
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if insightsShowElevationLayer {
                    AppElevationProfileView(points: insightsElevationSamples)
                        .accessibilityIdentifier("insights.layer.elevationProfile")
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    /// Range-scoped speed-per-segment samples, derived from `heroContent.export`
    /// restricted to the dates surfaced in `daySummaries`. Each path is fed
    /// through `SpeedTrackBuilder.segments(...)` so the smoothing and
    /// percentile-based normalisation match the map's Tempo layer. We emit one
    /// `AppSpeedBandSample` per segment, using the segment's *start* sample
    /// timestamp so a horizontal scrub correlates back to the underlying data.
    /// Days are walked in order; an empty result yields the band's empty
    /// placeholder.
    private var insightsSpeedBandSamples: [AppSpeedBandSample] {
        guard let export = heroContent?.export else { return [] }
        let allowedDates: Set<String> = Set(daySummaries.map(\.date))
        guard !allowedDates.isEmpty else { return [] }

        var samples: [AppSpeedBandSample] = []
        var scannedPoints = 0
        let budget = Self.insightsLayerPointBudget

        outer: for day in export.data.days {
            guard allowedDates.contains(day.date) else { continue }
            for path in day.paths {
                let points = path.points
                guard points.count >= 2 else { continue }
                if scannedPoints >= budget { break outer }
                let trackSamples: [TrackSample] = points.map { pt in
                    let coord = CLLocationCoordinate2D(latitude: pt.lat, longitude: pt.lon)
                    let date = pt.time.flatMap { InsightsLayerISO.date(from: $0) }
                    return TrackSample(coordinate: coord, timestamp: date)
                }
                scannedPoints += points.count
                let segments = SpeedTrackBuilder.segments(from: trackSamples)
                for segment in segments {
                    guard segment.id < trackSamples.count,
                          let timestamp = trackSamples[segment.id].timestamp else { continue }
                    samples.append(
                        AppSpeedBandSample(timestamp: timestamp, speed: segment.speedMS)
                    )
                }
            }
        }
        return samples
    }

    /// Range-scoped elevation profile samples in `(distance, elevation)` form.
    /// Distance is cumulative across all visited paths in the active range
    /// using haversine spacing; elevation comes directly from
    /// `PathPoint.elevationM`. Points without an `elevationM` value are
    /// skipped (Google Timeline imports never carry elevation, so those days
    /// contribute nothing to the profile — by design).
    private var insightsElevationSamples: [AppElevationProfileSample] {
        guard let export = heroContent?.export else { return [] }
        let allowedDates: Set<String> = Set(daySummaries.map(\.date))
        guard !allowedDates.isEmpty else { return [] }

        var samples: [AppElevationProfileSample] = []
        var cumulativeDistance: Double = 0
        var previousCoord: CLLocationCoordinate2D?
        var scannedPoints = 0
        let budget = Self.insightsLayerPointBudget

        outer: for day in export.data.days {
            guard allowedDates.contains(day.date) else { continue }
            for path in day.paths {
                // Reset the running coordinate between paths so the haversine
                // distance never bridges a non-contiguous gap (e.g. driving
                // segment to walking segment at a separate location).
                previousCoord = nil
                for point in path.points {
                    if scannedPoints >= budget { break outer }
                    scannedPoints += 1
                    let coord = CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon)
                    if let prev = previousCoord {
                        cumulativeDistance += SpeedTrackBuilder.haversine(prev, coord)
                    }
                    previousCoord = coord
                    guard let elevation = point.elevationM else { continue }
                    samples.append(
                        AppElevationProfileSample(distance: cumulativeDistance, elevation: elevation)
                    )
                }
            }
        }
        return samples
    }
}

/// File-private ISO8601 parser used to convert `PathPoint.time` strings into
/// `Date` values for the speed-band derivation. Cached at module scope so we
/// avoid allocating one formatter per point. Mirrors the dual-formatter
/// fallback used in `AppDayMapView` (fractional seconds vs. plain ISO 8601).
private enum InsightsLayerISO {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain: ISO8601DateFormatter = ISO8601DateFormatter()

    static func date(from string: String) -> Date? {
        fractional.date(from: string) ?? plain.date(from: string)
    }
}

private extension AppInsightsContentView {
    static let chartDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()
}

private struct InsightsRenderedSharePayload: Identifiable {
    let id = UUID()
    let title: String
    let filename: String
    let url: URL
}

private struct InsightsShareCaptureView<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon)
                .font(.title3.weight(.semibold))
            content
        }
        .padding(20)
        .frame(width: 860, alignment: .leading)
        .background(backgroundColor)
    }

    private var backgroundColor: Color {
        #if os(iOS)
        return Color(uiColor: .systemBackground)
        #elseif os(macOS)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return .white
        #endif
    }
}

#endif
