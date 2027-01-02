import MapKit
import SwiftUI
import UIKit

// The map of the tab "Karte". MKMapView draws tens of thousands of ways in a few overlays and shows pictures such as
// the rain radar; the SwiftUI map needs one view per line and has no overlays of its own.

enum WayStyle: String, CaseIterable { case lines, years, heat }

/// Ten colors that stay apart on light and dark maps; neighbouring years never look alike.
enum YearColor {
    static let all: [UIColor] = [0x2563EB, 0xDB2777, 0x16A34A, 0xF59E0B, 0x7C3AED, 0x0891B2, 0xDC2626, 0x65A30D, 0xC026D3, 0xEA580C].map {
        UIColor(red: CGFloat($0 >> 16) / 255, green: CGFloat($0 >> 8 & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1)
    }
    static func of(_ year: Int) -> UIColor { all[((year % 10) + 10) % 10] }
}

/// Lines with their look.
private final class Strokes: MKMultiPolyline {
    var color = UIColor.orange, width: CGFloat = 3, adds = false, alpha: CGFloat = 1
    static func make(_ lines: [MKPolyline], _ color: UIColor, width: CGFloat = 3, adds: Bool = false) -> Strokes {
        let strokes = Strokes(lines)
        strokes.color = color
        strokes.width = width
        strokes.adds = adds
        return strokes
    }
}

private final class RadarOverlay: NSObject, MKOverlay {
    let boundingMapRect: MKMapRect
    var coordinate: CLLocationCoordinate2D { MKMapPoint(x: boundingMapRect.midX, y: boundingMapRect.midY).coordinate }

    override init() {
        let round = 2 * Double.pi * 6_378_137, world = MKMapSize.world
        let x = { (m: Double) in (m / round + 0.5) * world.width }, y = { (m: Double) in (0.5 - m / round) * world.height }
        boundingMapRect = MKMapRect(x: x(Radar.west), y: y(Radar.north), width: x(Radar.east) - x(Radar.west), height: y(Radar.south) - y(Radar.north))
    }
}

private final class RadarRenderer: MKOverlayRenderer {
    /// MapKit draws on several threads.
    private let lock = NSLock()
    private var picture: CGImage?

    func show(_ image: CGImage?) {
        lock.withLock { picture = image }
        setNeedsDisplay()
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let image = lock.withLock({ picture }) else { return }
        let place = rect(for: overlay.boundingMapRect)
        context.interpolationQuality = .medium
        context.translateBy(x: 0, y: place.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: place.minX, y: 0, width: place.width, height: place.height))
    }
}

private final class PhotoPin: NSObject, MKAnnotation {
    let photo: SyncModel.GalleryPhoto
    let coordinate: CLLocationCoordinate2D
    var title: String? { nil }
    init(_ photo: SyncModel.GalleryPhoto, _ place: CLLocationCoordinate2D) { self.photo = photo; coordinate = place }
}

private final class Dot: NSObject, MKAnnotation {
    enum Kind { case replay, measure, place, goal }
    let kind: Kind
    @objc dynamic var coordinate: CLLocationCoordinate2D
    init(_ kind: Kind, _ place: CLLocationCoordinate2D) { self.kind = kind; coordinate = place }
}

private final class PhotoPinView: MKAnnotationView {
    private let picture = UIImageView(), badge = UILabel()
    private var loading: Task<Void, Never>?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 46, height: 46)
        picture.frame = bounds
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = 11
        picture.layer.borderWidth = 2
        picture.layer.borderColor = UIColor.white.cgColor
        picture.backgroundColor = .secondarySystemBackground
        addSubview(picture)
        badge.font = .systemFont(ofSize: 12, weight: .bold)
        badge.textAlignment = .center
        badge.textColor = .white
        badge.backgroundColor = UIColor(red: 0.13, green: 0.41, blue: 0.29, alpha: 1)
        badge.layer.cornerRadius = 10
        badge.clipsToBounds = true
        addSubview(badge)
        collisionMode = .rectangle
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ photo: SyncModel.GalleryPhoto, count: Int) {
        badge.isHidden = count < 2
        badge.text = count.formatted()
        let width = max(20, badge.intrinsicContentSize.width + 10)
        badge.frame = CGRect(x: 52 - width, y: -6, width: width, height: 20)
        accessibilityLabel = count < 2 ? photo.name ?? "Foto" : "\(count) Fotos"
        picture.image = nil
        loading?.cancel()
        loading = Task { [weak self] in
            let image = await ThumbnailCache.shared.load(url: photo.file, targetSize: 46)
            if !Task.isCancelled { self?.picture.image = image }
        }
    }
}

