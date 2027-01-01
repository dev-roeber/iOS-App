import MapKit
import SwiftUI
import UIKit

// "Strecke abfliegen": the camera follows the track over the terrain.

@MainActor
final class FlightPlayer: NSObject, ObservableObject {
    let path: FlightPath
    @Published private(set) var playing = false
    @Published var pace = 1.0
    /// For the values and the slider, about ten times a second.
    @Published private(set) var shown: FlightPath.Spot
    private(set) var fraction = 0.0
    private(set) var heading: Double
    /// Called for every picture.
    var onMove: ((FlightPath.Spot, Double) -> Void)?
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var lastShown: CFTimeInterval = 0

    init(path: FlightPath) {
        self.path = path
        shown = path.spot(0)
        heading = path.heading(0)
    }

    func play() {
        guard !playing else { return }
        if fraction >= 1 { seek(0) }
        playing = true
        lastTick = 0
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
        UIApplication.shared.isIdleTimerDisabled = true
    }

    /// Also ends the display link, which would keep this object alive.
    func pause() {
        link?.invalidate()
        link = nil
        playing = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func seek(_ to: Double) {
        fraction = min(1, max(0, to))
        heading = path.heading(fraction)
        shown = path.spot(fraction)
        onMove?(shown, heading)
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard lastTick > 0 else { lastTick = link.timestamp; return }
        // After a hitch the flight goes on from where it was.
        let step = min(0.1, link.timestamp - lastTick)
        lastTick = link.timestamp
        fraction = min(1, fraction + step * pace / path.seconds)
        heading = FlightPath.turned(heading, to: path.heading(fraction), seconds: step * pace)
        let spot = path.spot(fraction)
        onMove?(spot, heading)
        if link.timestamp - lastShown >= 0.1 || fraction >= 1 {
            lastShown = link.timestamp
            shown = spot
        }
        if fraction >= 1 { pause() }
    }
}

struct FlightView: View {
    let title: String
    let miles: Bool
    @StateObject private var player: FlightPlayer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    init(path: FlightPath, title: String, miles: Bool) {
        self.title = title
        self.miles = miles
        _player = StateObject(wrappedValue: FlightPlayer(path: path))
    }

