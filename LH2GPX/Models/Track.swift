import Foundation
import LH2GPXCore
import SwiftData

/// Ein Weg. Die Punkte liegen als ein Blob (`PointCodec`) in externem Speicher,
/// damit der CloudKit-Sync auch bei langen Wegen schnell bleibt.
@Model
nonisolated
final class Track {
    enum Source: String, Codable, CaseIterable {
        case googleTimeline
        case gpxImport
        case recording
    }

    var name: String = ""
    var sourceRaw: String = Source.recording.rawValue
    var activityType: String?
    var startDate: Date?
    var endDate: Date?
    var distanceMeters: Double = 0
    var pointCount: Int = 0

    @Attribute(.externalStorage)
    var pointData: Data?

    var day: Day?

    init(name: String, source: Source, points: [TrackPoint], activityType: String? = nil) {
        self.name = name
        self.sourceRaw = source.rawValue
        self.activityType = activityType
        setPoints(points)
    }

    /// Reuse the prevalidated binary payload; do not decode/re-encode during commit.
    init(staged record:StagedImportRecord) {
        name = record.name ?? ""
        sourceRaw = (record.kind == .googleTrack ? Source.googleTimeline : Source.gpxImport).rawValue
        activityType = record.activity
        startDate = record.start
        endDate = record.end
        distanceMeters = record.meters
        pointCount = record.pointCount
        pointData = record.blob
    }

    var source: Source {
        Source(rawValue: sourceRaw) ?? .recording
    }

    /// Google-Aktivität: nur Start und Ziel, Distanz von Google.
    var isGoogleActivity: Bool {
        source == .googleTimeline && activityType != nil
    }

    /// Metadata-only preflight; the replay engine validates the actual points.
    var canPrepareReplay: Bool {
        guard !isGoogleActivity, (2...50_000).contains(pointCount),
              let startDate, let endDate else { return false }
        return endDate > startDate
    }

    var points: [TrackPoint] {
        guard let pointData else { return [] }
        return (try? PointCodec.decode(pointData)) ?? []
    }

    func setPoints(_ points: [TrackPoint]) {
        pointData = PointCodec.encode(points)
        pointCount = points.count
        distanceMeters = TrackStats.totalDistance(points)
        startDate = nil; endDate = nil
        for point in points {
            if let time = point.timestamp {
                startDate = min(startDate ?? time,time)
                endDate = max(endDate ?? time,time)
            }
        }
    }
}