/// Owns the map view. Pages tell it what changes; nothing is drawn again that stays the same.
@MainActor
final class MapPilot: NSObject, ObservableObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
    let map = MKMapView()
    /// Place and the width of a finger in metres.
    var onTap: ((CLLocationCoordinate2D, Double) -> Void)?
    var onHold: ((CLLocationCoordinate2D) -> Void)?
    var onPhotos: (([SyncModel.GalleryPhoto]) -> Void)?
    var onTouch: (() -> Void)?
    var onPlace: ((CLLocation) -> Void)?
    @Published private(set) var tilted = false
    @Published private(set) var locating = false

    private var ways: [Strokes] = []
    private var chosen: [Strokes] = []
    private var live: [Strokes] = []
    private var guide: [Strokes] = []
    private var goal: Dot?
    private var zones: [MKCircle] = []
    private var radar: RadarOverlay?
    private weak var radarRenderer: RadarRenderer?
    private var radarImage: CGImage?
    private var photos: [UUID: PhotoPin] = [:]
    private var measured: [MKAnnotation] = []
    private var measureLine: MKGeodesicPolyline?
    private var pin: Dot?
    private var look: MapLook?
    private var dark = false
    private var replay: Replay?
    private var played: [Strokes] = []
    private var playing: MKPolyline?
    private var playedCount = 0
    private var playingIndex = -1
    private var dot: Dot?
    private var still: Bool { UIAccessibility.isReduceMotionEnabled }

    override init() {
        super.init()
        map.delegate = self
        map.showsUserLocation = true
        map.showsCompass = false
        map.showsScale = true
        map.register(PhotoPinView.self, forAnnotationViewWithReuseIdentifier: "photo")
        let twice = UITapGestureRecognizer(target: nil, action: nil)
        twice.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.require(toFail: twice)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(touched)), pinch = UIPinchGestureRecognizer(target: self, action: #selector(touched))
        for gesture in [twice, tap, hold, pan, pinch] {
            gesture.delegate = self
            gesture.cancelsTouchesInView = false
            map.addGestureRecognizer(gesture)
        }
    }

    // MARK: Gestures

    nonisolated func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    nonisolated func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        MainActor.assumeIsolated {
            guard gesture is UITapGestureRecognizer || gesture is UILongPressGestureRecognizer else { return true }
            var view = touch.view
            while let current = view {
                if current is MKAnnotationView || current is UIControl { return false }
                view = current.superview
            }
            return true
        }
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let spot = gesture.location(in: map)
        let here = map.convert(spot, toCoordinateFrom: map), edge = map.convert(CGPoint(x: spot.x + 22, y: spot.y), toCoordinateFrom: map)
        guard CLLocationCoordinate2DIsValid(here), CLLocationCoordinate2DIsValid(edge) else { return }
        onTap?(here, MKMapPoint(here).distance(to: MKMapPoint(edge)))
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let here = map.convert(gesture.location(in: map), toCoordinateFrom: map)
        if CLLocationCoordinate2DIsValid(here) { onHold?(here) }
    }

    @objc private func touched(_ gesture: UIGestureRecognizer) { if gesture.state == .began { onTouch?() } }

    // MARK: Look

    func setLook(_ look: MapLook, dark: Bool) {
        guard self.look != look || self.dark != dark else { return }
        self.look = look
        self.dark = dark
        map.overrideUserInterfaceStyle = dark ? .dark : .unspecified
        switch look {
        case .standard:
            let plain = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: dark ? .muted : .default)
            if dark { plain.pointOfInterestFilter = .excludingAll }
            map.preferredConfiguration = plain
        case .imagery: map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        case .hybrid:
            let names = MKHybridMapConfiguration(elevationStyle: .realistic)
            if dark { names.pointOfInterestFilter = .excludingAll }
            map.preferredConfiguration = names
        }
    }

    /// Room for the controls, so that Apple's mark and the scale stay visible.
    func setRoom(top: CGFloat, bottom: CGFloat) {
        let margins = UIEdgeInsets(top: top, left: 12, bottom: bottom, right: 64)
        if map.layoutMargins != margins { map.layoutMargins = margins }
    }

    // MARK: Lines

    /// Made off the main thread, because a whole life may be a million points.
    struct Drawing: @unchecked Sendable { fileprivate let strokes: [Strokes]; fileprivate let focus: MKMapRect }

    nonisolated static func draw(_ list: [MapWay], style: WayStyle, calendar: Calendar) -> Drawing {
        let lines = list.map { line($0.way.places) }
        var strokes: [Strokes] = []
        switch style {
        case .lines: if !lines.isEmpty { strokes = [Strokes.make(lines, UIColor(LHTheme.trackLine))] }
        case .years:
            var groups: [Int: [MKPolyline]] = [:]
            for (way, line) in zip(list, lines) { groups[calendar.component(.year, from: way.way.start), default: []].append(line) }
            strokes = groups.sorted { $0.key < $1.key }.map { Strokes.make($0.value, YearColor.of($0.key)) }
        case .heat:
            // Lines of one layer do not add up where they cross. One layer alone is dark orange, several turn bright yellow.
            strokes = (0..<12).compactMap { layer in
                let part = stride(from: layer, to: lines.count, by: 12).map { lines[$0] }
                return part.isEmpty ? nil : Strokes.make(part, UIColor(red: 1, green: 0.42, blue: 0.10, alpha: 0.6), adds: true)
            }
        }
        // Everything on one screen would only show dots after a journey: begin with the newest ways.
        var focus = MKMapRect.null
        for line in lines.suffix(30).reversed() {
            let next = focus.union(line.boundingMapRect)
            if !focus.isNull, max(next.width, next.height) > 300_000 * MKMapPointsPerMeterAtLatitude(50) { break }
            focus = next
        }
        return Drawing(strokes: strokes, focus: focus)
    }

    nonisolated static func line(_ places: [Float]) -> MKPolyline {
        let list = stride(from: 0, to: places.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: Double(places[$0]), longitude: Double(places[$0 + 1])) }
            .filter(CLLocationCoordinate2DIsValid)
        return MKPolyline(coordinates: list, count: list.count)
    }

    func show(_ drawing: Drawing) {
        map.removeOverlays(ways)
        ways = drawing.strokes
        // Below the running recording and the chosen track.
        for strokes in ways.reversed() { map.insertOverlay(strokes, at: radar == nil ? 0 : 1, level: .aboveRoads) }
        dim()
    }

    /// The other ways step back behind a chosen one or while playing.
    private func dim() {
        let alpha: CGFloat = replay != nil ? 0.16 : chosen.isEmpty ? 1 : 0.35
        for strokes in ways where strokes.alpha != alpha {
            strokes.alpha = alpha
            map.renderer(for: strokes)?.alpha = alpha
        }
    }

    func choose(_ pieces: [(color: UIColor, coordinates: [CLLocationCoordinate2D])]) {
        map.removeOverlays(chosen)
        var groups: [UIColor: [MKPolyline]] = [:]
        for piece in pieces { groups[piece.color, default: []].append(MKPolyline(coordinates: piece.coordinates, count: piece.coordinates.count)) }
        chosen = groups.map { Strokes.make($0.value, $0.key, width: 6) }
        map.addOverlays(chosen, level: .aboveRoads)
        dim()
    }

    func setLive(_ lines: [[CLLocationCoordinate2D]]) {
        let old = live
        live = lines.isEmpty ? [] : [Strokes.make(lines.map { MKPolyline(coordinates: $0, count: $0.count) }, .systemOrange, width: 5)]
        map.addOverlays(live, level: .aboveRoads)
        map.removeOverlays(old)
    }

    /// The way one follows: pale, below the running recording.
    func setGuide(_ places: [Double]) {
        map.removeOverlays(guide)
        if let goal { map.removeAnnotation(goal) }
        guide = []
        goal = nil
        let list = stride(from: 0, to: places.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: places[$0], longitude: places[$0 + 1]) }.filter(CLLocationCoordinate2DIsValid)
        guard list.count > 1, let end = list.last else { return }
        let strokes = Strokes.make([MKPolyline(coordinates: list, count: list.count)], .systemBlue, width: 9)
        strokes.alpha = 0.45
        guide = [strokes]
        if let above = live.first { map.insertOverlay(strokes, below: above) } else { map.addOverlay(strokes, level: .aboveRoads) }
        let flag = Dot(.goal, end)
        goal = flag
        map.addAnnotation(flag)
    }

    func fitGuide(animated: Bool = true) { if !guide.isEmpty { fit(rect(guide), animated: animated) } }

    func setZones(_ list: [MKCircle]) {
        map.removeOverlays(zones)
        zones = list
        map.addOverlays(list, level: .aboveRoads)
    }

    // MARK: Camera

    private func rect(_ list: [MKOverlay]) -> MKMapRect { list.reduce(.null) { $0.union($1.boundingMapRect) } }

    func fit(_ area: MKMapRect? = nil, animated: Bool = true) {
        let area = area ?? rect(ways + live)
        guard !area.isNull else { return }
        let least = 600 * MKMapPointsPerMeterAtLatitude(50)
        let wide = area.insetBy(dx: min(0, (area.width - least) / 2), dy: min(0, (area.height - least) / 2))
        map.setVisibleMapRect(wide, edgePadding: UIEdgeInsets(top: 40, left: 20, bottom: 30, right: 20), animated: animated && !still)
        tilted = false
    }

    func focus(_ drawing: Drawing, animated: Bool) { if !drawing.focus.isNull { fit(drawing.focus, animated: animated) } }

    func tilt() {
        tilted.toggle()
        let now = map.camera
        move(MKMapCamera(lookingAtCenter: now.centerCoordinate, fromDistance: now.centerCoordinateDistance, pitch: tilted ? 60 : 0, heading: now.heading), 0.8)
    }

    /// About zoom level 16.5, tilted, in the direction of travel.
    func follow(_ here: CLLocationCoordinate2D, heading: Double?) {
        tilted = true
        move(MKMapCamera(lookingAtCenter: here, fromDistance: 600, pitch: 60, heading: heading ?? map.camera.heading), 1.2)
    }

    private func move(_ camera: MKMapCamera, _ seconds: Double) {
        if still { map.camera = camera } else { UIView.animate(withDuration: seconds, delay: 0, options: [.allowUserInteraction]) { self.map.camera = camera } }
    }

    func locate() { map.setUserTrackingMode(map.userTrackingMode == .none ? .follow : .none, animated: !still) }

    func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
        if let place = userLocation.location { onPlace?(place) }
    }

    func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) { locating = mode != .none }

    // MARK: Places and photos

    func setPhotos(_ list: [(photo: SyncModel.GalleryPhoto, place: CLLocationCoordinate2D)]) {
        let wanted = Set(list.map(\.photo.id))
        let gone = photos.filter { !wanted.contains($0.key) }
        map.removeAnnotations(Array(gone.values))
        for id in gone.keys { photos[id] = nil }
        let fresh = list.filter { photos[$0.photo.id] == nil }.map { PhotoPin($0.photo, $0.place) }
        for item in fresh { photos[item.photo.id] = item }
        map.addAnnotations(fresh)
    }

    func setPin(_ place: CLLocationCoordinate2D?) {
        if let pin { map.removeAnnotation(pin) }
        pin = place.map { Dot(.place, $0) }
        if let pin { map.addAnnotation(pin) }
    }

    func setMeasured(_ places: [CLLocationCoordinate2D]) {
        map.removeAnnotations(measured)
        if let measureLine { map.removeOverlay(measureLine) }
        measured = places.map { Dot(.measure, $0) }
        map.addAnnotations(measured)
        measureLine = places.count < 2 ? nil : MKGeodesicPolyline(coordinates: places, count: places.count)
        if let measureLine { map.addOverlay(measureLine, level: .aboveLabels) }
    }

    // MARK: Rain radar

    func setRadar(on: Bool) {
        if on, radar == nil {
            let overlay = RadarOverlay()
            radar = overlay
            map.insertOverlay(overlay, at: 0, level: .aboveRoads)
        } else if !on, let radar {
            map.removeOverlay(radar)
            self.radar = nil
            radarImage = nil
        }
    }

    func showRadar(_ image: CGImage?) {
        radarImage = image
        radarRenderer?.show(image)
    }

    // MARK: Playing

    private static let group = 40

    func startReplay(_ replay: Replay) {
        stopReplay()
        self.replay = replay
        dim()
    }

    func stopReplay() {
        replay = nil
        map.removeOverlays(played)
        played = []
        playedCount = 0
        if let playing { map.removeOverlay(playing) }
        playing = nil
        playingIndex = -1
        if let dot { map.removeAnnotation(dot) }
        dot = nil
        dim()
    }

    /// Finished ways lie in groups of 40 and single ones until a group is full, so a step changes only one or two overlays.
    func play(_ spot: Replay.Spot) {
        guard let replay else { return }
        if spot.index < playedCount {
            map.removeOverlays(played)
            played = []
            playedCount = 0
        }
        while playedCount < spot.index {
            let full = playedCount % Self.group == 0 && spot.index - playedCount >= Self.group
            let count = full ? Self.group : 1
            let next = Strokes.make(replay.ways[playedCount..<playedCount + count].map { Self.line($0.way.places) }, .systemOrange, width: 4)
            map.addOverlay(next, level: .aboveRoads)
            played.append(next)
            playedCount += count
        }
        if playingIndex != spot.index || playing == nil {
            if let playing { map.removeOverlay(playing) }
            playingIndex = spot.index
            let line = Self.line(replay.ways[spot.index].way.places)
            playing = line
            map.addOverlay(line, level: .aboveRoads)
        }
        if let playing, let renderer = map.renderer(for: playing) as? MKPolylineRenderer {
            renderer.strokeEnd = spot.share
            renderer.setNeedsDisplay()
        }
        let place = CLLocationCoordinate2D(latitude: spot.lat, longitude: spot.lon)
        if let dot { dot.coordinate = place } else {
            let fresh = Dot(.replay, place)
            dot = fresh
            map.addAnnotation(fresh)
        }
        // The camera only moves when the point leaves the middle of the picture.
        let here = map.convert(place, toPointTo: map)
        if !map.bounds.insetBy(dx: map.bounds.width * 0.18, dy: map.bounds.height * 0.24).contains(here) {
            let jump = MKMapPoint(place).distance(to: MKMapPoint(map.centerCoordinate)) > map.camera.centerCoordinateDistance * 3
            map.setCenter(place, animated: !still && !jump)
        }
    }

    // MARK: MKMapViewDelegate

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        switch overlay {
        case let strokes as Strokes:
            let renderer = MKMultiPolylineRenderer(multiPolyline: strokes)
            renderer.strokeColor = strokes.color
            renderer.lineWidth = strokes.width
            renderer.lineJoin = .round
            renderer.lineCap = .round
            renderer.alpha = strokes.alpha
            if strokes.adds { renderer.blendMode = .plusLighter }
            return renderer
        case let circle as MKCircle:
            let renderer = MKCircleRenderer(circle: circle)
            renderer.fillColor = UIColor.systemRed.withAlphaComponent(0.14)
            renderer.strokeColor = UIColor.systemRed.withAlphaComponent(0.55)
            renderer.lineWidth = 1.5
            return renderer
        case let radar as RadarOverlay:
            let renderer = RadarRenderer(overlay: radar)
            renderer.show(radarImage)
            radarRenderer = renderer
            return renderer
        case let line as MKPolyline:
            let renderer = MKPolylineRenderer(polyline: line)
            let measures = line === measureLine
            renderer.strokeColor = measures ? .systemBlue : .systemOrange
            renderer.lineWidth = measures ? 3 : 5
            renderer.lineJoin = .round
            if measures { renderer.lineDashPattern = [8, 6] } else { renderer.strokeEnd = 0 }
            return renderer
        default: return MKOverlayRenderer(overlay: overlay)
        }
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        switch annotation {
        case let item as PhotoPin:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "photo", for: annotation) as? PhotoPinView
            view?.clusteringIdentifier = "photo"
            view?.show(item.photo, count: 1)
            return view
        case let cluster as MKClusterAnnotation:
            guard let first = cluster.memberAnnotations.compactMap({ $0 as? PhotoPin }).first else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "photo", for: annotation) as? PhotoPinView
            view?.clusteringIdentifier = nil
            view?.show(first.photo, count: cluster.memberAnnotations.count)
            return view
        case let item as Dot:
            if item.kind == .place {
                let view = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: nil)
                view.markerTintColor = .systemOrange
                view.displayPriority = .required
                return view
            }
            if item.kind == .goal {
                let view = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: nil)
                view.markerTintColor = .systemBlue
                view.glyphImage = UIImage(systemName: "flag.checkered")
                view.displayPriority = .required
                view.isEnabled = false
                view.accessibilityLabel = "Ziel"
                return view
            }
            let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
            let size: CGFloat = item.kind == .replay ? 20 : 14
            view.frame = CGRect(x: 0, y: 0, width: size, height: size)
            view.backgroundColor = item.kind == .replay ? .systemOrange : .systemBlue
            view.layer.cornerRadius = size / 2
            view.layer.borderWidth = 3
            view.layer.borderColor = UIColor.white.cgColor
            view.displayPriority = .required
            view.zPriority = .max
            view.isEnabled = false
            return view
        default: return nil
        }
    }

    func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
        mapView.deselectAnnotation(annotation, animated: false)
        if let item = annotation as? PhotoPin { onPhotos?([item.photo]) }
        if let cluster = annotation as? MKClusterAnnotation {
            let list = cluster.memberAnnotations.compactMap { $0 as? PhotoPin }
            // Close together in the same place: zooming in would never separate them.
            let area = list.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1.coordinate), size: MKMapSize(width: 1, height: 1))) }
            if max(area.width, area.height) < 60 * MKMapPointsPerMeterAtLatitude(50) { onPhotos?(list.map(\.photo)) } else { fit(area) }
        }
    }
}

