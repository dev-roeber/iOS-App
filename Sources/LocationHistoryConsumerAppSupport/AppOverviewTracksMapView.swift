#if canImport(SwiftUI) && canImport(MapKit)
import SwiftUI
import MapKit
import LocationHistoryConsumer

// MARK: - Overview Map Model

@available(iOS 17.0, macOS 14.0, *)
@Observable @MainActor
final class AppOverviewMapModel {
    var renderData: OverviewMapRenderData = .empty
    var dataRegion: MKCoordinateRegion?

    private var allCandidates: [OverviewMapPathCandidate] = []
    private var totalPointCount: Int = 0
    /// Train K, Phase 1 — replaces the previous inline `loadGeneration: UInt64`
    /// counter. The gate semantics are identical (bumped on every new request,
    /// `isStillCurrent(token)` re-checked before any MainActor write), but
    /// now share the same Foundation-only helper as `AppHeatmapModel` and
    /// stay independently unit-testable via `GenerationGateTests`.
    private var loadGate = GenerationGate()
    private var overlayTask: Task<Void, Never>?
    /// Hash-token of the input set the most recent `loadData` was started with.
    /// Used as a secondary race-guard alongside `loadGeneration` so that a
    /// detached scan task started before a rapid filter switch cannot race a
    /// newer `loadData` call and clobber `renderData` with a stale result
    /// (audit P2-12). The token is captured at task start and re-checked on
    /// every MainActor write.
    private var currentLoadToken: Int = 0

    init() {}

    /// Full data load: scans export once, caches all candidates, then builds initial overlays.
    /// Only called when the input data or filter changes (`.task(id: taskKey)`).
    /// Pan/zoom never re-triggers this scan — only `rebuildOverlays` is called on viewport change.
    func loadData(
        daySummaries: [DaySummary],
        content: AppSessionContent?,
        filter: AppExportQueryFilter?
    ) async {
        let gen = loadGate.bump()
        let expectedToken = OverviewMapTaskKey.make(daySummaries: daySummaries, queryFilter: filter)
        currentLoadToken = expectedToken
        overlayTask?.cancel()

        guard let content, !daySummaries.isEmpty else {
            allCandidates = []
            dataRegion = nil
            renderData = .empty
            return
        }

        renderData = .loading

        let dates = Set(daySummaries.map(\.date))
        let innerTask = Task.detached(priority: .userInitiated) {
            OverviewMapPreparation.scanCandidates(for: dates, export: content.export, filter: filter)
        }
        let scanned = await withTaskCancellationHandler(
            operation: { await innerTask.value },
            onCancel: { innerTask.cancel() }
        )

        // Race guard: bail out if either the generation counter advanced or
        // the hash-token of the active load no longer matches the one we
        // started with. The token check defends against the (rare) case
        // where a generation collision could otherwise let stale data win.
        guard !Task.isCancelled,
              loadGate.isStillCurrent(gen),
              expectedToken == currentLoadToken else { return }
        allCandidates = scanned.candidates
        dataRegion = scanned.dataRegion
        totalPointCount = scanned.totalPointCount

        rebuildOverlays(viewportRegion: nil)
    }

    /// Rebuilds the visible overlay set for a new camera region.
    /// Uses bounding-box intersection so long routes that cross the viewport
    /// are prioritised even when their midpoint is outside.
    /// No export re-scan; uses the cached candidate list from `loadData`.
    func updateForViewport(_ region: MKCoordinateRegion) {
        rebuildOverlays(viewportRegion: region)
    }

    /// Resets to full-data selection (call when the explore sheet is dismissed
    /// so the compact map reflects the full overview region again).
    func resetToFullView() {
        rebuildOverlays(viewportRegion: nil)
    }

    private func rebuildOverlays(viewportRegion: MKCoordinateRegion?) {
        overlayTask?.cancel()
        let candidates = allCandidates
        let pointCount = totalPointCount
        let dataReg = dataRegion
        let viewport = viewportRegion
        let gen = loadGate.current
        let expectedToken = currentLoadToken
        overlayTask = Task.detached(priority: .userInitiated) { [weak self] in
            let data = OverviewMapPreparation.buildOverlaysFromCandidates(
                candidates: candidates,
                totalPointCount: pointCount,
                dataRegion: dataReg,
                viewportRegion: viewport
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.loadGate.isStillCurrent(gen),
                      expectedToken == self.currentLoadToken else { return }
                self.renderData = data
            }
        }
    }
}

// MARK: - Scan Result

struct OverviewMapScanResult {
    let candidates: [OverviewMapPathCandidate]
    let dataRegion: MKCoordinateRegion?
    let totalPointCount: Int
}

// MARK: - Overview Tracks Map View

/// Interactive map showing all tracks in the active time range.
/// Supports zoom/pan, style switching, fit-to-data, and fullscreen explore mode.
@available(iOS 17.0, macOS 14.0, *)
struct AppOverviewTracksMapView: View {
    @EnvironmentObject private var preferences: AppPreferences

    let daySummaries: [DaySummary]
    let content: AppSessionContent?
    let queryFilter: AppExportQueryFilter?
    let fixedHeight: CGFloat?
    let showsFullscreenControl: Bool
    /// Top padding for the topTrailing map-control overlay.
    /// Callers that draw the map behind the status bar (e.g. Days hero map with
    /// `.ignoresSafeArea(edges: .top)`) must pass `safeAreaTop + N` here so the
    /// controls do not land in Dynamic Island / status bar.
    let mapControlTopPadding: CGFloat
    /// Optional external camera controller — used by Insights so the
    /// floating right-side control stack (compass/+/−/target) can drive
    /// the same `mapPosition` the menu fitToData uses. Pendant zum
    /// `AppDayMapView.cameraController:` Pattern.
    var cameraController: AppDayMapCameraController? = nil

    @State private var model = AppOverviewMapModel()
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var hasSetInitialPosition = false
    @State private var isExpanded = false
    @State private var lastKnownRegion: MKCoordinateRegion?

    init(
        daySummaries: [DaySummary],
        content: AppSessionContent?,
        queryFilter: AppExportQueryFilter?,
        fixedHeight: CGFloat? = 200,
        showsFullscreenControl: Bool = true,
        mapControlTopPadding: CGFloat = 8,
        cameraController: AppDayMapCameraController? = nil
    ) {
        self.daySummaries = daySummaries
        self.content = content
        self.queryFilter = queryFilter
        self.fixedHeight = fixedHeight
        self.showsFullscreenControl = showsFullscreenControl
        self.mapControlTopPadding = mapControlTopPadding
        self.cameraController = cameraController
    }

