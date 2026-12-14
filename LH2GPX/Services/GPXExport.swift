import CoreTransferable
import Foundation
import LH2GPXCore
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let gpx = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
}

/// Eine fertige GPX-Datei zum Teilen.
struct GPXFile: Transferable, Sendable {
    let fileName: String
    let content: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .gpx) { file in
            Data(file.content.utf8)
        }
        .suggestedFileName { $0.fileName }
    }
}

enum GPXExport {
    /// Baut die GPX-Datei für die gegebenen Tage (Wege als Tracks, Aufenthalte als Wegpunkte).
    static func file(for days: [Day], policy: ExportPolicy) -> GPXFile? {
        var tracks: [GPXTrack] = []
        var waypoints: [GPXWaypoint] = []
        for day in days.sorted(by: { $0.date < $1.date }) {
            for track in day.displayTracks.sorted(by: { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }) {
                if policy.active {
                    tracks += ExportMask.segments(track.points, zones: policy.zones, endpoints: policy.endpoints)
                } else {
                    tracks.append(GPXTrack(name: track.name, points: track.points))
                }
            }
            if policy.active { continue }
            for visit in day.visits ?? [] {
                waypoints.append(GPXWaypoint(
                    name: visit.name,
                    point: TrackPoint(latitude: visit.latitude, longitude: visit.longitude, timestamp: visit.startDate)
                ))
            }
        }
        guard !tracks.isEmpty || !waypoints.isEmpty else { return nil }
        return GPXFile(fileName: policy.active ? "LH2GPX.gpx" : fileName(for: days), content: GPXWriter.write(tracks, waypoints: waypoints))
    }

    static func fileName(for days: [Day]) -> String {
        let dates = days.map(\.date).sorted()
        guard let first = dates.first, let last = dates.last else { return "LH2GPX.gpx" }
        let format = Date.ISO8601FormatStyle().year().month().day()
        if first == last { return "LH2GPX \(first.formatted(format)).gpx" }
        let from = first.formatted(format), to = last.formatted(format)
        return String(localized: "LH2GPX \(from) bis \(to).gpx")
    }
}