struct PilotMap: UIViewRepresentable {
    let pilot: MapPilot
    func makeUIView(context: Context) -> MKMapView { pilot.map }
    func updateUIView(_ map: MKMapView, context: Context) {}
}

/// Appears once the map is turned away from north.
struct PilotCompass: UIViewRepresentable {
    let pilot: MapPilot
    func makeUIView(context: Context) -> MKCompassButton {
        let button = MKCompassButton(mapView: pilot.map)
        button.compassVisibility = .adaptive
        return button
    }
    func updateUIView(_ view: MKCompassButton, context: Context) {}
}

// MARK: - Rain radar

@MainActor
final class RadarModel: ObservableObject {
    @Published private(set) var times: [Date] = []
    @Published private(set) var loaded: [Date: CGImage] = [:]
    @Published private(set) var failed = false
    private var work: Task<Void, Never>?

    func start() {
        let wanted = Radar.times(now: Date())
        guard wanted != times || loaded.isEmpty else { return }
        times = wanted
        failed = false
        loaded = loaded.filter { wanted.contains($0.key) }
        // Now first, then the neighbours.
        let order = wanted.filter { loaded[$0] == nil }.sorted { abs($0.timeIntervalSince(wanted[4])) < abs($1.timeIntervalSince(wanted[4])) }
        work?.cancel()
        work = Task {
            await withTaskGroup(of: (Date, CGImage?).self) { group in
                var rest = order[...]
                // At most three at once; the service is slow at times.
                for _ in 0..<3 { if let time = rest.popFirst() { group.addTask { (time, await Self.load(time)) } } }
                for await (time, image) in group {
                    if Task.isCancelled { return }
                    if let image { loaded[time] = image }
                    if let next = rest.popFirst() { group.addTask { (next, await Self.load(next)) } }
                }
            }
            if !Task.isCancelled { failed = loaded.isEmpty }
        }
    }

    func stop() {
        work?.cancel()
        times = []
        loaded = [:]
        failed = false
    }

    nonisolated private static func load(_ time: Date) async -> CGImage? {
        var request = URLRequest(url: Radar.url(time))
        request.timeoutInterval = 25
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = image.width, height = image.height
        guard width == Radar.width, height == Radar.height, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        Radar.recolor(&pixels)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

extension MapTabView {
    /// Uniform stride downsampling preserving start and end coordinates for smooth MapKit rendering.
    nonisolated static func downsample(_ coords: [CLLocationCoordinate2D], maxCount: Int) -> [CLLocationCoordinate2D] {
        guard coords.count > maxCount, maxCount >= 2 else { return coords }
        var out: [CLLocationCoordinate2D] = []
        out.reserveCapacity(maxCount)
        let last = coords.count - 1
        let step = Double(last) / Double(maxCount - 1)
        for i in 0..<(maxCount - 1) {
            out.append(coords[Int((Double(i) * step).rounded())])
        }
        out.append(coords[last])
        return out
    }
}