    var body: some View {
        Group {
            if model.renderData.hasContent {
                compactMapView
            } else if model.renderData.isLoading {
                loadingPlaceholder
            } else {
                emptyPlaceholder
            }
        }
        .frame(height: fixedHeight)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .sheet(isPresented: $isExpanded, onDismiss: {
            // Reset viewport selection when sheet is dismissed so the compact map
            // reflects the full overview region, not the last-explored camera position.
            model.resetToFullView()
        }) {
            AppOverviewExploreSheet(model: model)
                .environmentObject(preferences)
        }
        .task(id: taskKey) {
            hasSetInitialPosition = false
            await model.loadData(
                daySummaries: daySummaries,
                content: content,
                filter: queryFilter
            )
        }
        .onChange(of: model.renderData.hasContent) { _, hasContent in
            if hasContent && !hasSetInitialPosition, let region = model.dataRegion {
                mapPosition = .region(region)
                hasSetInitialPosition = true
            }
        }
        .accessibilityIdentifier(AppAccessibilityID.Map.overviewRoot)
    }

    // MARK: - Map

    private var compactMapView: some View {
        Map(position: $mapPosition) {
            ForEach(Array(model.renderData.pathOverlays.enumerated()), id: \.offset) { _, path in
                MapPolyline(coordinates: path.coordinates)
                    .stroke(
                        Color.white.opacity(MapTrackStyle.haloOpacity),
                        style: MapTrackStyle.stroke(width: MapTrackStyle.Width.overview * MapTrackStyle.haloMultiplier)
                    )
                if preferences.mapTrackColorMode == .speed,
                   !path.speedRuns.isEmpty {
                    ForEach(path.speedRuns, id: \.indices) { run in
                        MapPolyline(coordinates: Array(path.coordinates[run.indices]))
                            .stroke(
                                SpeedColors.color(for: run.normalized),
                                style: MapTrackStyle.stroke(width: MapTrackStyle.Width.overview)
                            )
                    }
                } else {
                    MapPolyline(coordinates: path.coordinates)
                        .stroke(
                            overviewStrokeColor(for: path.activityType),
                            style: MapTrackStyle.stroke(width: MapTrackStyle.Width.overview)
                        )
                }
            }
        }
        .mapStyle(mapStyle)
        // .onEnd fires once per gesture — sufficient for overlay rebuild;
        // .continuous is not used to avoid spurious rebuilds during smooth MapKit animations.
        .onMapCameraChange(frequency: .onEnd) { context in
            model.updateForViewport(context.region)
            lastKnownRegion = context.region
        }
        .onAppear { bindCameraController() }
        .onDisappear {
            cameraController?.fitToData = nil
            cameraController?.adjustZoom = nil
        }
        .accessibilityLabel(mapAccessibilityLabel)
        .overlay(alignment: .topTrailing) {
            mapControlsStack
                .padding(.top, mapControlTopPadding)
                .padding(.trailing, 8)
                .padding(.leading, 8)
                .padding(.bottom, 8)
        }
        .overlay(alignment: .bottomTrailing) {
            // P1-38: Consolidate route-count pill and optimized/snapshot
            // badge into a single trailing stack so they cannot collide
            // with each other on narrow widths and leave the bottomLeading
            // corner free of overlap with the parent range-chip strip.
            VStack(alignment: .trailing, spacing: 4) {
                optimizedBadge
                routeCountBadge
            }
            .padding(8)
            .zIndex(1)
        }
    }

    // MARK: - Camera controller wiring

    private func bindCameraController() {
        guard let controller = cameraController else { return }
        controller.fitToData = {
            if let region = model.dataRegion {
                withAnimation { mapPosition = .region(region) }
                lastKnownRegion = region
            }
        }
        controller.adjustZoom = { factor in
            let baseRegion = lastKnownRegion ?? model.dataRegion
            guard let region = baseRegion else { return }
            let scaled = MKCoordinateRegion(
                center: region.center,
                span: MKCoordinateSpan(
                    latitudeDelta: region.span.latitudeDelta * factor,
                    longitudeDelta: region.span.longitudeDelta * factor
                )
            )
            withAnimation { mapPosition = .region(scaled) }
            lastKnownRegion = scaled
        }
    }

    // MARK: - Controls

    @ViewBuilder
    private var mapControlsStack: some View {
        MapLayerMenu(configuration: MapLayerMenu.Configuration(
            fitToData: model.dataRegion == nil ? nil : {
                if let region = model.dataRegion {
                    withAnimation { mapPosition = .region(region) }
                }
            },
            toggleFullscreen: showsFullscreenControl ? { isExpanded = true } : nil,
            isFullscreenActive: isExpanded
        ))
    }

    private var routeCountBadge: some View {
        Text("\(model.renderData.visibleRouteCount) \(t(model.renderData.visibleRouteCount == 1 ? "route" : "routes"))")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.45))
            .clipShape(Capsule())
    }

    @ViewBuilder
    private var optimizedBadge: some View {
        if model.renderData.isOptimized {
            let label = model.renderData.visibleRouteCount < model.renderData.totalRouteCount
                ? t("Simplified preview · export complete")
                : t("Optimized overview")
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.35))
                .clipShape(Capsule())
        }
    }

    // MARK: - Placeholders

    private var loadingPlaceholder: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(t("Loading map…"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                }
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(.accentColor)
                Text(t("Analysing routes…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 20)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.secondary.opacity(0.05))
    }

    private var emptyPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "map")
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(t("No tracks in selected range"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.secondary.opacity(0.05))
    }

    // MARK: - Helpers

    private var taskKey: Int {
        OverviewMapTaskKey.make(daySummaries: daySummaries, queryFilter: queryFilter)
    }

    private var mapStyle: MapStyle {
        AppMapStyleResolver.mapStyle(for: preferences.preferredMapStyle, showsRealisticElevation: preferences.mapShowsRealisticElevation)
    }

    /// Uniform stroke for routes without usable samples or over budget.
    private func overviewStrokeColor(for activityType: String?) -> Color {
        switch preferences.mapTrackColorMode {
        case .activity:
            return MapPalette.routeColor(for: activityType)
        case .speed:
            // Mid-warm Strava-palette stop ≈ "Tempo aktiv" affordance.
            return SpeedColors.color(for: 0.65)
        case .elevation:
            return .green
        case .weather:
            return .blue
        }
    }

    private var mapAccessibilityLabel: String {
        let count = model.renderData.visibleRouteCount
        if preferences.appLanguage.isGerman {
            if model.renderData.isOptimized {
                return "Optimierte Übersichtskarte mit \(count) dargestellten \(count == 1 ? "Route" : "Routen")"
            }
            return "Übersichtskarte mit \(count) \(count == 1 ? "Route" : "Routen")"
        }
        if model.renderData.isOptimized {
            return "Optimized overview map with \(count) displayed \(count == 1 ? "route" : "routes")"
        }
        return "Overview map with \(count) \(count == 1 ? "route" : "routes")"
    }

    private func t(_ english: String) -> String {
        preferences.localized(english)
    }
}

// MARK: - Explore Sheet

@available(iOS 17.0, macOS 14.0, *)
struct AppOverviewExploreSheet: View {
    let model: AppOverviewMapModel
    @EnvironmentObject private var preferences: AppPreferences
    @Environment(\.dismiss) private var dismiss
    @State private var mapPosition: MapCameraPosition = .automatic

