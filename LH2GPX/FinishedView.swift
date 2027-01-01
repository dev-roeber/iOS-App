import MapKit
import SwiftUI

extension FinishedRecording {
    init(_ recording: LocalRecording) {
        let points = recording.points.map {
            GPSPoint(id: UUID(), recordedAt: $0.time, latitude: $0.lat, longitude: $0.lon, horizontalAccuracy: 5, altitude: $0.altitude, speed: nil)
        }
        var meter = SessionMeter()
        points.forEach { meter.add($0) }
        self.init(id: recording.id, start: recording.first ?? Date(), end: recording.last ?? Date(), metres: meter.distance,
                  movingSeconds: meter.movingSeconds, ascent: meter.climb.ascent, live: false, points: points)
    }

    var area: MKMapRect {
        points.reduce(.null) {
            $0.union(MKMapRect(origin: MKMapPoint(CLLocationCoordinate2D(latitude: $1.latitude, longitude: $1.longitude)), size: MKMapSize(width: 0, height: 0)))
        }
    }
}

private struct Outline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        let room = min(rect.width, rect.height)
        let left = rect.midX - room / 2, top = rect.midY - room / 2
        var path = Path()
        for index in stride(from: 0, to: values.count - 1, by: 2) {
            let place = CGPoint(x: left + values[index] * room, y: top + values[index + 1] * room)
            if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
        }
        return path
    }
}

/// Once after every recording: what it became, its name, and a way to throw it away.
@MainActor
struct FinishedView: View {
    let recording: FinishedRecording
    let showOnMap: (MKMapRect) -> Void
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var name = ""
    @State private var drawn = 0.0
    @State private var asks = false
    @State private var thrownAway = false
    @State private var shape: [Double] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    picture
                    HStack {
                        value("Strecke", LHFormat.distance(recording.metres, miles: sync.usesMiles))
                        value("In Bewegung", LHFormat.duration(recording.movingSeconds))
                        value("Aufstieg", LHFormat.altitude(recording.ascent, miles: sync.usesMiles))
                    }
                    .trackerCard()
                    if recording.isShort {
                        Button { dismiss() } label: { wide("Behalten", "checkmark") }.buttonStyle(.borderedProminent).foregroundStyle(LHTheme.onAccent)
                    } else {
                        TextField("Name, z. B. Runde am See", text: $name)
                            .submitLabel(.done)
                            .onSubmit { dismiss() }
                            .font(.body.weight(.medium))
                            .trackerCard()
                        Button {
                            let area = recording.area
                            dismiss()
                            if !area.isNull { showOnMap(area) }
                        } label: { wide("Auf der Karte", "map.fill") }
                            .buttonStyle(.borderedProminent).foregroundStyle(LHTheme.onAccent)
                    }
                    Button(role: .destructive) { asks = true } label: { wide("Löschen", "trash") }.buttonStyle(.bordered)
                }
                .controlSize(.large)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
                .padding()
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(LHTheme.bg)
            .navigationTitle(recording.isShort ? "Kaum Strecke" : "Geschafft!")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .confirmationDialog("Diese Aufnahme endgültig löschen?", isPresented: $asks, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    thrownAway = true
                    sync.follow(recording, deletes: true)
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                if sync.paired { Text("Sie verschwindet auch aus deinem Webkonto.") }
            }
        }
        .presentationDetents(recording.isShort ? [.medium, .large] : [.large])
        .sensoryFeedback(.success, trigger: drawn)
        // Also when the sheet is pulled down.
        .onDisappear {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !thrownAway, !clean.isEmpty { sync.follow(recording, name: clean) }
        }
        .task {
            shape = RouteShape.make(recording.points.map { ($0.latitude, $0.longitude) }, maxCount: 300)
            try? await Task.sleep(for: .milliseconds(350))
            if still { drawn = 1 } else { withAnimation(.easeInOut(duration: 1.8)) { drawn = 1 } }
        }
    }

    private var picture: some View {
        VStack(spacing: 12) {
            if recording.isShort {
                Text("Behalten oder löschen?").font(.headline)
            } else {
                ZStack {
                    Outline(values: shape).stroke(.white.opacity(0.14), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    Outline(values: shape).trim(from: 0, to: drawn)
                        .stroke(.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                .frame(height: 220)
                .padding(.vertical, 8)
                .accessibilityHidden(true)
            }
            Text(recording.start.formatted(date: .abbreviated, time: .shortened) + " bis " + recording.end.formatted(date: .omitted, time: .shortened))
                .font(.caption).opacity(0.85)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.05, green: 0.19, blue: 0.16), Color(red: 0.13, green: 0.41, blue: 0.29)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Ridges()
            }
            .clipShape(RoundedRectangle(cornerRadius: 28))
        }
    }

    private func wide(_ title: String, _ icon: String) -> some View { Label(title, systemImage: icon).font(.headline).frame(maxWidth: .infinity) }

    private func value(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

}
