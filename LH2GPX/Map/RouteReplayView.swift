import Charts
import LH2GPXCore
import MapKit
import os
import SwiftUI

struct RouteReplayList: View {
    let tracks: [Track]
    private var candidates: [Track] {
        tracks.filter(\.canPrepareReplay)
            .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
    }
    var body: some View {
        List {
            if candidates.isEmpty {
                ContentUnavailableView("Keine abspielbaren GPS-Wege", systemImage: "location.slash", description: Text("Benötigt einen aufgezeichneten Verlauf mit mindestens zwei Zeitpunkten."))
                    .listRowBackground(Color.clear)
            }
            if !candidates.isEmpty {
                Section {
                    Text("GPS-Verläufe mit eigenen Zeitstempeln. Die gespeicherte Länge kann von der Tagessumme und der abspielbaren Strecke abweichen.")
                        .font(.caption).foregroundStyle(Theme.ink2)
                        .listRowBackground(Theme.background)
                }
            }
            ForEach(candidates) { track in
                NavigationLink {
                    RouteReplayView(track: track)
                } label: {
                    VStack(alignment: .leading) {
                        Text(track.name).font(.display(.headline))
                        Text(Formatting.distance(track.distanceMeters) + " · " + track.pointCount.formatted() + " GPS")
                            .font(.caption).foregroundStyle(Theme.ink2)
                        if let start = track.startDate {
                            Text(start.formatted(date: .omitted, time: .shortened) + (track.endDate.map { " – " + $0.formatted(date: .omitted, time: .shortened) } ?? ""))
                                .font(.caption).foregroundStyle(Theme.ink2)
                        }
                    }
                }.listRowBackground(Theme.background)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Streckenwiedergabe")
    }
}

private struct RouteReplayView: View {
    let track: Track
    @Environment(\.motionPolicy) private var motion
    @Environment(\.scenePhase) private var scenePhase
    private struct ElevationDot: Identifiable {
        let seconds: Double
        let height: Double
        var id: Double { seconds }
    }
    private struct TimedVisit: Identifiable {
        let id: Int
        let name: String
        let start: Date
        let end: Date
    }
    @State private var replay: RouteReplay?
    @State private var elevations: [ElevationDot] = []
    @State private var timedVisits: [TimedVisit] = []
    @State private var failed = false
    @State private var elapsed = 0.0
    @State private var speed = 10.0
    @State private var playing = false
    @State private var focus = 0
    @State private var retry = 0

    var body: some View {
        Group {
            if let replay {
                replayContent(replay)
            } else if failed {
                ContentUnavailableView {
                    Label("Wiedergabe nicht verfügbar", systemImage: "clock.badge.exclamationmark")
                } description: {
                    Text("Nach Prüfung bleiben zu wenige eindeutige GPS-Zeitpunkte oder der Verlauf enthält ungültige Daten.")
                } actions: {
                    Button("Erneut versuchen") { failed = false; retry += 1 }.buttonStyle(.glass)
                }
            } else {
                MotionLoadingLabel(title: "Strecke wird vorbereitet …")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .navigationTitle("Streckenwiedergabe")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: retry) {
            guard replay == nil, !track.isGoogleActivity, (2...50_000).contains(track.pointCount),
                  let data = track.pointData, data.count <= 5 + 50_000 * 32 else { failed = replay == nil; return }
            do {
                let worker = Task.detached(priority: .userInitiated) {
                    let signposter = OSSignposter(subsystem: "de.roeber.LH2GPX", category: "Replay")
                    let measurement = signposter.beginInterval("Prepare")
                    defer { signposter.endInterval("Prepare", measurement) }
                    return try RouteReplay.preparing(PointCodec.decode(data))
                }
                let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                try Task.checkCancellation()
                let start = result.points[0].timestamp!
                let step = max(1, (result.points.count + 127) / 128)
                elevations = stride(from: 0, to: result.points.count, by: step).compactMap { index in
                    let point = result.points[index]
                    guard let height = point.elevation, height.isFinite, let date = point.timestamp else { return nil }
                    return ElevationDot(seconds: date.timeIntervalSince(start), height: height)
                }
                timedVisits = (track.day?.visits ?? []).prefix(256).enumerated().compactMap { index, visit in
                    guard !visit.isWaypoint, let from = visit.startDate, let to = visit.endDate, to >= from,
                          from <= start.addingTimeInterval(result.duration), to >= start else { return nil }
                    return TimedVisit(id: index, name: visit.name ?? String(localized: "Unbenannter Aufenthalt"), start: from, end: to)
                }
                replay = result
            } catch { if !Task.isCancelled { failed = true } }
        }
        .task(id: playing) {
            guard playing, let replay else { return }
            var previous = ContinuousClock.now
            while !Task.isCancelled && playing {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard !Task.isCancelled, playing else { return }
                let now = ContinuousClock.now
                let delta = previous.duration(to: now).components
                previous = now
                elapsed = min(replay.duration, elapsed + (Double(delta.seconds) + Double(delta.attoseconds) / 1e18) * speed)
                if elapsed >= replay.duration { playing = false }
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { playing = false } }
        .onChange(of: ImportCoordinator.shared.busy) { _, busy in if busy { playing = false } }
        .onChange(of: ImportCoordinator.shared.benchmarkRunning) { _, busy in if busy { playing = false } }
        .onChange(of: motion.level) { _, level in if level < .balanced { playing = false } }
        .onDisappear { playing = false }
    }

    private var elevationChart: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Höhenprofil · gemessene Stichproben").font(.caption).foregroundStyle(.secondary)
            Chart {
                ForEach(elevations) { dot in
                    PointMark(x: .value("s", dot.seconds), y: .value("Höhe", Formatting.elevationValue(dot.height)))
                        .foregroundStyle(Theme.accent)
                }
                RuleMark(x: .value("s", elapsed)).foregroundStyle(Theme.ink2)
            }
            .chartYAxisLabel(Formatting.elevationUnitSymbol)
            .frame(height: 100)
            .accessibilityLabel("Höhenprofil mit aktueller Wiedergabezeit")
        }
    }

    private func replayContent(_ replay: RouteReplay) -> some View {
        let sample = replay.sample(at: elapsed)
        return VStack(spacing: Theme.Spacing.m) {
            ReplayMap(replay: replay, sample: sample, focus: focus)
                .clipShape(.rect(cornerRadius: Theme.Radius.card))
                .frame(minHeight: 220)
                .overlay(alignment: .topTrailing) {
                    Button { focus += 1 } label: { Image(systemName: "location.viewfinder").padding(12) }
                        .buttonStyle(.glass)
                        .padding(8)
                        .disabled(sample.point == nil)
                        .accessibilityLabel("Position auf der Karte zeigen")
                }
            ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text(sample.date.formatted(date: .abbreviated, time: .standard)).font(.headline).monospacedDigit()
                Slider(value: Binding(get: { elapsed }, set: { playing = false; elapsed = $0 }), in: 0...replay.duration)
                    .accessibilityLabel("Wiedergabezeit")
                    .accessibilityValue(sample.date.formatted(date: .abbreviated, time: .standard))
                HStack {
                    StatValue(title: "Strecke", value: Formatting.distance(sample.meters))
                    Spacer()
                    StatValue(title: "Tempo", value: sample.speed.map { Formatting.speed($0) } ?? "—")
                    Spacer()
                    StatValue(title: "Höhe", value: sample.point?.elevation.map { Formatting.elevation($0) } ?? "—")
                }
                if !elevations.isEmpty {
                    elevationChart
                }
                if let visit = timedVisits.first(where: { $0.start <= sample.date && sample.date <= $0.end }) {
                    Label { Text("Zeitgleicher Aufenthalt: \(visit.name)") } icon: { Image(systemName: "mappin.circle") }
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Separate Besuchsdaten, keine Zuordnung zur GPS-Strecke.").font(.caption2).foregroundStyle(.secondary)
                }
                if sample.point == nil {
                    Label("Aufzeichnungslücke · keine Position", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.weather)
                } else if sample.isInterpolated {
                    Text("Zwischenposition und Tempo geschätzt").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Aufgezeichneter GPS-Punkt").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button {
                        if elapsed >= replay.duration { elapsed = 0 }
                        playing.toggle()
                    } label: {
                        Label(playing ? "Pause" : "Abspielen", systemImage: playing ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(motion.level < .balanced || ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning)
                    Picker("Geschwindigkeit", selection: $speed) {
                        Text("1×").tag(1.0); Text("10×").tag(10.0); Text("100×").tag(100.0)
                    }
                    .pickerStyle(.segmented)
                }
                if replay.omittedPoints > 0 { Text("\(replay.omittedPoints) Punkte mit gleichen Zeitstempeln zusammengefasst oder ausgelassen. Originaldaten unverändert.").font(.caption).foregroundStyle(.secondary) }
                if replay.implausibleSteps > 0 {
                    Label("\(replay.implausibleSteps) unplausible GPS-Sprünge nicht verbunden.", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(Theme.ink2)
                }
                if motion.level < .balanced { Text("Automatische Wiedergabe pausiert · Zeitregler bleibt verfügbar.").font(.caption).foregroundStyle(.secondary) }
                Text("Lücken über 5 Minuten, widersprüchliche Zeitpunkte und unplausible GPS-Sprünge werden nicht verbunden. Die Strecke zählt nur verbundene GPS-Abschnitte.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .cardStyle()
            }
            .frame(maxHeight: 420)
        }
        .padding(Theme.Spacing.m)
        .background(Theme.background)
    }
}

/// Static polylines are built once; only the marker changes during playback.
private struct ReplayMap: UIViewRepresentable {
    let replay: RouteReplay
    let sample: RouteReplay.Sample
    let focus: Int
    @Environment(\.motionPolicy) private var motion

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        var rect = MKMapRect.null
        for segment in replay.segments {
            let coordinates = segment.map { index in
                let p = replay.points[index]
                return CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude)
            }
            for coordinate in coordinates {
                let p = MKMapPoint(coordinate)
                rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 1, height: 1))
            }
            if coordinates.count > 1 {
                map.addOverlay(MKPolyline(coordinates: coordinates, count: coordinates.count))
            }
        }
        if !rect.isNull {
            let minWidth = 1000 * MKMapPointsPerMeterAtLatitude(rect.origin.coordinate.latitude)
            rect = rect.insetBy(dx: -max(0, minWidth - rect.size.width)/2, dy: -max(0, minWidth - rect.size.height)/2)
            map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 32, left: 32, bottom: 32, right: 32), animated: false)
        }
        return map
    }
    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        if let point = sample.point {
            coordinator.marker.coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            if !coordinator.visible { map.addAnnotation(coordinator.marker); coordinator.visible = true }
            if focus != coordinator.focus { map.setCenter(coordinator.marker.coordinate, animated: motion.camera) }
        } else if coordinator.visible {
            map.removeAnnotation(coordinator.marker); coordinator.visible = false
        }
        coordinator.focus = focus
    }
    final class Coordinator: NSObject, MKMapViewDelegate {
        let marker = MKPointAnnotation()
        var visible = false
        var focus = 0
        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = .systemTeal
            renderer.lineWidth = 3
            return renderer
        }
    }
}
