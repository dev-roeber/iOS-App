import XCTest
import LocationHistoryConsumer
@testable import LocationHistoryConsumerAppSupport

final class StabilityRegressionTests: XCTestCase {
    func testOverviewRunsShareVerticesAndRespectTotalLineBudget() {
        let samples: [Double] = [0, 0, 0, 10, 10, 10]
        let runs = OverviewSpeedPlan.runs(samples: samples, routeCount: 1)
        XCTAssertEqual(runs.map(\.indices), [0...2, 2...3, 3...5])
        XCTAssertEqual(runs.first?.normalized, 0)
        XCTAssertTrue(OverviewSpeedPlan.runs(samples: [1, .nan], routeCount: 1).isEmpty)
        XCTAssertTrue(OverviewSpeedPlan.runs(samples: [], routeCount: 1).isEmpty)
        let alternating = (0..<220).map { $0 % 4 < 2 ? 0.0 : 20.0 }
        for count in 1...300 {
            let plan = OverviewSpeedPlan.runs(samples: alternating, routeCount: count)
            XCTAssertLessThanOrEqual(count * (1 + max(1, plan.count)), OverviewSpeedPlan.lineLimit)
        }
        XCTAssertTrue(OverviewSpeedPlan.runs(samples: alternating, routeCount: 300).isEmpty)
    }

    func testHalfMillionPointsKeepFullDistanceWhenRenderingIsCapped() {
        let count = 500_000
        var flat: [Double] = []
        flat.reserveCapacity(2 * count)
        var points: [RecordedTrackPoint] = []
        points.reserveCapacity(count)
        for i in 0..<count {
            let longitude = Double(i) * 0.00001
            flat.append(0)
            flat.append(longitude)
            points.append(RecordedTrackPoint(
                latitude: 0, longitude: longitude,
                timestamp: Date(timeIntervalSince1970: Double(i)), horizontalAccuracyM: 5
            ))
        }
        let rendered = LiveTrackRenderCap.apply(points: points, cap: 500)
        XCTAssertTrue(rendered.wasCapped)
        XCTAssertEqual(rendered.originalCount, count)
        XCTAssertLessThanOrEqual(rendered.renderedCount, 500)
        XCTAssertEqual(rendered.points.first, points.first)
        XCTAssertEqual(rendered.points.last, points.last)
        let distance = PathDistanceCalculator.effectiveDistance(rawDistanceM: nil, points: [], flatCoordinates: flat)
        XCTAssertEqual(distance, Double(count - 1) * 0.00001 * .pi / 180 * 6_371_000, accuracy: 0.01)
    }

    func testLegacyRecordingWithoutElevationSurvivesSaveAndReopen() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("RecordedTracks")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fixture = """
        {"schemaVersion":1,"tracks":[{
          "id":"C05AE6BF-A794-49D6-9D91-ED6D4D15A301","dayKey":"2025-01-02",
          "startedAt":"2025-01-02T10:00:00Z","endedAt":"2025-01-02T10:01:00Z",
          "distanceM":12,"captureMode":"foregroundWhileInUse",
          "points":[{"latitude":51,"longitude":7,"timestamp":"2025-01-02T10:00:00Z","horizontalAccuracyM":5}]
        }]}
        """
        try Data(fixture.utf8).write(to: dir.appendingPathComponent("recorded_live_tracks.json"))
        let store = RecordedTrackFileStore(baseDirectory: root)
        let tracks = try store.loadTracks()
        XCTAssertEqual(tracks.first?.points.first?.latitude, 51)
        XCTAssertNil(tracks.first?.points.first?.altitudeM)
        try store.saveTracks(tracks)
        XCTAssertEqual(try RecordedTrackFileStore(baseDirectory: root).loadTracks(), tracks)
    }
}
