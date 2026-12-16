import Foundation
import Testing
import LH2GPXCore

private func replayPoint(_ seconds: Double, _ lon: Double, elevation: Double? = nil) -> TrackPoint {
    TrackPoint(latitude: 53, longitude: lon, timestamp: Date(timeIntervalSince1970: seconds), elevation: elevation)
}

@Test func replayInterpolatesAndPreservesGaps() throws {
    let path = try RouteReplay(points: [replayPoint(0, 8, elevation: 10), replayPoint(10, 8.01, elevation: 20), replayPoint(400, 8.02), replayPoint(410, 8.03)])
    #expect(path.segments == [0..<2, 2..<4])
    #expect(path.duration == 410)
    let middle = path.sample(at: 5)
    #expect(middle.isInterpolated)
    #expect(abs((middle.point?.longitude ?? 0) - 8.005) < 0.00001)
    #expect(middle.point?.elevation == 15)
    #expect(middle.speed != nil)
    #expect(path.sample(at: 100).point == nil)
    #expect(path.sample(at: 100).meters == path.sample(at: 10).meters)
    #expect(path.sample(at: 400).point != nil)
    #expect(path.sample(at: -1).date == path.points[0].timestamp)
    #expect(path.sample(at: 900).date == path.points[3].timestamp)
}

@Test func replayRejectsMissingOrDisorderedTimes() {
    #expect(throws: RouteReplay.Failure.invalidTrack) { try RouteReplay(points: [replayPoint(10, 8), replayPoint(10, 8.01)]) }
    #expect(throws: RouteReplay.Failure.invalidTrack) { try RouteReplay(points: [replayPoint(10, 8), TrackPoint(latitude: 53, longitude: 8.01)]) }
    #expect(throws: RouteReplay.Failure.invalidTrack) { try RouteReplay(points: [replayPoint(10, 8)]) }
}

@Test func replayUsesShortLongitudeAcrossDateline() throws {
    let path = try RouteReplay(points: [replayPoint(0, 179.99), replayPoint(10, -179.99)])
    #expect(abs(abs(path.sample(at: 5).point?.longitude ?? 0) - 180) < 0.000001)
}

@Test func replaySyntheticBenchmark() throws {
    let result = try RouteReplayBenchmark.run()
    #expect(result.points == 50_000)
    #expect(result.lookups == 20_000)
    #expect(result.checksum.isFinite && result.checksum > 0)
    #expect(result.preparationSeconds >= 0)
    #expect(result.lookupSeconds >= 0)
    print("Replay benchmark: \(result.points) points, \(result.lookups) lookups, prepare \(result.preparationSeconds)s, lookups \(result.lookupSeconds)s")
}

@Test func replayDoesNotExposeNonfiniteElevation() throws {
    let path = try RouteReplay(points: [replayPoint(0, 8, elevation: .infinity), replayPoint(10, 8.01, elevation: 20)])
    #expect(path.sample(at: 0).point?.elevation == nil)
    #expect(path.sample(at: 5).point?.elevation == nil)
}

@Test func replayPreparationHandlesMinuteResolutionWithoutInventingTime() throws {
    let a = replayPoint(0, 8), b = replayPoint(60, 8.01)
    let path = try RouteReplay.preparing([a, a, b, replayPoint(60, 8.02), replayPoint(120, 8.03), replayPoint(180, 8.04)])
    #expect(path.omittedPoints == 3)
    #expect(path.points.count == 3)
    #expect(path.segments == [0..<1, 1..<3])
    #expect(path.sample(at: 60).point == nil)
    #expect(path.sample(at: 120).point?.longitude == 8.03)
    #expect(path.sample(at: 150).isInterpolated)
    #expect(path.sample(at: 120).meters == 0)
    #expect(throws: RouteReplay.Failure.invalidTrack) { try RouteReplay.preparing([b, a]) }
}

@Test func replayDoesNotInterpolateImplausibleSpeed() throws {
    let path = try RouteReplay.preparing([replayPoint(0, 8), replayPoint(10, 40), replayPoint(70, 40.01)])
    #expect(path.implausibleSteps == 1)
    #expect(path.segments == [0..<1, 1..<3])
    #expect(path.sample(at: 5).point == nil)
    #expect(path.sample(at: 10).meters == 0)
    #expect(path.sample(at: 40).point != nil)
    #expect(path.sample(at: 70).meters > 0)
}
