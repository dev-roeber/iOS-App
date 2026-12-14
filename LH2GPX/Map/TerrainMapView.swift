import LH2GPXCore
import MapKit
import SwiftData
import SwiftUI

/// Gelände-Karte: Apple-Karte mit Relief, eigenen Höhenlinien, Wegen und Orten.
/// Nutzt MKMapView, weil nur dort eigene Kachel-Overlays möglich sind.
struct TerrainMapView: UIViewRepresentable {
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
        map.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: Coordinator.visitID)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.bottomPadding = bottomPadding
        if context.coordinator.attributionInset != attributionInset {
            context.coordinator.attributionInset = attributionInset
            var margins = map.directionalLayoutMargins
            margins.bottom = attributionInset + 8
            map.directionalLayoutMargins = margins
        }
        coordinator.onRegionChange = onRegionChange
        coordinator.updateStyle(on: map, style: MapStyle(rawValue: mapStyle) ?? .terrain)
        coordinator.updateContours(on: map, enabled: showContours && heatmap == nil, isDark: colorScheme == .dark)
        let changed = coordinator.syncHeatmap(on: map, index: heatmap, revision: heatRevision, dark: colorScheme == .dark)
        coordinator.updateContent(on: map, tracks: tracks, visits: visits, fit: !changed && heatmap == nil && !showsUserLocation)
        coordinator.updatePhotos(on: map, locations: photoLocations)
        coordinator.updateLive(on: map, points: livePoints)
        if map.showsUserLocation != showsUserLocation {
            map.showsUserLocation = showsUserLocation
            if showsUserLocation { map.setUserTrackingMode(.follow, animated: true) }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        static let visitID = "visit"

        private var contourOverlay: ContourTileOverlay?
        private var contentKey: [PersistentIdentifier] = []
        private var livePolyline: TrackPolyline?
        private var liveCount = 0
        private var style: MapStyle?
        var bottomPadding: CGFloat = 220
        var heatRevision: UUID? = nil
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
        }

        func updateLive(on map: MKMapView, points: [TrackPoint]) {
            guard points.count != liveCount else { return }
            liveCount = points.count
            if let livePolyline { map.removeOverlay(livePolyline) }
            livePolyline = nil
            guard points.count > 1 else { return }
            let coordinates = points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            let polyline = TrackPolyline(coordinates: coordinates, count: coordinates.count)
            polyline.isLive = true
            map.addOverlay(polyline, level: .aboveRoads)
            livePolyline = polyline
        }

        func updateContours(on map: MKMapView, enabled: Bool, isDark: Bool) {
            if let current = contourOverlay, !enabled || current.isDark != isDark {
                map.removeOverlay(current)
                contourOverlay = nil
            }
            guard enabled, contourOverlay == nil else { return }
            let color = UIColor(named: "Contour")?.resolvedColor(with: UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)) ?? .systemOrange
            let overlay = ContourTileOverlay(lineColor: color, isDark: isDark)
            map.addOverlay(overlay, level: .aboveRoads)
            contourOverlay = overlay
            // Wege bleiben über den Höhenlinien.
            for polyline in map.overlays.compactMap({ $0 as? TrackPolyline }) {
                map.removeOverlay(polyline)
                map.addOverlay(polyline, level: .aboveRoads)
            }
        }

        private var photoCount = -1

        func updatePhotos(on map: MKMapView, locations: [CLLocationCoordinate2D]) {
            guard locations.count != photoCount else { return }
            photoCount = locations.count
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
            }
            heatRevision = revision
            if let index { updateHeatmap(on:map,index:index,dark:dark) }
            return changed
        }

        private func updateHeatmap(on map: MKMapView, index: HeatmapIndex, dark: Bool) {
            guard heatOverlay?.dark != dark else { return }
            let initial = heatOverlay == nil
            if let heatOverlay { map.removeOverlay(heatOverlay) }
            let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
            let color = (UIColor(named: "HeatLine") ?? .systemOrange).resolvedColor(with: traits)
            var r: CGFloat = 1, g: CGFloat = 0.4, b: CGFloat = 0, a: CGFloat = 1
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            let rgb = [r, g, b].map { UInt8(clamping: Int($0 * 255)) }
            let overlay = HeatTileOverlay(index: index, dark: dark, color: rgb)
            heatOverlay = overlay
            if initial && heatRevision == nil {
                let bounds = index.bounds
                let world = MKMapRect.world.size.width
                let rect = MKMapRect(x: bounds.left * world, y: bounds.top * world,
                                     width: (bounds.right - bounds.left) * world,
                                     height: (bounds.bottom - bounds.top) * world)
                let minimum = 2000 * MKMapPointsPerMeterAtLatitude(rect.origin.coordinate.latitude)
                let fitted = rect.insetBy(dx: -max(0, minimum - rect.size.width) / 2,
                                          dy: -max(0, minimum - rect.size.height) / 2)
                map.setVisibleMapRect(fitted, edgePadding: UIEdgeInsets(top: 60, left: 40, bottom: bottomPadding, right: 40), animated: false)
            }
            map.addOverlay(overlay, level: .aboveRoads)
        }

        func updateContent(on map: MKMapView, tracks: [Track], visits: [Visit], fit: Bool) {
            let key = tracks.map(\.persistentModelID) + visits.map(\.persistentModelID)
            guard key != contentKey else { return }
            contentKey = key

            map.removeOverlays(map.overlays.filter { ($0 as? TrackPolyline)?.isLive == false })
            map.removeAnnotations(map.annotations.filter { $0 is MKPointAnnotation && !($0 is PhotoAnnotation) })

            // Viele Punkte vereinfachen, damit die Karte flüssig bleibt.
            let totalPoints = tracks.reduce(0) { $0 + $1.pointCount }
            let tolerance = TrackSimplifier.tolerance(forTotalPoints: totalPoints)
            for track in tracks {
                let points = totalPoints > 3_000 ? TrackSimplifier.simplify(track.points, tolerance: tolerance) : track.points
                let coordinates = points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                guard coordinates.count > 1 else { continue }
                let polyline = TrackPolyline(coordinates: coordinates, count: coordinates.count)
                polyline.isDashed = track.isGoogleActivity
                map.addOverlay(polyline, level: .aboveRoads)
            }
            for visit in visits {
                let annotation = visit.isWaypoint ? WaypointAnnotation() : MKPointAnnotation()
                annotation.coordinate = CLLocationCoordinate2D(latitude: visit.latitude, longitude: visit.longitude)
                annotation.title = visit.name
                map.addAnnotation(annotation)
            }
            if fit { zoomToContent(map) }
        }

        private func zoomToContent(_ map: MKMapView) {
            var rect = MKMapRect.null
            for overlay in map.overlays where (overlay as? TrackPolyline)?.isLive == false {
                rect = rect.union(overlay.boundingMapRect)
            }
            for annotation in map.annotations where annotation is MKPointAnnotation {
                let point = MKMapPoint(annotation.coordinate)
                rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
            }
            guard !rect.isNull else { return }
            // Mindestgröße, damit ein einzelner Ort nicht maximal herangezoomt wird.
            let minimum = 2_000 * MKMapPointsPerMeterAtLatitude(rect.origin.coordinate.latitude)
            if rect.size.width < minimum {
                rect = rect.insetBy(dx: -(minimum - rect.size.width) / 2, dy: -(minimum - rect.size.height) / 2)
            }
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 60, left: 40, bottom: bottomPadding, right: 40), animated: false)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tiles)
            }
            if let polyline = overlay as? TrackPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = polyline.isLive ? .systemRed : UIColor(named: "AccentColor")
                renderer.lineWidth = polyline.isDashed ? 4 : 5
                renderer.lineCap = .round
                renderer.lineJoin = .round
                if polyline.isDashed { renderer.lineDashPattern = [6, 8] }
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            onRegionChange?(mapView.visibleMapRect)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if annotation is PhotoAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.visitID, for: annotation) as? MKMarkerAnnotationView
                view?.markerTintColor = UIColor(named: "Weather")
                view?.glyphImage = UIImage(systemName: "camera.fill")
                view?.displayPriority = .defaultLow
                return view
            }
            guard annotation is MKPointAnnotation,
                  let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.visitID, for: annotation) as? MKMarkerAnnotationView
            else { return nil }
            let isWaypoint = annotation is WaypointAnnotation
            view.markerTintColor = isWaypoint ? UIColor(named: "AccentColor") : UIColor(named: "Contour")
            view.glyphImage = UIImage(systemName: isWaypoint ? "flag.fill" : "mappin")
            return view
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
