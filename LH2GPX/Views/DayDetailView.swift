import LH2GPXCore
import MapKit
import SwiftUI

/// Ein Tag: Karte mit allen Wegen und Aufenthalten, darüber eine Glas-Karte mit Kennzahlen.
struct DayDetailView: View {
    let day: Day

    var body: some View {
        DayMap(tracks: day.tracks ?? [], visits: day.visits ?? [])
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                summary
                    .padding()
            }
            .navigationTitle(day.date.formatted(.dateTime.day().month(.wide).year()))
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await DayWeatherService.loadIfNeeded(for: day)
            }
    }

    private var summary: some View {
        HStack(spacing: 24) {
            stat(title: "Strecke", value: Formatting.distance(day.distanceMeters))
            stat(title: "Wege", value: "\(day.tracks?.count ?? 0)")
            stat(title: "Orte", value: "\(day.visits?.count ?? 0)")
            Spacer()
            if let symbol = day.weatherSymbol {
                VStack(spacing: 2) {
                    Image(systemName: symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.title2)
                    if let max = day.temperatureMax, let min = day.temperatureMin {
                        Text("\(Formatting.temperature(max)) / \(Formatting.temperature(min))")
                            .font(.caption)
                    }
                }
            }
        }
        .padding()
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func stat(title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
        }
    }
}

/// Karte mit Wegen als Linien und Aufenthalten als Markierungen.
struct DayMap: View {
    let tracks: [Track]
    let visits: [Visit]

    var body: some View {
        Map {
            ForEach(tracks) { track in
                MapPolyline(coordinates: track.points.map {
                    CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                })
                .stroke(.tint, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            ForEach(visits) { visit in
                Marker(
                    visit.name ?? "Ort",
                    systemImage: "mappin",
                    coordinate: CLLocationCoordinate2D(latitude: visit.latitude, longitude: visit.longitude)
                )
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
    }
}