    var body: some View {
        FlightMap(player: player)
            .ignoresSafeArea()
            .accessibilityLabel("Karte mit dem Flug entlang der Strecke")
            .overlay(alignment: .top) {
                HStack {
                    Text(title).font(.headline).lineLimit(1)
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                        .accessibilityLabel("Schließen")
                }
                .padding(.leading, 18).padding(.trailing, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .frame(maxWidth: 620)
                .padding(.horizontal, 14).padding(.top, 6)
            }
            .overlay(alignment: .bottom) { panel }
            .environment(\.colorScheme, .dark)
            .task {
                // Gives the terrain a moment to load.
                guard !still else { return }
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled, player.fraction == 0 { player.play() }
            }
            .onDisappear { player.pause() }
            .onChange(of: phase) { _, now in if now != .active { player.pause() } }
    }

    private var panel: some View {
        VStack(spacing: 10) {
            HStack {
                value("Uhrzeit", player.shown.time.formatted(date: .omitted, time: .shortened))
                value("Strecke", LHFormat.longDistance(player.shown.metres, miles: miles))
                value("Tempo", LHFormat.speed(player.shown.speed * 3.6, miles: miles))
                value("Höhe", player.shown.altitude.map { LHFormat.altitude($0, miles: miles) } ?? "–")
            }
            HStack(spacing: 14) {
                // With reduced motion the flight only moves by hand.
                if !still {
                    Button { if player.playing { player.pause() } else { player.play() } } label: {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(player.playing ? "Anhalten" : "Abspielen")
                }
                Slider(value: Binding(get: { player.shown.metres / player.path.total }, set: { player.seek($0) })) { editing in
                    if editing { player.pause() }
                }
                .tint(.orange)
                .accessibilityLabel("Stelle der Strecke")
                .accessibilityValue(LHFormat.distance(player.shown.metres, miles: miles))
                if !still {
                    Button { player.pace = player.pace >= 4 ? 1 : player.pace * 2 } label: {
                        Text("\(Int(player.pace))×").font(.headline.monospacedDigit()).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Geschwindigkeit \(Int(player.pace))-fach")
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .frame(maxWidth: 620)
        .padding(.horizontal, 14).padding(.bottom, 26)
        .sensoryFeedback(.selection, trigger: player.playing)
    }

    private func value(_ title: String, _ text: String) -> some View {
        VStack(spacing: 2) {
            Text(text).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).opacity(0.75)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct FlightMap: UIViewRepresentable {
    let player: FlightPlayer

    func makeCoordinator() -> Coordinator { Coordinator(player) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        let look = MKHybridMapConfiguration(elevationStyle: .realistic)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.isUserInteractionEnabled = false
        map.showsCompass = false
        context.coordinator.show(on: map)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {}

    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
        coordinator.player.onMove = nil
        map.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        let player: FlightPlayer
        private let marker = MKPointAnnotation()
        private var flown: [ObjectIdentifier: Int] = [:]
        private var renderers: [Int: MKPolylineRenderer] = [:]
        private var drawn = Date.distantPast

        init(_ player: FlightPlayer) { self.player = player }

        func show(on map: MKMapView) {
            let lines = player.path.parts.map { part in
                MapTabView.downsample(part.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) },
                                      maxCount: max(2, min(1500, 20_000 / player.path.parts.count)))
            }
            map.addOverlays(lines.map { MKPolyline(coordinates: $0, count: $0.count) }, level: .aboveRoads)
            for (index, line) in lines.enumerated() {
                let overlay = MKPolyline(coordinates: line, count: line.count)
                flown[ObjectIdentifier(overlay)] = index
                map.addOverlay(overlay, level: .aboveRoads)
            }
            map.addAnnotation(marker)
            move(map, player.path.spot(player.fraction), player.heading)
            player.onMove = { [weak self, weak map] spot, heading in
                guard let self, let map else { return }
                self.move(map, spot, heading)
            }
        }

        private func move(_ map: MKMapView, _ spot: FlightPath.Spot, _ heading: Double) {
            let place = CLLocationCoordinate2D(latitude: spot.lat, longitude: spot.lon)
            marker.coordinate = place
            map.camera = MKMapCamera(lookingAtCenter: place, fromDistance: player.path.cameraDistance, pitch: 60, heading: heading)
            // Drawing the line again is the expensive part.
            guard !player.playing || Date().timeIntervalSince(drawn) >= 0.15 || spot.metres >= player.path.total else { return }
            drawn = Date()
            for (index, renderer) in renderers { draw(renderer, index, spot) }
        }

        private func draw(_ renderer: MKPolylineRenderer, _ index: Int, _ spot: FlightPath.Spot) {
            let end = index < spot.part ? 1 : index == spot.part ? spot.share : 0
            guard renderer.strokeEnd != end else { return }
            renderer.strokeEnd = end
            renderer.setNeedsDisplay()
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.lineCap = .round
            renderer.lineJoin = .round
            if let index = flown[ObjectIdentifier(line)] {
                renderer.strokeColor = UIColor(red: 1, green: 0.55, blue: 0.12, alpha: 1)
                renderer.lineWidth = 7
                renderer.strokeEnd = 0
                renderers[index] = renderer
                draw(renderer, index, player.path.spot(player.fraction))
            } else {
                renderer.strokeColor = UIColor.white.withAlphaComponent(0.55)
                renderer.lineWidth = 4
            }
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard annotation === marker else { return nil }
            let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
            view.frame = CGRect(x: 0, y: 0, width: 22, height: 22)
            view.backgroundColor = UIColor(red: 1, green: 0.45, blue: 0.05, alpha: 1)
            view.layer.cornerRadius = 11
            view.layer.borderColor = UIColor.white.cgColor
            view.layer.borderWidth = 3
            return view
        }
    }
}
