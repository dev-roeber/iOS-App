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
    let path = try RouteReplay(points: [replayPoint(0, 179), replayPoint(10, -179)])
    #expect(abs(path.sample(at: 5).point?.longitude ?? 0) == 180)
}
