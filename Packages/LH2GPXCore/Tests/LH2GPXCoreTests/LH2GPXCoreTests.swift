import Foundation
import Testing
@testable import LH2GPXCore

struct PointCodecTests {
    @Test func roundTripKeepsAllFields() throws {
        let points = [
            TrackPoint(latitude: 52.52, longitude: 13.405, timestamp: Date(timeIntervalSince1970: 1_700_000_000), elevation: 34.5),
            TrackPoint(latitude: 48.137, longitude: 11.575),
        ]
        let decoded = try PointCodec.decode(PointCodec.encode(points))
        #expect(decoded == points)
    }

    @Test func emptyListRoundTrips() throws {
        #expect(try PointCodec.decode(PointCodec.encode([])).isEmpty)
    }

    @Test func rejectsTruncatedData() {
        var data = PointCodec.encode([TrackPoint(latitude: 1, longitude: 1)])
        data.removeLast()
        #expect(throws: PointCodec.DecodingError.truncated) { try PointCodec.decode(data) }
    }

    @Test func rejectsUnknownVersion() {
        var data = PointCodec.encode([])
        data[0] = 99
        #expect(throws: PointCodec.DecodingError.unsupportedVersion(99)) { try PointCodec.decode(data) }
    }
}

struct TrackStatsTests {
    @Test func berlinToMunichIsAbout504Kilometers() {
        let berlin = TrackPoint(latitude: 52.5200, longitude: 13.4050)
        let munich = TrackPoint(latitude: 48.1372, longitude: 11.5755)
        let km = TrackStats.distance(berlin, munich) / 1000
        #expect(abs(km - 504) < 3)
    }

    @Test func durationUsesFirstAndLastTimestamp() {
        let points = [
            TrackPoint(latitude: 1, longitude: 1, timestamp: Date(timeIntervalSince1970: 100)),
            TrackPoint(latitude: 1, longitude: 2),
            TrackPoint(latitude: 1, longitude: 3, timestamp: Date(timeIntervalSince1970: 400)),
        ]
        #expect(TrackStats.duration(points) == 300)
        #expect(TrackStats.duration([TrackPoint(latitude: 1, longitude: 1)]) == nil)
    }
}

struct GPXWriterTests {
    @Test func writesTrackWithEscapedName() {
        let gpx = GPXWriter.write([
            GPXTrack(name: "Rad & Bahn", points: [
                TrackPoint(latitude: 52.5, longitude: 13.4, timestamp: Date(timeIntervalSince1970: 0), elevation: 10),
            ]),
        ])
        #expect(gpx.contains("<gpx version=\"1.1\""))
        #expect(gpx.contains("<name>Rad &amp; Bahn</name>"))
        #expect(gpx.contains("<trkpt lat=\"52.5000000\" lon=\"13.4000000\"><ele>10.0</ele><time>1970-01-01T00:00:00Z</time></trkpt>"))
    }

    @Test func writesWaypointsBeforeTracks() {
        let gpx = GPXWriter.write(
            [GPXTrack(name: "t", points: [TrackPoint(latitude: 1, longitude: 1)])],
            waypoints: [GPXWaypoint(name: "Café <1>", point: TrackPoint(latitude: 52.5, longitude: 13.4))]
        )
        #expect(gpx.contains("<wpt lat=\"52.5000000\" lon=\"13.4000000\"><name>Café &lt;1&gt;</name></wpt>"))
        let wpt = gpx.range(of: "<wpt")!, trk = gpx.range(of: "<trk>")!
        #expect(wpt.lowerBound < trk.lowerBound)
    }

    @Test func skipsInvalidPoints() {
        let gpx = GPXWriter.write([GPXTrack(name: "x", points: [TrackPoint(latitude: 0, longitude: 0)])])
        #expect(!gpx.contains("<trkpt"))
    }
}
