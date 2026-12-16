import LH2GPXCore
import MapKit
import SwiftData
import SwiftUI

/// Gelände-Karte: Apple-Karte mit Relief, eigenen Höhenlinien, Wegen und Orten.
/// Nutzt MKMapView, weil nur dort eigene Kachel-Overlays möglich sind.
struct TerrainMapView: UIViewRepresentable {
    @Environment(\.motionPolicy) private var motion
    let tracks: [Track]
    let visits: [Visit]
    /// Punkte einer laufenden Aufnahme.
    var livePoints: [TrackPoint] = []
    var showsUserLocation = false
    /// Platz unten für Bedienelemente über der Karte.
    var bottomPadding: CGFloat = 220
    /// Alle Wege dünn und halbtransparent: häufige Strecken leuchten kräftiger.
    var heatmap: HeatmapIndex? = nil
    var heatRevision: UUID? = nil
    var contentRevision: UUID? = nil
    var onGeometryIssue: ((Int) -> Void)? = nil
    var deferContentUpdates = false
    var fitRequest: Int = 0
    var attributionInset: CGFloat = 0
    /// Meldet den sichtbaren Ausschnitt (z. B. für Offline-Gebiete).
    var onRegionChange: ((MKMapRect) -> Void)?
    /// Aufnahmeorte von Fotos des Tages.
    var photoLocations: [CLLocationCoordinate2D] = []

