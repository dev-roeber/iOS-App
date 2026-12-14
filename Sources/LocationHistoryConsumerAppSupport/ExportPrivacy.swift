import Foundation
import LocationHistoryConsumer

struct PrivacyZone: Codable, Equatable, Identifiable {
    var id = UUID()
    let latitude: Double
    let longitude: Double
    let radius: Double

    var valid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude) && (25...10_000).contains(radius)
    }

    private var center: LocationCoordinate2D {
        LocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func contains(_ point: LocationCoordinate2D) -> Bool {
        let d = center.distance(to: point)
        return !d.isFinite || d <= radius + 1
    }

    // If any point on the edge is inside the circle, the triangle inequality
    // implies d(A,C)+d(B,C) <= length(AB)+2r. Prefer dropping an uncertain
    // edge to drawing a shortcut through a hidden area.
    func mayCross(_ a: LocationCoordinate2D, _ b: LocationCoordinate2D, length: Double) -> Bool {
        let sum = center.distance(to: a) + center.distance(to: b)
        return !sum.isFinite || !length.isFinite || sum <= length + 2 * (radius + 1)
    }
}

struct ExportPrivacy: Codable, Equatable {
    var zones: [PrivacyZone] = []
    var endpointRadius: Double = 0

    var enabled: Bool { endpointRadius != 0 || !zones.isEmpty }
    var valid: Bool {
        (endpointRadius == 0 || (25...10_000).contains(endpointRadius)) && zones.allSatisfy(\.valid)
    }

    /// This transformation is for an export copy only. Never persist it in
    /// place of the imported data or connect separate runs after filtering.
    func filtered(_ days: [Day]) -> [Day] {
        guard valid else { return [] }
        guard enabled else { return days }
        return days.compactMap { day in
            let paths = day.paths.flatMap { split($0) }
            guard !paths.isEmpty else { return nil }
            // Visits, activity endpoints, precise timestamps and source
            // metadata can independently disclose a removed location.
            return Day(date: day.date, visits: [], activities: [], paths: paths)
        }
    }

    private func split(_ path: Path) -> [Path] {
        let flat = path.flatCoordinates ?? []
        let useFlat = path.points.count < 2
        let count = useFlat ? flat.count / 2 : path.points.count
        guard count >= 2, !useFlat || flat.count.isMultiple(of: 2) else { return [] }
        func coordinate(_ i: Int) -> LocationCoordinate2D? {
            let lat = useFlat ? flat[i * 2] : path.points[i].lat
            let lon = useFlat ? flat[i * 2 + 1] : path.points[i].lon
            guard CoordinateValidity.isValid(latitude: lat, longitude: lon) else { return nil }
            return LocationCoordinate2D(latitude: lat, longitude: lon)
        }
        var circles = zones
        if endpointRadius > 0 {
            for i in [0, count - 1] {
                guard let p = coordinate(i) else { return [] }
                circles.append(PrivacyZone(latitude: p.latitude, longitude: p.longitude, radius: endpointRadius))
            }
        }
        var output: [Path] = []
        var run: [PathPoint] = []
        func flush() {
            if run.count >= 2 {
                let piece = Path(startTime: nil, endTime: nil, activityType: nil, distanceM: nil,
                                 sourceType: nil, points: run, flatCoordinates: nil)
                if let clean = ExportRouteSanitizer.sanitizedPath(piece) { output.append(clean) }
            }
            run = []
        }
        var previous: LocationCoordinate2D?
        for i in 0..<count {
            guard let p = coordinate(i), !circles.contains(where: { $0.contains(p) }) else {
                flush()
                previous = nil
                continue
            }
            if let last = previous {
                let length = last.distance(to: p)
                if circles.contains(where: { $0.mayCross(last, p, length: length) }) { flush() }
            }
            run.append(PathPoint(lat: p.latitude, lon: p.longitude, time: nil, accuracyM: nil))
            previous = p
        }
        flush()
        return output
    }
}

enum PrivacyFile {
    static func read(from url: URL) throws -> ExportPrivacy {
        let value = try JSONDecoder().decode(ExportPrivacy.self, from: Data(contentsOf: url))
        guard value.valid else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    static func write(_ value: ExportPrivacy, to url: URL) throws {
        guard value.valid else { throw CocoaError(.fileWriteUnknown) }
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(value)
        #if os(iOS)
        try LocalTimelineFileAttributes.markExcludedFromBackupIfPresent(urls: [folder])
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}

/// Single-entry cache scoped to one export screen. Preview and file writers
/// share the same selection, mutation and policy snapshot.
final class ExportCopyCache {
    private struct Key: Equatable {
        let selection: ExportSelectionState
        let tracks: [RecordedTrack]
        let filter: AppExportQueryFilter?
        let deletions: [ImportedPathDeletion]
        let policy: ExportPrivacy?
        let hasContent: Bool
    }

    private weak var content: AppSessionContent?
    private var key: Key?
    private var days: [Day] = []

    func copy(content: AppSessionContent?, selection: ExportSelectionState, tracks: [RecordedTrack],
              filter: AppExportQueryFilter?, mutations: ImportedPathMutationSet, policy: ExportPrivacy?) -> [Day] {
        let next = Key(selection: selection, tracks: tracks, filter: filter, deletions: mutations.deletions,
                       policy: policy, hasContent: content != nil)
        if self.content === content, key == next { return days }
        self.content = content
        key = next
        days = []
        guard let policy else { return [] }
        days = policy.filtered(ExportSelectionContent.exportDays(
            importedExport: content?.export, selection: selection, recordedTracks: tracks,
            queryFilter: filter, mutations: mutations
        ))
        return days
    }
}