    var body: some View {
        // Phase B-8 (Train F.7): scaffolded Explore-Sheet on iOS 26+.
        // The legacy NavigationStack-Group-Komposition unten bleibt als
        // iOS-17/25-Fallback und als One-Line-Revert-Pfad. Camera-/
        // Viewport-/Overlay-Logik bleibt aus dem Legacy-Pfad unangetastet.
        if #available(iOS 26.0, *) {
            scaffoldedExploreLayout
        } else {
            legacyExploreBody
        }
    }

    @ViewBuilder
    private var legacyExploreBody: some View {
        NavigationStack {
            Group {
                if model.renderData.hasContent {
                    exploreMap
                } else if model.renderData.isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(t("Loading map…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "map")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(t("No tracks in selected range"))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(t("Explore"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("Done")) { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .onAppear {
            if let region = model.dataRegion {
                mapPosition = .region(region)
            }
        }
    }

    // MARK: - Phase B-8 (Train F.7): Scaffolded Explore Layout (iOS 26+)
    //
    // Map = bestehende `exploreMap` mit Polyline-Halo+Stroke, Speed-Layer
    // und `MapLayerMenu` topTrailing + Route-Count-/Optimized-Badge
    // bottomTrailing. FloatingChrome slot ist `EmptyView()` — die Explore-
    // Map ueberlagert ihre eigenen Affordances; ein zweites
    // `LHMapFloatingChrome` wuerde sie doppeln (dokumentierte Ausnahme,
    // spiegelt Insights B-3, Map-Tab B-4, Export B-5, Heatmap B-6,
    // Editor B-7).
    //
    // Sheet hostet eine kompakte Route-/Zustands-Zusammenfassung sowie
    // Loading-/Empty-Hinweise. Die Done-Aktion liegt im Sheet-Header,
    // damit das Modal ohne aussenliegende NavigationStack-Toolbar
    // dismissable bleibt.
    //
    // Performance-Schutz: keine neue Render-Pipeline, kein zusaetzlicher
    // map/reduce/sorted-Hotloop im View-Body, kein neuer Task.detached,
    // kein zusaetzlicher Camera-Reset. Overview-Track-Aggregation,
    // viewport-aware overlay simplification und Overlay-Caps bleiben
    // strikt im `AppOverviewMapModel`.

    @available(iOS 26.0, *)
    @ViewBuilder
    private var scaffoldedExploreLayout: some View {
        let bottomSafe = lhDeviceBottomSafeInset()
        let clearance = LHMapBase.bottomSheetTabBarClearance(
            deviceBottomSafeInset: bottomSafe
        )
        LHMapFirstPageScaffold(
            topSafeInset: lhDeviceTopSafeInset(),
            bottomSafeInset: bottomSafe,
            sheetBottomClearance: clearance
        ) {
            scaffoldedExploreMap
        } floatingChrome: {
            EmptyView()
        } sheet: {
            LHGlassBottomSheetDashboard(
                detents: .mapTab,
                initialDetent: .collapsed,
                bottomClearance: clearance,
                topSafeInset: lhDeviceTopSafeInset(),
                accessibilityPrefix: "explore.scaffold.sheet"
            ) {
                scaffoldedExploreSheetHeader
            } body: {
                scaffoldedExploreSheetBody
            }
        }
        .onAppear {
            if let region = model.dataRegion {
                mapPosition = .region(region)
            }
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var scaffoldedExploreMap: some View {
        if model.renderData.hasContent {
            exploreMap
                .accessibilityIdentifier("explore.scaffold.map")
        } else if model.renderData.isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text(t("Loading map…"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("explore.scaffold.loading")
        } else {
            VStack(spacing: 8) {
                Image(systemName: "map")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(t("No tracks in selected range"))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("explore.scaffold.empty")
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var scaffoldedExploreSheetHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t("EXPLORE"))
                    .font(.caption2.weight(.heavy))
                    .tracking(0.7)
                    .foregroundStyle(LH2GPXTheme.LiquidGlass.mapGlassCaptionText)
                Text(t("Explore"))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(LH2GPXTheme.LiquidGlass.mapGlassPrimaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: { dismiss() }) {
                Text(t("Done"))
                    .font(.subheadline.weight(.semibold))
            }
            .accessibilityIdentifier("explore.scaffold.done")
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var scaffoldedExploreSheetBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.renderData.hasContent {
                HStack(spacing: 8) {
                    Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(LH2GPXTheme.LiquidGlass.trackPrimary)
                    Text("\(model.renderData.visibleRouteCount) \(t(model.renderData.visibleRouteCount == 1 ? "route" : "routes"))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(LH2GPXTheme.LiquidGlass.mapGlassPrimaryText)
                        .monospacedDigit()
                }
                .accessibilityIdentifier("explore.scaffold.routeCount")
                .accessibilityElement(children: .combine)

                if model.renderData.isOptimized {
                    let label = model.renderData.visibleRouteCount < model.renderData.totalRouteCount
                        ? t("Simplified preview · export complete")
                        : t("Optimized overview")
                    Label(label, systemImage: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(LH2GPXTheme.LiquidGlass.mapGlassSecondaryText)
                        .accessibilityIdentifier("explore.scaffold.optimized")
                }
            } else if model.renderData.isLoading {
                Label(t("Loading map…"), systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(LH2GPXTheme.LiquidGlass.mapGlassSecondaryText)
            } else {
                Label(t("No tracks in selected range"), systemImage: "tray")
                    .font(.caption)
                    .foregroundStyle(LH2GPXTheme.LiquidGlass.mapGlassSecondaryText)
            }
        }
        .accessibilityIdentifier("explore.scaffold.sheet.body")
    }

    private var exploreMap: some View {
        Map(position: $mapPosition) {
            ForEach(Array(model.renderData.pathOverlays.enumerated()), id: \.offset) { _, path in
                MapPolyline(coordinates: path.coordinates)
                    .stroke(
                        Color.white.opacity(MapTrackStyle.haloOpacity),
                        style: MapTrackStyle.stroke(width: MapTrackStyle.Width.overview * MapTrackStyle.haloMultiplier)
                    )
                if preferences.mapTrackColorMode == .speed,
                   !path.speedRuns.isEmpty {
                    ForEach(path.speedRuns, id: \.indices) { run in
                        MapPolyline(coordinates: Array(path.coordinates[run.indices]))
                            .stroke(
                                SpeedColors.color(for: run.normalized),
                                style: MapTrackStyle.stroke(width: MapTrackStyle.Width.overview)
                            )
                    }
                } else {
                    MapPolyline(coordinates: path.coordinates)
                        .stroke(
                            overviewStrokeColor(for: path.activityType),
                            style: MapTrackStyle.stroke(width: MapTrackStyle.Width.overview)
                        )
                }
            }
        }
        .mapStyle(AppMapStyleResolver.mapStyle(for: preferences.preferredMapStyle, showsRealisticElevation: preferences.mapShowsRealisticElevation))
        .onMapCameraChange(frequency: .onEnd) { context in
            model.updateForViewport(context.region)
        }
        .ignoresSafeArea(edges: .bottom)
        .overlay(alignment: .topTrailing) {
            MapLayerMenu(configuration: MapLayerMenu.Configuration(
                fitToData: model.dataRegion == nil ? nil : {
                    if let region = model.dataRegion {
                        withAnimation { mapPosition = .region(region) }
                    }
                }
            ))
            .padding(12)
        }
        .overlay(alignment: .bottomTrailing) {
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(model.renderData.visibleRouteCount) \(t(model.renderData.visibleRouteCount == 1 ? "route" : "routes"))")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.45))
                    .clipShape(Capsule())
                if model.renderData.isOptimized {
                    let label = model.renderData.visibleRouteCount < model.renderData.totalRouteCount
                        ? t("Simplified preview · export complete")
                        : t("Optimized overview")
                    Text(label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.35))
                        .clipShape(Capsule())
                }
            }
            .padding(12)
        }
    }

    /// Mirrors `AppOverviewTracksMapView.overviewStrokeColor` so the explore
    /// sheet's full-bleed map honors the Layer-Panel selection too.
    private func overviewStrokeColor(for activityType: String?) -> Color {
        switch preferences.mapTrackColorMode {
        case .activity:
            return MapPalette.routeColor(for: activityType)
        case .speed:
            return SpeedColors.color(for: 0.65)
        case .elevation:
            return .green
        case .weather:
            return .blue
        }
    }

    private func t(_ english: String) -> String {
        preferences.localized(english)
    }
}

// MARK: - Render Data Models

struct OverviewMapPathOverlay: Equatable {
    let coordinates: [CLLocationCoordinate2D]
    let activityType: String?
    /// Per-coordinate speed in m/s, aligned to `coordinates` (count must
    /// match). Only populated when the candidate carried usable
    /// timestamps; otherwise `nil` and the renderer falls back to a
    /// uniform tint. Required for the Tempo (per-segment) layer on the
    /// Insights / Days overview map.
    let speedSamples: [Double]?
    let speedRuns: [OverviewSpeedRun]

    init(
        coordinates: [CLLocationCoordinate2D], activityType: String?,
        speedSamples: [Double]? = nil, routeCount: Int = 1
    ) {
        self.coordinates = coordinates
        self.activityType = activityType
        self.speedSamples = speedSamples
        if let speedSamples, speedSamples.count == coordinates.count {
            self.speedRuns = OverviewSpeedPlan.runs(samples: speedSamples, routeCount: routeCount)
        } else {
            self.speedRuns = []
        }
    }
}

struct OverviewMapRenderData: Equatable {
    let pathOverlays: [OverviewMapPathOverlay]
    let region: MKCoordinateRegion?
    let totalRouteCount: Int
    let isOptimized: Bool
    let isLoading: Bool

    /// `MKCoordinateRegion` does not synthesize `Equatable` itself (its
    /// stored center / span are MapKit-only structs without protocol
    /// conformance), so we hand-write the comparison. Required so
    /// `@Observable` / SwiftUI `onChange` paths can short-circuit on
    /// identity-only viewport updates instead of invalidating the
    /// downstream Map every camera tick.
    static func == (lhs: OverviewMapRenderData, rhs: OverviewMapRenderData) -> Bool {
        guard lhs.totalRouteCount == rhs.totalRouteCount,
              lhs.isOptimized == rhs.isOptimized,
              lhs.isLoading == rhs.isLoading,
              lhs.pathOverlays == rhs.pathOverlays else {
            return false
        }
        switch (lhs.region, rhs.region) {
        case (nil, nil):
            return true
        case let (a?, b?):
            return a.center.latitude == b.center.latitude
                && a.center.longitude == b.center.longitude
                && a.span.latitudeDelta == b.span.latitudeDelta
                && a.span.longitudeDelta == b.span.longitudeDelta
        default:
            return false
        }
    }

    var hasContent: Bool { !pathOverlays.isEmpty }
    var visibleRouteCount: Int { pathOverlays.count }

    static let empty = OverviewMapRenderData(
        pathOverlays: [], region: nil, totalRouteCount: 0, isOptimized: false, isLoading: false
    )
    static let loading = OverviewMapRenderData(
        pathOverlays: [], region: nil, totalRouteCount: 0, isOptimized: false, isLoading: true
    )

    init(pathOverlays: [OverviewMapPathOverlay], region: MKCoordinateRegion?, totalRouteCount: Int, isOptimized: Bool = false) {
        self.pathOverlays = pathOverlays
        self.region = region
        self.totalRouteCount = totalRouteCount
        self.isOptimized = isOptimized
        self.isLoading = false
    }

    private init(pathOverlays: [OverviewMapPathOverlay], region: MKCoordinateRegion?, totalRouteCount: Int, isOptimized: Bool, isLoading: Bool) {
        self.pathOverlays = pathOverlays
        self.region = region
        self.totalRouteCount = totalRouteCount
        self.isOptimized = isOptimized
        self.isLoading = isLoading
    }
}

/// Loading phases exposed for tests and the loading UI.
enum OverviewMapLoadingPhase {
    case analyzing
    case building

    var descriptionKey: String {
        switch self {
        case .analyzing: return "Analysing routes…"
        case .building:  return "Building map…"
        }
    }
}

enum OverviewMapTaskKey {
    nonisolated static func make(daySummaries: [DaySummary], queryFilter: AppExportQueryFilter?) -> Int {
        var hasher = Hasher()
        hasher.combine(queryFilter)
        for summary in daySummaries {
            hasher.combine(summary.date)
            hasher.combine(summary.pathCount)
            hasher.combine(summary.exportablePathCount)
            hasher.combine(summary.totalPathPointCount)
            hasher.combine(summary.visitCount)
            hasher.combine(summary.activityCount)
        }
        return hasher.finalize()
    }
}

/// A route candidate with bounding box for viewport-intersection culling.
/// The bounding box ensures that long routes crossing the viewport edge are
/// prioritised even when their geographic midpoint is outside the visible area.
struct OverviewMapPathCandidate {
    let signature: Int
    let fullCoordinates: [CLLocationCoordinate2D]
    /// Optional parallel timestamps aligned to `fullCoordinates`. When
    /// non-nil and the same count as `fullCoordinates`, the overlay
    /// builder uses these to derive per-coordinate speeds for the Tempo
    /// (per-segment) layer. `nil` when the source path had no usable
    /// per-point timestamps (e.g. flat-coordinate fast path).
    let timestamps: [Date?]?
    let midpoint: CLLocationCoordinate2D
    let boundsMinLat: Double
    let boundsMaxLat: Double
    let boundsMinLon: Double
    let boundsMaxLon: Double
    let activityType: String?
    let score: Double
}

struct OverviewMapRenderProfile {
    let routeLimit: Int
    /// Route cap. OverviewSpeedPlan additionally budgets individual strokes.
    /// Prevents freeze/crash for large datasets. Export data is never affected.
    let overlayLimit: Int
    let gridDimension: Int
    let maxRoutesPerCell: Int
    let simplificationEpsilonM: Double
    let maxPolylinePoints: Int

    /// Approximate one sample per 600th of the visible north/south extent.
    /// Zooming in restores detail without lifting point or line caps.
    func epsilon(latitudeDelta: Double?) -> Double {
        guard let span = latitudeDelta, span.isFinite, span > 0 else { return simplificationEpsilonM }
        return min(simplificationEpsilonM, max(2, span * 111_000 / 600))
    }

    static func resolve(routeCount: Int, totalPointCount: Int) -> OverviewMapRenderProfile {
        switch (routeCount, totalPointCount) {
        case let (routes, points) where routes > 500 || points > 150_000:
            return OverviewMapRenderProfile(
                routeLimit: routeCount, overlayLimit: 150,
                gridDimension: 12, maxRoutesPerCell: 2,
                simplificationEpsilonM: 140, maxPolylinePoints: 64
            )
        case let (routes, points) where routes > 240 || points > 60_000:
            return OverviewMapRenderProfile(
                routeLimit: routeCount, overlayLimit: 200,
                gridDimension: 10, maxRoutesPerCell: 3,
                simplificationEpsilonM: 100, maxPolylinePoints: 96
            )
        case let (routes, points) where routes > 120 || points > 30_000:
            return OverviewMapRenderProfile(
                routeLimit: routeCount, overlayLimit: 250,
                gridDimension: 9, maxRoutesPerCell: 4,
                simplificationEpsilonM: 70, maxPolylinePoints: 120
            )
        case let (routes, points) where routes > 60 || points > 15_000:
            return OverviewMapRenderProfile(
                routeLimit: routeCount, overlayLimit: OverviewSpeedPlan.lineLimit / 2,
                gridDimension: 8, maxRoutesPerCell: 6,
                simplificationEpsilonM: 50, maxPolylinePoints: 160
            )
        default:
            return OverviewMapRenderProfile(
                routeLimit: routeCount, overlayLimit: max(routeCount, 1),
                gridDimension: 6, maxRoutesPerCell: 6,
                simplificationEpsilonM: 30, maxPolylinePoints: 220
            )
        }
    }
}

// MARK: - Preparation

enum OverviewMapPreparation {

    // MARK: Scan phase — collect all path candidates from the export

    /// O(N) scan: iterates `export.data.days` once, returns all route candidates with bounding boxes.
    nonisolated static func scanCandidates(
        for dateSet: Set<String>,
        export: AppExport,
        filter: AppExportQueryFilter?
    ) -> OverviewMapScanResult {
        let allowedActivityTypes: Set<String>? = filter.flatMap { f in
            f.activityTypes.isEmpty ? nil : f.activityTypes
        }

        var candidates: [OverviewMapPathCandidate] = []
        var minLat = Double.greatestFiniteMagnitude
        var maxLat = -Double.greatestFiniteMagnitude
        var minLon = Double.greatestFiniteMagnitude
        var maxLon = -Double.greatestFiniteMagnitude
        var hasAnyCoord = false
        var totalPointCount = 0
        let pointBudget = 2_000_000
        // Per-candidate storage cap. Anything beyond this is decimated by
        // stride during the scan so OverviewMapPathCandidate.fullCoordinates
        // never holds more than this many points. Holding raw 65k-point
        // tracks in memory for routes that may not even render is the
        // dominant resident-memory hit on large Google Timeline imports.
        // The actual on-screen path is rebuilt via Douglas-Peucker in
        // makeOverlay(...), so a stride-decimate here is loss-free for the
        // visual result and trims persistent RAM by ~70-90% on dense paths.
        let candidateStorageCap = 512
        // P0-EX-2 (Audit 2026-05-13): when a Path is imported without a
        // pre-computed `distanceM` (rare for Google Timeline, common for
        // synthetic / legacy data), the score fallback used to run a full
        // O(N) Haversine pass over every coordinate before the path was
        // even known to make the overlay cut. On pathological imports
        // (10k tracks * 5k pts) that meant ~50 M Haversine hops for
        // ranking ~200 finally-rendered overlays. Cap the work at
        // `scoreSamplingCap` via the same stride-decimate already used
        // for `storedCoordinates`. Tradeoff: the resulting `scoreBase`
        // is a chord-only underestimate of the route length. Ranking
        // impact is bounded because the second term `pointWeight =
        // log(coordinates.count)` is computed on the real point count.
        // Callers that need an exact distance-based score should fill
        // `path.distanceM` (the legacy and Google Timeline paths do).
        let scoreSamplingCap = OverviewMapPreparation.scoreSamplingCap
        var iterationCount = 0

        outer: for day in export.data.days {
            guard dateSet.contains(day.date) else { continue }

            for path in day.paths {
                iterationCount += 1
                if iterationCount % 100 == 0, Task.isCancelled { break outer }
                if totalPointCount >= pointBudget { break outer }

                if let allowed = allowedActivityTypes {
                    guard let actType = path.activityType, allowed.contains(actType) else { continue }
                }

                let coordinates: [CLLocationCoordinate2D]
                var pathMinLat = Double.greatestFiniteMagnitude
                var pathMaxLat = -Double.greatestFiniteMagnitude
                var pathMinLon = Double.greatestFiniteMagnitude
                var pathMaxLon = -Double.greatestFiniteMagnitude

                // Phase Map-Train 2: NaN/Inf/sentinel coords werden im Scan
                // verworfen, sowohl aus dem Coord-Array (vor MapPolyline) als
                // auch aus der Bounds-Aggregation (verhindert NaN-Bounds, die
                // alle weiteren `min/max`-Vergleiche degradieren würden).
                // Score-Logik bleibt unverändert — `pointWeight = log(count)`
                // sieht jetzt nur valide Punkte, was strikt besser ist.
                var timestampsForPath: [Date?]? = nil
                if let flat = path.flatCoordinates, flat.count >= 4, flat.count.isMultiple(of: 2) {
                    var coords = [CLLocationCoordinate2D]()
                    coords.reserveCapacity(flat.count / 2)
                    var i = 0
                    while i < flat.count - 1 {
                        let lat = flat[i]; let lon = flat[i + 1]
                        if CoordinateValidity.isValid(latitude: lat, longitude: lon) {
                            coords.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
                            if lat < minLat { minLat = lat }
                            if lat > maxLat { maxLat = lat }
                            if lon < minLon { minLon = lon }
                            if lon > maxLon { maxLon = lon }
                            if lat < pathMinLat { pathMinLat = lat }
                            if lat > pathMaxLat { pathMaxLat = lat }
                            if lon < pathMinLon { pathMinLon = lon }
                            if lon > pathMaxLon { pathMaxLon = lon }
                            hasAnyCoord = true
                        }
                        i += 2
                    }
                    coordinates = coords
                    // flat_coordinates carries no per-point timestamps, so
                    // the Tempo layer falls back to a uniform tint for paths
                    // that came in via the flat fast path.
                    timestampsForPath = nil
                } else if path.points.count >= 2 {
                    var coords = [CLLocationCoordinate2D]()
                    coords.reserveCapacity(path.points.count)
                    var times = [Date?]()
                    times.reserveCapacity(path.points.count)
                    for pt in path.points {
                        guard CoordinateValidity.isValid(latitude: pt.lat, longitude: pt.lon) else { continue }
                        coords.append(CLLocationCoordinate2D(latitude: pt.lat, longitude: pt.lon))
                        times.append(OverviewMapPreparation.parseISO(pt.time))
                        if pt.lat < minLat { minLat = pt.lat }
                        if pt.lat > maxLat { maxLat = pt.lat }
                        if pt.lon < minLon { minLon = pt.lon }
                        if pt.lon > maxLon { maxLon = pt.lon }
                        if pt.lat < pathMinLat { pathMinLat = pt.lat }
                        if pt.lat > pathMaxLat { pathMaxLat = pt.lat }
                        if pt.lon < pathMinLon { pathMinLon = pt.lon }
                        if pt.lon > pathMaxLon { pathMaxLon = pt.lon }
                        hasAnyCoord = true
                    }
                    coordinates = coords
                    // Only carry timestamps forward if at least one is parseable;
                    // otherwise the speed layer has nothing to work with.
                    timestampsForPath = times.contains(where: { $0 != nil }) ? times : nil
                } else {
                    continue
                }

                guard coordinates.count >= 2 else { continue }
                totalPointCount += coordinates.count

                let coordsForScoreBase: [CLLocationCoordinate2D]
                if path.distanceM == nil, coordinates.count > scoreSamplingCap {
                    coordsForScoreBase = strideDecimate(coordinates, maxPoints: scoreSamplingCap)
                } else {
                    coordsForScoreBase = coordinates
                }
                let scoreBase = path.distanceM ?? approximateDistance(for: coordsForScoreBase)
                let pointWeight = log(Double(max(coordinates.count, 2)))
                // Decimate by stride before storing — the makeOverlay step
                // applies a finer Douglas-Peucker pass, so this is a pure
                // RAM optimisation and does not affect render quality.
                let (storedCoordinates, storedTimestamps) = strideDecimateParallel(
                    coordinates,
                    parallel: timestampsForPath,
                    maxPoints: candidateStorageCap
                )
                let midpointIndex = storedCoordinates.count / 2
                var hasher = Hasher()
                hasher.combine(path.activityType)
                hasher.combine(coordinates.count)
                hasher.combine(path.distanceM ?? 0)
                hasher.combine(storedCoordinates.first?.latitude ?? 0)
                hasher.combine(storedCoordinates.first?.longitude ?? 0)
                hasher.combine(storedCoordinates[midpointIndex].latitude)
                hasher.combine(storedCoordinates[midpointIndex].longitude)
                hasher.combine(storedCoordinates.last?.latitude ?? 0)
                hasher.combine(storedCoordinates.last?.longitude ?? 0)

                candidates.append(OverviewMapPathCandidate(
                    signature: hasher.finalize(),
                    fullCoordinates: storedCoordinates,
                    timestamps: storedTimestamps,
                    midpoint: storedCoordinates[midpointIndex],
                    boundsMinLat: pathMinLat,
                    boundsMaxLat: pathMaxLat,
                    boundsMinLon: pathMinLon,
                    boundsMaxLon: pathMaxLon,
                    activityType: path.activityType,
                    score: scoreBase + pointWeight * 100
                ))
            }
        }

        let region: MKCoordinateRegion? = hasAnyCoord ? {
            let center = CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLon + maxLon) / 2
            )
            let span = MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.3, 0.01),
                longitudeDelta: max((maxLon - minLon) * 1.3, 0.01)
            )
            return MKCoordinateRegion(center: center, span: span)
        }() : nil

        return OverviewMapScanResult(
            candidates: candidates,
            dataRegion: region,
            totalPointCount: totalPointCount
        )
    }

    // MARK: Overlay phase — select + simplify candidates into render data

    /// Selects candidates using viewport bounding-box intersection, simplifies, and returns render data.
    /// A route intersects the viewport when its bounding box overlaps the visible region —
    /// this correctly prioritises long routes that cross the viewport edge even if their midpoint is outside.
    nonisolated static func buildOverlaysFromCandidates(
        candidates: [OverviewMapPathCandidate],
        totalPointCount: Int,
        dataRegion: MKCoordinateRegion?,
        viewportRegion: MKCoordinateRegion?
    ) -> OverviewMapRenderData {
        guard !candidates.isEmpty else {
            return OverviewMapRenderData(pathOverlays: [], region: dataRegion, totalRouteCount: 0)
        }

        let profile = OverviewMapRenderProfile.resolve(
            routeCount: candidates.count,
            totalPointCount: totalPointCount
        )
        let selected = selectCandidates(candidates, viewport: viewportRegion, profile: profile)

        var pathOverlays: [OverviewMapPathOverlay] = []
        pathOverlays.reserveCapacity(selected.count)
        for candidate in selected {
            if Task.isCancelled { break }
            if let overlay = makeOverlay(
                from: candidate, profile: profile, routeCount: selected.count,
                latitudeDelta: viewportRegion?.span.latitudeDelta
            ) {
                pathOverlays.append(overlay)
            }
        }

        let isCapped = pathOverlays.count < candidates.count
        let isOptimized = profile.simplificationEpsilonM > 30 || profile.maxPolylinePoints < 220 || isCapped

        return OverviewMapRenderData(
            pathOverlays: pathOverlays,
            region: dataRegion,
            totalRouteCount: candidates.count,
            isOptimized: isOptimized
        )
    }

    // MARK: Combined fast path (used by tests and the legacy load path)

    /// O(N) single-pass: scans candidates then builds overlays in one call.
    nonisolated static func buildRenderDataFast(
        for dateSet: Set<String>,
        export: AppExport,
        filter: AppExportQueryFilter?
    ) -> OverviewMapRenderData {
        let scanned = scanCandidates(for: dateSet, export: export, filter: filter)
        guard !scanned.candidates.isEmpty else {
            return OverviewMapRenderData(pathOverlays: [], region: scanned.dataRegion, totalRouteCount: 0)
        }
        if Task.isCancelled {
            return OverviewMapRenderData(
                pathOverlays: [], region: scanned.dataRegion, totalRouteCount: scanned.candidates.count
            )
        }
        return buildOverlaysFromCandidates(
            candidates: scanned.candidates,
            totalPointCount: scanned.totalPointCount,
            dataRegion: scanned.dataRegion,
            viewportRegion: nil
        )
    }

    // MARK: Legacy path (used by older tests via buildRenderData)

    nonisolated static func buildRenderData(
        for dates: [String],
        content: AppSessionContent,
        filter: AppExportQueryFilter?
    ) -> OverviewMapRenderData {
        var candidates: [OverviewMapPathCandidate] = []
        var allCoords: [DayMapCoordinate] = []
        var totalPointCount = 0

        for date in dates {
            guard let mapData = content.mapData(for: date, applying: filter) else { continue }
            for overlay in mapData.pathOverlays {
                guard let candidate = makeCandidate(from: overlay) else { continue }
                candidates.append(candidate)
                totalPointCount += overlay.coordinates.count
                allCoords.append(contentsOf: overlay.coordinates)
            }
        }

        let region = computeRegion(from: allCoords)
        guard !candidates.isEmpty else {
            return OverviewMapRenderData(pathOverlays: [], region: region, totalRouteCount: 0)
        }

        let profile = OverviewMapRenderProfile.resolve(
            routeCount: candidates.count,
            totalPointCount: totalPointCount
        )
        let selected = selectCandidates(candidates, viewport: region, profile: profile)
        let pathOverlays = selected.compactMap { candidate in
            makeOverlay(from: candidate, profile: profile, routeCount: selected.count)
        }
        let isCapped = pathOverlays.count < candidates.count
        let isOptimized = profile.simplificationEpsilonM > 30 || profile.maxPolylinePoints < 220 || isCapped

        return OverviewMapRenderData(
            pathOverlays: pathOverlays,
            region: region,
            totalRouteCount: candidates.count,
            isOptimized: isOptimized
        )
    }

    // MARK: Private helpers

    private nonisolated static func makeCandidate(from overlay: DayMapPathOverlay) -> OverviewMapPathCandidate? {
        guard overlay.coordinates.count >= 2 else { return nil }

        let coordinates = overlay.coordinates.map {
            CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)
        }
        guard coordinates.count >= 2 else { return nil }

        var pathMinLat = coordinates[0].latitude, pathMaxLat = coordinates[0].latitude
        var pathMinLon = coordinates[0].longitude, pathMaxLon = coordinates[0].longitude
        for coord in coordinates.dropFirst() {
            if coord.latitude < pathMinLat { pathMinLat = coord.latitude }
            if coord.latitude > pathMaxLat { pathMaxLat = coord.latitude }
            if coord.longitude < pathMinLon { pathMinLon = coord.longitude }
            if coord.longitude > pathMaxLon { pathMaxLon = coord.longitude }
        }

        // Same P0-EX-2 cap as scanCandidates: stride-decimate the
        // approximateDistance input when distanceM is missing and the
        // overlay is unusually point-dense.
        let coordsForScoreBase: [CLLocationCoordinate2D]
        if overlay.distanceM == nil, coordinates.count > OverviewMapPreparation.scoreSamplingCap {
            coordsForScoreBase = strideDecimate(coordinates, maxPoints: OverviewMapPreparation.scoreSamplingCap)
        } else {
            coordsForScoreBase = coordinates
        }
        let scoreBase = overlay.distanceM ?? approximateDistance(for: coordsForScoreBase)
        let pointWeight = log(Double(max(overlay.coordinates.count, 2)))
        let midpointIndex = coordinates.count / 2
        var hasher = Hasher()
        hasher.combine(overlay.activityType)
        hasher.combine(overlay.coordinates.count)
        hasher.combine(overlay.distanceM ?? 0)
        hasher.combine(coordinates.first?.latitude ?? 0)
        hasher.combine(coordinates.first?.longitude ?? 0)
        hasher.combine(coordinates[midpointIndex].latitude)
        hasher.combine(coordinates[midpointIndex].longitude)
        hasher.combine(coordinates.last?.latitude ?? 0)
        hasher.combine(coordinates.last?.longitude ?? 0)

        // Parse parallel ISO timestamps when present so the Tempo layer can
        // derive per-coordinate speeds on the legacy code path as well.
        let parsedTimes: [Date?]? = {
            guard overlay.timestamps.count == overlay.coordinates.count, !overlay.timestamps.isEmpty else {
                return nil
            }
            let parsed: [Date?] = overlay.timestamps.map { OverviewMapPreparation.parseISO($0) }
            return parsed.contains(where: { $0 != nil }) ? parsed : nil
        }()

        return OverviewMapPathCandidate(
            signature: hasher.finalize(),
            fullCoordinates: coordinates,
            timestamps: parsedTimes,
            midpoint: coordinates[midpointIndex],
            boundsMinLat: pathMinLat,
            boundsMaxLat: pathMaxLat,
            boundsMinLon: pathMinLon,
            boundsMaxLon: pathMaxLon,
            activityType: overlay.activityType,
            score: scoreBase + pointWeight * 100
        )
    }

    /// Selects up to `overlayLimit` candidates.
    /// When `viewport` is provided, routes whose bounding box intersects the viewport are
    /// prioritised — this ensures long routes crossing the viewport edge are included
    /// even when their midpoint lies outside the visible area.
    private nonisolated static func selectCandidates(
        _ candidates: [OverviewMapPathCandidate],
        viewport: MKCoordinateRegion?,
        profile: OverviewMapRenderProfile
    ) -> [OverviewMapPathCandidate] {
        let sorted = candidates.sorted { $0.score > $1.score }
        guard sorted.count > profile.overlayLimit else { return sorted }

        if let vp = viewport {
            let inViewport = sorted.filter { boundsIntersect(vp, candidate: $0) }
            if inViewport.count >= profile.overlayLimit {
                return Array(inViewport.prefix(profile.overlayLimit))
            }
            if !inViewport.isEmpty {
                let remainder = sorted
                    .filter { !boundsIntersect(vp, candidate: $0) }
                    .prefix(profile.overlayLimit - inViewport.count)
                return inViewport + Array(remainder)
            }
        }

        return Array(sorted.prefix(profile.overlayLimit))
    }

    /// Returns true when the candidate's axis-aligned bounding box overlaps the given region.
    private nonisolated static func boundsIntersect(
        _ region: MKCoordinateRegion,
        candidate: OverviewMapPathCandidate
    ) -> Bool {
        let vpMinLat = region.center.latitude - region.span.latitudeDelta / 2
        let vpMaxLat = region.center.latitude + region.span.latitudeDelta / 2
        let vpMinLon = region.center.longitude - region.span.longitudeDelta / 2
        let vpMaxLon = region.center.longitude + region.span.longitudeDelta / 2
        return candidate.boundsMinLat <= vpMaxLat
            && candidate.boundsMaxLat >= vpMinLat
            && candidate.boundsMinLon <= vpMaxLon
            && candidate.boundsMaxLon >= vpMinLon
    }

    private nonisolated static func makeOverlay(
        from candidate: OverviewMapPathCandidate,
        profile: OverviewMapRenderProfile,
        routeCount: Int,
        latitudeDelta: Double? = nil
    ) -> OverviewMapPathOverlay? {
        let simplified = PathSimplification.douglasPeucker(
            candidate.fullCoordinates,
            epsilon: profile.epsilon(latitudeDelta: latitudeDelta)
        )
        let decimated = decimate(simplified, maxPoints: profile.maxPolylinePoints)
        guard decimated.count >= 2 else { return nil }
        // Build per-coordinate speed samples aligned to the final decimated
        // coords when the source path carried per-point timestamps. Cap at
        // ≤500 coords (= ≤499 segments) to keep the MapKit overlay budget
        // reasonable on dense routes; beyond that the renderer falls back to
        // the uniform Tempo tint.
        let speedSamples: [Double]?
        if let times = candidate.timestamps,
           times.count == candidate.fullCoordinates.count,
           decimated.count <= 500 {
            speedSamples = SimplifiedSpeedSampler.speedSamples(
                rawCoords: candidate.fullCoordinates,
                rawTimestamps: times,
                simplifiedCoords: decimated
            )
        } else {
            speedSamples = nil
        }
        return OverviewMapPathOverlay(
            coordinates: decimated,
            activityType: candidate.activityType,
            speedSamples: speedSamples,
            routeCount: routeCount
        )
    }

    /// Stride-decimates `coordinates` to ≤ `maxPoints` and, when `parallel`
    /// is supplied, returns a same-shaped parallel array preserving
    /// alignment. Used to keep `OverviewMapPathCandidate.timestamps` aligned
    /// to its `fullCoordinates` after the scan-time RAM cap.
    nonisolated static func strideDecimateParallel(
        _ coordinates: [CLLocationCoordinate2D],
        parallel: [Date?]?,
        maxPoints: Int
    ) -> ([CLLocationCoordinate2D], [Date?]?) {
        guard coordinates.count > maxPoints, maxPoints >= 2 else {
            // Even on the no-decimate path, only return timestamps that
            // actually match the coord count — otherwise downstream
            // alignment guards would discard them anyway.
            if let p = parallel, p.count == coordinates.count {
                return (coordinates, p)
            }
            return (coordinates, parallel == nil ? nil : nil)
        }
        let step = max(1, Int(ceil(Double(coordinates.count - 1) / Double(maxPoints - 1))))
        var resultCoords: [CLLocationCoordinate2D] = []
        var resultTimes: [Date?] = []
        resultCoords.reserveCapacity(maxPoints)
        if parallel != nil { resultTimes.reserveCapacity(maxPoints) }
        var index = 0
        while index < coordinates.count - 1 {
            resultCoords.append(coordinates[index])
            if let p = parallel, p.count == coordinates.count {
                resultTimes.append(p[index])
            }
            index += step
        }
        let lastIdx = coordinates.count - 1
        resultCoords.append(coordinates[lastIdx])
        if let p = parallel, p.count == coordinates.count {
            resultTimes.append(p[lastIdx])
        }
        if parallel != nil, resultTimes.count == resultCoords.count {
            return (resultCoords, resultTimes)
        }
        return (resultCoords, nil)
    }

    /// ISO-8601 parser shared by the scan and legacy paths. Tries the
    /// fractional-seconds variant first (matches Google Timeline export
    /// shape), then falls back to the plain ISO formatter.
    nonisolated static func parseISO(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if let d = Self.isoFractional.date(from: value) { return d }
        return Self.isoPlain.date(from: value)
    }

    nonisolated static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated static let isoPlain: ISO8601DateFormatter = ISO8601DateFormatter()

    /// Stride-based decimation used during the scan phase to bound how many
    /// points each `OverviewMapPathCandidate` keeps in `fullCoordinates`.
    /// Linear, non-allocating beyond the result array — and crucially does
    /// not touch the score input (the score is computed on the un-decimated
    /// coordinates so dense paths don't lose priority).
    nonisolated static func strideDecimate(
        _ coordinates: [CLLocationCoordinate2D],
        maxPoints: Int
    ) -> [CLLocationCoordinate2D] {
        guard coordinates.count > maxPoints, maxPoints >= 2 else { return coordinates }
        let step = max(1, Int(ceil(Double(coordinates.count - 1) / Double(maxPoints - 1))))
        var result: [CLLocationCoordinate2D] = []
        result.reserveCapacity(maxPoints)
        var index = 0
        while index < coordinates.count - 1 {
            result.append(coordinates[index])
            index += step
        }
        result.append(coordinates[coordinates.count - 1])
        return result
    }

    private nonisolated static func decimate(
        _ coordinates: [CLLocationCoordinate2D],
        maxPoints: Int
    ) -> [CLLocationCoordinate2D] {
        guard coordinates.count > maxPoints, maxPoints >= 2 else { return coordinates }
        let step = max(1, Int(ceil(Double(coordinates.count - 1) / Double(maxPoints - 1))))
        var result: [CLLocationCoordinate2D] = []
        result.reserveCapacity(maxPoints)
        var index = 0
        while index < coordinates.count - 1 {
            result.append(coordinates[index])
            index += step
        }
        result.append(coordinates[coordinates.count - 1])
        return result
    }

    nonisolated static func computeRegion(from coordinates: [DayMapCoordinate]) -> MKCoordinateRegion? {
        guard let first = coordinates.first else { return nil }
        var minLat = first.lat, maxLat = first.lat
        var minLon = first.lon, maxLon = first.lon
        for coordinate in coordinates {
            minLat = min(minLat, coordinate.lat)
            maxLat = max(maxLat, coordinate.lat)
            minLon = min(minLon, coordinate.lon)
            maxLon = max(maxLon, coordinate.lon)
        }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.3, 0.01),
            longitudeDelta: max((maxLon - minLon) * 1.3, 0.01)
        )
        return MKCoordinateRegion(center: center, span: span)
    }

    /// Sum of great-circle hops between consecutive coordinates. Uses an
    /// inline haversine instead of `CLLocation.distance(from:)` so we do
    /// not allocate two `CLLocation` objects per coordinate pair on the
    /// distance-fallback path (paths without a precomputed `distanceM`).
    /// Cap on the number of coordinates fed into `approximateDistance`
    /// when a Path/Overlay has no pre-computed `distanceM`. See the
    /// inline comment at the use site for the tradeoff rationale.
    /// Exposed `internal` (not public) so tests can assert that the
    /// sampling kicks in.
    internal nonisolated static let scoreSamplingCap = 1024

    internal nonisolated static func approximateDistance(for coordinates: [CLLocationCoordinate2D]) -> Double {
        guard coordinates.count >= 2 else { return 0 }
        let earthRadiusMeters = 6_371_000.0
        var total = 0.0
        var iterator = coordinates.makeIterator()
        guard var previous = iterator.next() else { return 0 }
        while let current = iterator.next() {
            let lat1 = previous.latitude * .pi / 180.0
            let lat2 = current.latitude * .pi / 180.0
            let dLat = (current.latitude - previous.latitude) * .pi / 180.0
            let dLon = (current.longitude - previous.longitude) * .pi / 180.0
            let sinDLat = sin(dLat / 2)
            let sinDLon = sin(dLon / 2)
            let a = sinDLat * sinDLat + cos(lat1) * cos(lat2) * sinDLon * sinDLon
            let c = 2 * atan2(sqrt(a), sqrt(1 - a))
            total += earthRadiusMeters * c
            previous = current
        }
        return total
    }
}

#endif