    @AppStorage(AppSettings.contoursKey) private var showContours = true
    @AppStorage(AppSettings.mapStyleKey) private var mapStyle = MapStyle.terrain.rawValue
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.showsCompass = true
        map.showsScale = true
        map.delegate = context.coordinator
        map.register(MKAnnotationView.self, forAnnotationViewWithReuseIdentifier: Coordinator.visitID)
        map.register(MKAnnotationView.self, forAnnotationViewWithReuseIdentifier: Coordinator.clusterID)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.bottomPadding = bottomPadding
        coordinator.updateMotion(camera: motion.camera, layers: motion.level >= .balanced, on: map)
        if context.coordinator.attributionInset != attributionInset {
            context.coordinator.attributionInset = attributionInset
            var margins = map.directionalLayoutMargins
            margins.bottom = attributionInset + 8
            map.directionalLayoutMargins = margins
        }
        coordinator.onRegionChange = onRegionChange
        coordinator.updateAppearance(on:map,dark:colorScheme == .dark)
        coordinator.updateStyle(on: map, style: MapStyle(rawValue: mapStyle) ?? .terrain)
        coordinator.updateContours(on: map, enabled: showContours && heatmap == nil, isDark: colorScheme == .dark)
        let changed = coordinator.syncHeatmap(on: map, index: heatmap, revision: heatRevision, dark: colorScheme == .dark)
        if !deferContentUpdates {
            coordinator.updateContent(on:map,tracks:tracks,visits:visits,revision:contentRevision,onIssue:onGeometryIssue,fit:!changed && heatmap == nil && !showsUserLocation)
        }
        coordinator.showNormalTracks(on:map,visible:heatmap == nil)
        coordinator.updateVisitVisibility(on:map)
        coordinator.updatePhotos(on: map, locations: photoLocations)
        coordinator.updateLive(on: map, points: livePoints)
        coordinator.handleFitRequest(fitRequest, on: map)
        if map.showsUserLocation != showsUserLocation {
            map.showsUserLocation = showsUserLocation
            if showsUserLocation { map.setUserTrackingMode(.follow, animated: motion.camera) }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    static func dismantleUIView(_ map:MKMapView,coordinator:Coordinator) {
        coordinator.cancelPreparation()
        map.delegate = nil
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        static let visitID = "visit"
        static let clusterID = "visitCluster"
        private nonisolated struct TrackSnapshot: Sendable {
            let data:Data?
            let estimated:Bool
        }
        private struct TrackKey: Equatable {
            let id:PersistentIdentifier
            let count:Int
            let start:Date?
            let end:Date?
            let meters:Double
            let estimated:Bool
        }
        private var trackKey:[TrackKey]?
        private var contentRevision: UUID?
        private struct VisitKey: Equatable {
            let id: PersistentIdentifier
            let latitude: Double
            let longitude: Double
            let name: String?
            let waypoint: Bool
        }
        private var visitKey:[VisitKey]?
        private var visitAnnotations:[MKPointAnnotation] = []
        private var visitsVisible:Bool?
        private var prepared:[AdaptiveTrackOverlay] = []
        private var prepareTask:Task<Void,Never>?
        private var prepareRevision = UUID()
        private var normalVisible = true
        private var dark = false
        private var cameraRevision = 0
        private var lastFitRequest = 0
        private var pendingExplicitFit = false
        private var hasFittedContent = false

        private var contourOverlay: ContourTileOverlay?
        private var liveTail: [TrackPolyline] = []
        private var liveCount = 0
        private var liveCommitted = 0
        private var liveChunks: [TrackPolyline] = []
        private var style: MapStyle?
        private(set) var animateCamera = false
        private var animateLayers = false
        private var fadeTask: Task<Void, Never>?
        private var fadingRenderers: [MKOverlayRenderer] = []

        func updateMotion(camera: Bool, layers: Bool, on map: MKMapView) {
            animateCamera = camera
            if animateLayers && !layers {
                finishFade()
                for annotation in map.selectedAnnotations {
                    if let view = map.view(for: annotation) {
                        view.layer.removeAllAnimations()
                        view.transform = .identity
                    }
                }
            }
            animateLayers = layers
        }

        private func finishFade() {
            fadeTask?.cancel()
            fadeTask = nil
            for renderer in fadingRenderers { renderer.alpha = 1 }
            fadingRenderers.removeAll()
        }

        // A short, bounded transition only for newly added visible renderers.
        // MapKit retains the geometry and tile caches; no reloadData or path rebuild.
        func mapView(_ mapView: MKMapView, didAdd renderers: [MKOverlayRenderer]) {
            guard animateLayers, hasFittedContent || heatRevision != nil else { return }
            let candidates = renderers.filter { $0.overlay is HeatTileOverlay || $0.overlay is AdaptiveTrackOverlay }
            guard !candidates.isEmpty else { return }
            finishFade()
            fadingRenderers = Array(candidates.prefix(3))
            for renderer in fadingRenderers { renderer.alpha = 0.45 }
            fadeTask = Task { [weak self] in
                for step in 1...5 {
                    do { try await Task.sleep(for: .milliseconds(45)) } catch { return }
                    guard let self, !Task.isCancelled, self.animateLayers else { return }
                    let alpha = CGFloat(0.45 + 0.55 * Double(step) / 5)
                    for renderer in self.fadingRenderers { renderer.alpha = alpha }
                }
                self?.fadingRenderers.removeAll()
                self?.fadeTask = nil
            }
        }
        var bottomPadding: CGFloat = 220
        var attributionInset: CGFloat = 0
        private var heatOverlay: HeatTileOverlay?
        var onRegionChange: ((MKMapRect) -> Void)?

        func updateStyle(on map: MKMapView, style: MapStyle) {
            guard style != self.style else { return }
            self.style = style
            switch style {
            case .terrain:
                let configuration = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
                configuration.pointOfInterestFilter = .excludingAll
                map.preferredConfiguration = configuration
            case .hybrid:
                let configuration = MKHybridMapConfiguration(elevationStyle: .realistic)
                configuration.pointOfInterestFilter = .excludingAll
                map.preferredConfiguration = configuration
            case .satellite:
                map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
            }
            if normalVisible {
                map.removeOverlays(map.overlays.filter { $0 is AdaptiveTrackOverlay })
                map.addOverlays(prepared,level:.aboveRoads)
            }
        }

        func updateLive(on map: MKMapView, points: [TrackPoint]) {
            guard points.count != liveCount else { return }
            if points.count < liveCount {
                map.removeOverlays(liveChunks)
                liveChunks = []; liveCommitted = 0
            }
            liveCount = points.count
            map.removeOverlays(liveTail)
            liveTail = []
            func lines(_ range: Range<Int>) -> [TrackPolyline] {
                var result:[TrackPolyline] = []
                var part:[CLLocationCoordinate2D] = []
                var previous:TrackPoint?
                func flush() {
                    if part.count >= 2 {
                        let path = TrackPolyline(coordinates:part,count:part.count); path.isLive = true
                        result.append(path)
                    }
                    part = []
                }
                for point in points[range] {
                    if let previous, !MapRenderProfile.joins(previous,point) { flush() }
                    part.append(CLLocationCoordinate2D(latitude:point.latitude,longitude:point.longitude))
                    previous = point
                }
                flush()
                return result
            }
            guard points.count > 1 else { return }
            while points.count - liveCommitted > 256 {
                let paths = lines(liveCommitted..<(liveCommitted + 257))
                liveChunks += paths; map.addOverlays(paths,level:.aboveRoads)
                liveCommitted += 256
            }
            if points.count - liveCommitted > 1 {
                liveTail = lines(liveCommitted..<points.count)
                map.addOverlays(liveTail,level:.aboveRoads)
            }
        }

        func updateContours(on map: MKMapView, enabled: Bool, isDark: Bool) {
            if let current = contourOverlay, !enabled || current.isDark != isDark {
                current.invalidate()
                map.removeOverlay(current)
                contourOverlay = nil
            }
            guard enabled, contourOverlay == nil else { return }
            let color = UIColor(named: "Contour")?.resolvedColor(with: UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)) ?? .systemOrange
            let overlay = ContourTileOverlay(lineColor: color, isDark: isDark)
            map.addOverlay(overlay, level: .aboveRoads)
            contourOverlay = overlay
            // Wege bleiben über den Höhenlinien.
            for path in map.overlays.filter({ $0 is TrackPolyline || $0 is AdaptiveTrackOverlay }) {
                map.removeOverlay(path)
                map.addOverlay(path,level:.aboveRoads)
            }
        }

        private var photoKey: [String]?

        func updatePhotos(on map: MKMapView, locations: [CLLocationCoordinate2D]) {
            let key = locations.map { "\($0.latitude)|\($0.longitude)" }
            guard key != photoKey else { return }
            photoKey = key
            map.removeAnnotations(map.annotations.filter { $0 is PhotoAnnotation })
            for location in locations {
                let annotation = PhotoAnnotation()
                annotation.coordinate = location
                map.addAnnotation(annotation)
            }
        }

        private var heatRevision: UUID?
        func syncHeatmap(on map: MKMapView, index: HeatmapIndex?, revision: UUID?, dark: Bool) -> Bool {
            let changed = (heatOverlay != nil) != (index != nil) || heatRevision != revision
            if changed, let overlay = heatOverlay {
                map.removeOverlay(overlay)
                heatOverlay = nil
                heatBounds = nil
            }
            heatRevision = revision
            if index == nil { heatBounds = nil }
            if let index { updateHeatmap(on:map,index:index,dark:dark) }
            return changed
        }

        private func updateHeatmap(on map: MKMapView, index: HeatmapIndex, dark: Bool) {
            guard heatOverlay?.dark != dark else { return }
            let initial = heatOverlay == nil
            if let heatOverlay { map.removeOverlay(heatOverlay) }
            let overlay = HeatTileOverlay(index:index,dark:dark)
            heatOverlay = overlay
            if initial || heatBounds == nil {
                let bounds = index.bounds
                let world = MKMapRect.world.size.width
                let rect = MKMapRect(x: bounds.left * world, y: bounds.top * world,
                                     width: (bounds.right - bounds.left) * world,
                                     height: (bounds.bottom - bounds.top) * world)
                heatBounds = rect
                if initial && heatRevision == nil { fitRect(rect, on: map, animated: false) }
            }
            map.addOverlay(overlay, level: .aboveRoads)
        }

        func updateAppearance(on map:MKMapView,dark:Bool) {
            guard self.dark != dark else { return }
            self.dark = dark
            if normalVisible {
                map.removeOverlays(map.overlays.filter { $0 is AdaptiveTrackOverlay })
                map.addOverlays(prepared,level:.aboveRoads)
            }
        }

        func showNormalTracks(on map:MKMapView,visible:Bool) {
            guard visible != normalVisible else { return }
            normalVisible = visible
            if visible { map.addOverlays(prepared,level:.aboveRoads) }
            else { map.removeOverlays(map.overlays.filter { $0 is AdaptiveTrackOverlay }) }
        }

        func updateContent(on map:MKMapView,tracks:[Track],visits:[Visit],revision:UUID?,onIssue:((Int)->Void)?,fit:Bool) {
            let nextTracks = tracks.map { TrackKey(id:$0.persistentModelID,count:$0.pointCount,start:$0.startDate,end:$0.endDate,meters:$0.distanceMeters.isFinite ? $0.distanceMeters : 0,estimated:$0.isGoogleActivity) }
            let nextVisits = visits.map { VisitKey(id:$0.persistentModelID,latitude:$0.latitude,longitude:$0.longitude,name:$0.name,waypoint:$0.isWaypoint) }
            let visitsChanged = nextVisits != visitKey
            if visitsChanged {
                visitKey = nextVisits
                map.removeAnnotations(visitAnnotations)
                visitAnnotations = []
                visitsVisible = nil
                for visit in visits {
                    let p = TrackPoint(latitude:visit.latitude,longitude:visit.longitude)
                    guard p.isValid else { continue }
                    let annotation = visit.isWaypoint ? WaypointAnnotation() : MKPointAnnotation()
                    annotation.coordinate = CLLocationCoordinate2D(latitude:visit.latitude,longitude:visit.longitude)
                    annotation.title = visit.name
                    visitAnnotations.append(annotation)
                }
                updateVisitVisibility(on:map)
            }
            guard nextTracks != trackKey || contentRevision != revision else {
                if visitsChanged && fit { zoomToContent(map) }
                return
            }
            if trackKey?.map(\.id) != nextTracks.map(\.id) {
                map.removeOverlays(map.overlays.filter { $0 is AdaptiveTrackOverlay })
                prepared = []
            }
            trackKey = nextTracks; contentRevision = revision
            prepareTask?.cancel()
            prepareTask = nil
            prepareRevision = UUID()
            let revision = prepareRevision, camera = cameraRevision
            let snapshots = tracks.map { TrackSnapshot(data:$0.pointData,estimated:$0.isGoogleActivity) }
            if snapshots.isEmpty {
                map.removeOverlays(map.overlays.filter { $0 is AdaptiveTrackOverlay })
                prepared = []
                if fit { zoomToContent(map) }
                return
            }
            let worker = Task.detached(priority:.userInitiated) { () throws -> ([MapRenderPath],[MapRenderPath],Int) in
                var recorded:[MapRenderPath] = [], estimated:[MapRenderPath] = []
                var unreadable = 0
                for item in snapshots {
                    try Task.checkCancellation()
                    guard let data = item.data,let points = try? PointCodec.decode(data) else { unreadable += 1; continue }
                    let paths = try MapRenderPath.build(points,estimated:item.estimated)
                    if item.estimated { estimated += paths } else { recorded += paths }
                }
                return (recorded,estimated,unreadable)
            }
            prepareTask = Task { [weak self,weak map] in
                let result = try? await withTaskCancellationHandler(operation:{ try await worker.value },onCancel:{ worker.cancel() })
                guard let self,let map,!Task.isCancelled,revision == self.prepareRevision else { return }
                self.prepareTask = nil
                guard let result else {
                    onIssue?(snapshots.count)
                    return
                }
                onIssue?(result.2)
                map.removeOverlays(map.overlays.filter { $0 is AdaptiveTrackOverlay })
                self.prepared = []
                if !result.1.isEmpty { self.prepared.append(AdaptiveTrackOverlay(paths:result.1,estimated:true)) }
                if !result.0.isEmpty { self.prepared.append(AdaptiveTrackOverlay(paths:result.0,estimated:false)) }
                if self.normalVisible { map.addOverlays(self.prepared,level:.aboveRoads) }
                // Do not jump the camera after the user has panned during an async load.
                self.prepareTask = nil
                if self.pendingExplicitFit && self.normalVisible {
                    self.pendingExplicitFit = false; self.zoomToContent(map,explicit:true)
                } else if fit && camera == self.cameraRevision && self.normalVisible { self.zoomToContent(map) }
            }
        }

        func handleFitRequest(_ request: Int, on map: MKMapView) {
            guard request != lastFitRequest else { return }
            lastFitRequest = request
            cameraRevision += 1
            if heatOverlay != nil {
                // Heat tiles cover the world; use the actual heat bounds instead.
                if let bounds = heatBounds { fitRect(bounds, on: map, animated: animateCamera) }
            } else {
                pendingExplicitFit = prepareTask != nil
                zoomToContent(map, explicit: true)
            }
        }

        private var heatBounds: MKMapRect?
        private func fitRect(_ source: MKMapRect, on map: MKMapView, animated: Bool) {
            guard !source.isNull, source.size.width >= 0, source.size.height >= 0 else { return }
            let minimum = 2_000 * MKMapPointsPerMeterAtLatitude(source.origin.coordinate.latitude)
            let rect = source.insetBy(dx:-max(0,minimum-source.size.width)/2,dy:-max(0,minimum-source.size.height)/2)
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 60, left: 40, bottom: min(bottomPadding, map.bounds.height * 0.45), right: 40), animated: animated)
        }

        private func zoomToContent(_ map: MKMapView, explicit: Bool = false) {
            var rect = MKMapRect.null
            for overlay in map.overlays where overlay is AdaptiveTrackOverlay {
                rect = rect.union(overlay.boundingMapRect)
            }
            for annotation in map.annotations where annotation is MKPointAnnotation {
                let point = MKMapPoint(annotation.coordinate)
                rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
            }
            guard !rect.isNull else { return }
            fitRect(rect, on: map, animated: animateCamera && (explicit || hasFittedContent))
            hasFittedContent = true
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tiles)
            }
            if let path = overlay as? AdaptiveTrackOverlay {
                let highContrast = dark || style == .hybrid || style == .satellite
                let color = highContrast
                    ? UIColor(red:0.55,green:0.96,blue:0.80,alpha:path.estimated ? 0.88 : 1)
                    : UIColor(red:0.02,green:0.37,blue:0.29,alpha:path.estimated ? 0.82 : 1)
                let casing = highContrast
                    ? UIColor(red:0.015,green:0.065,blue:0.09,alpha:0.85)
                    : UIColor.white.withAlphaComponent(0.92)
                return AdaptiveTrackRenderer(geometry:path,ink:color.cgColor,casing:casing.cgColor)
            }
            if let polyline = overlay as? TrackPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = polyline.isLive ? .systemRed : UIColor(named: "AccentColor")
                renderer.lineWidth = 3
                renderer.lineCap = .round
                renderer.lineJoin = .round
                if polyline.isDashed { renderer.lineDashPattern = [6, 8] }
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func updateVisitVisibility(on map:MKMapView) {
            let width = map.visibleMapRect.size.width
            let zoom = MapRenderProfile.zoom(scale:width>0 ? Double(map.bounds.width)/width : 0,
                                             worldWidth:MKMapRect.world.size.width)
            let visible = MapRenderProfile.showVisitMarkers(heatmap:heatOverlay != nil,zoom:zoom)
            guard visitsVisible != visible else { return }
            visitsVisible = visible
            map.removeAnnotations(visitAnnotations)
            map.addAnnotations(visible ? visitAnnotations : visitAnnotations.filter { $0 is WaypointAnnotation })
        }

        func cancelPreparation() {
            finishFade()
            prepareTask?.cancel()
            contourOverlay?.invalidate()
            prepareRevision = UUID()
        }
        func mapView(_ mapView:MKMapView,regionWillChangeAnimated animated:Bool) {
            // MapKit also sends initial/programmatic region changes. Only
            // active user gestures veto an asynchronous fit.
            func interacting(_ view:UIView) -> Bool {
                (view.gestureRecognizers ?? []).contains { $0.state == .began || $0.state == .changed } ||
                    view.subviews.contains(where:interacting)
            }
            if interacting(mapView) { cameraRevision += 1; pendingExplicitFit = false }
        }
        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            updateVisitVisibility(on:mapView)
            onRegionChange?(mapView.visibleMapRect)
        }

        private let markerCache = NSCache<NSString,UIImage>()

        private func markerImage(symbol:String,count:Int? = nil,kind:String) -> UIImage {
            let number = count.map { $0>999 ? "999+" : String($0) }
            let key = (kind + "|" + (number ?? symbol)) as NSString
            if let cached = markerCache.object(forKey:key) { return cached }
            markerCache.countLimit = 160
            let size:CGFloat = count == nil ? (kind == "visit" ? 24 : 28) : ((count ?? 0)>99 ? 36 : 32)
            let fill:UIColor
            switch kind {
            case "waypoint": fill = UIColor(red:0.08,green:0.43,blue:0.32,alpha:1)
            case "photo": fill = UIColor(red:0.19,green:0.39,blue:0.62,alpha:1)
            case "cluster": fill = UIColor(red:0.14,green:0.23,blue:0.31,alpha:1)
            default: fill = UIColor(red:0.60,green:0.34,blue:0.14,alpha:1)
            }
            let image = UIGraphicsImageRenderer(size:CGSize(width:size+6,height:size+6)).image { renderer in
                let cg = renderer.cgContext
                let rect = CGRect(x:3,y:2,width:size,height:size)
                cg.setShadow(offset:CGSize(width:0,height:1),blur:2,color:UIColor.black.withAlphaComponent(0.45).cgColor)
                fill.setFill()
                UIBezierPath(ovalIn:rect).fill()
                cg.setShadow(offset:.zero,blur:0,color:nil)
                UIColor.white.withAlphaComponent(0.94).setStroke()
                let outline = UIBezierPath(ovalIn:rect.insetBy(dx:0.75,dy:0.75))
                outline.lineWidth = 1.5
                outline.stroke()
                if let number {
                    let attributes:[NSAttributedString.Key:Any] = [.font:UIFont.monospacedDigitSystemFont(ofSize:(count ?? 0)>99 ? 10 : 12,weight:.semibold),.foregroundColor:UIColor.white]
                    let text = number as NSString, measured = text.size(withAttributes:attributes)
                    text.draw(at:CGPoint(x:rect.midX-measured.width/2,y:rect.midY-measured.height/2),withAttributes:attributes)
                } else if let icon = UIImage(systemName:symbol,withConfiguration:UIImage.SymbolConfiguration(pointSize:11,weight:.semibold))?.withTintColor(.white,renderingMode:.alwaysOriginal) {
                    icon.draw(at:CGPoint(x:rect.midX-icon.size.width/2,y:rect.midY-icon.size.height/2))
                }
            }
            markerCache.setObject(image,forKey:key)
            return image
        }

        func mapView(_ mapView:MKMapView,viewFor annotation:any MKAnnotation) -> MKAnnotationView? {
            let de = Locale.current.language.languageCode == .german
            if let cluster = annotation as? MKClusterAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier:Self.clusterID,for:cluster)
                let count = cluster.memberAnnotations.count
                view.transform = .identity
                view.image = markerImage(symbol:"",count:count,kind:"cluster")
                view.centerOffset = .zero
                view.clusteringIdentifier = nil
                view.displayPriority = .defaultHigh
                view.collisionMode = .circle
                view.canShowCallout = false
                view.isAccessibilityElement = true
                view.accessibilityLabel = String(count) + (de ? " Aufenthalte" : " visits")
                view.accessibilityTraits = .button
                return view
            }
            guard annotation is MKPointAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier:Self.visitID,for:annotation)
            let photo = annotation is PhotoAnnotation, waypoint = annotation is WaypointAnnotation
            view.transform = .identity
            view.image = markerImage(symbol:photo ? "camera.fill" : waypoint ? "flag.fill" : "mappin",
                                     kind:photo ? "photo" : waypoint ? "waypoint" : "visit")
            view.centerOffset = .zero
            view.clusteringIdentifier = photo || waypoint ? nil : "visits"
            view.displayPriority = waypoint ? .defaultHigh : .defaultLow
            view.collisionMode = .circle
            let title = annotation.title ?? nil
            view.canShowCallout = !(title ?? "").isEmpty
            view.isAccessibilityElement = true
            view.accessibilityLabel = title ?? (photo ? (de ? "Foto" : "Photo") : waypoint ? (de ? "Wegpunkt" : "Waypoint") : (de ? "Aufenthalt" : "Visit"))
            view.accessibilityTraits = .button
            return view
        }

        func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) {
            view.layer.removeAllAnimations()
            view.transform = .identity
        }

        func mapView(_ mapView:MKMapView,didSelect view:MKAnnotationView) {
            guard let cluster = view.annotation as? MKClusterAnnotation else {
                if animateLayers {
                    UIView.animate(withDuration: 0.18, animations: { view.transform = CGAffineTransform(scaleX: 1.12, y: 1.12) })
                }
                return
            }
            var rect = MKMapRect.null
            for member in cluster.memberAnnotations {
                let p = MKMapPoint(member.coordinate)
                rect = rect.union(MKMapRect(x:p.x,y:p.y,width:1,height:1))
            }
            guard !rect.isNull else { return }
            let minimum = 150*MKMapPointsPerMeterAtLatitude(cluster.coordinate.latitude)
            rect = rect.insetBy(dx:-max(0,minimum-rect.size.width)/2,dy:-max(0,minimum-rect.size.height)/2)
            mapView.deselectAnnotation(cluster,animated:false)
            mapView.setVisibleMapRect(rect,edgePadding:UIEdgeInsets(top:80,left:45,bottom:min(bottomPadding,mapView.bounds.height*0.42),right:45),animated:animateCamera)
        }
    }
}

/// Aufnahmeort eines Fotos.
nonisolated final class PhotoAnnotation: MKPointAnnotation {}

/// Wegpunkt aus einer Aufnahme (eigenes Symbol).
nonisolated final class WaypointAnnotation: MKPointAnnotation {}

/// Linie eines Weges; gestrichelt für Google-Aktivitäten (nur Luftlinie).
nonisolated final class TrackPolyline: MKPolyline {
    var isDashed = false
    var isLive = false
}
