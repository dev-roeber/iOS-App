import Foundation
import Testing
@testable import LH2GPXCore

@Test func recordingSegmentsPreserveEveryStepAcrossMidnightAndChunkLimits() throws {
    var cal = Calendar(identifier:.gregorian)
    cal.timeZone = try #require(TimeZone(identifier:"UTC"))
    let start = Date(timeIntervalSince1970:86340)
    let points = (0..<5).map { TrackPoint(latitude:53,longitude:8+Double($0)*0.001,timestamp:start.addingTimeInterval(Double($0)*60)) }
    let parts = try RecordingSegments.split(points,fallback:start,calendar:cal,limit:3)
    #expect(parts.count == 3)
    #expect(parts.allSatisfy { $0.points.count <= 3 })
    #expect(parts[0].day != parts[1].day)
    #expect(parts[0].points.last == parts[1].points.first)
    #expect(abs(parts.reduce(0){ $0+TrackStats.totalDistance($1.points) }-TrackStats.totalDistance(points)) < 0.001)
}

@Test func streamedGPXMatchesInMemoryWriterAndSanitizesMetadata() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:url) }
    try Data().write(to:url)
    let handle = try FileHandle(forWritingTo:url)
    let point = TrackPoint(latitude:53,longitude:8,elevation:.infinity)
    let tracks = [GPXTrack(name:"A&<B",points:[point])]
    let waypoints = [GPXWaypoint(name:"Place",point:point)]
    var stream = try GPXWriter.Stream(handle:handle)
    try stream.append(waypoints:waypoints)
    try stream.append(tracks:tracks)
    try stream.finish()
    try handle.close()
    let text = try String(contentsOf:url,encoding:.utf8)
    #expect(text == GPXWriter.write(tracks,waypoints:waypoints))
    #expect(!text.contains("inf"))
    #expect(text.contains("A&amp;&lt;B"))
}

@Test func recordingGapDoesNotCreateInventedStep() throws {
    let start = Date(timeIntervalSince1970:0)
    let a = TrackPoint(latitude:53,longitude:8,timestamp:start)
    let b = TrackPoint(latitude:53,longitude:9,timestamp:start.addingTimeInterval(400))
    let c = TrackPoint(latitude:53,longitude:9.001,timestamp:start.addingTimeInterval(460))
    let segments = try RecordingSegments.split([a,b,c],fallback:start)
    #expect(segments.count == 2)
    #expect(segments[0].points == [a])
    #expect(segments[1].points == [b,c])
}

@Test func timelineMetadataAndPartialPathsAreDistinguished() throws {
    let source = Data("""
    [{"startTime":"2026-01-01T10:00:00Z","endTime":"2026-01-01T10:05:00Z","timelineMemory":{}},
     {"startTime":"2026-01-01T10:00:00Z","endTime":"2026-01-01T10:05:00Z","timelinePath":[{"point":"geo:53,8","time":"2026-01-01T10:00:00Z"},{"point":"invalid"}]}]
    """.utf8)
    var last: GoogleTimelineParser.ScanProgress?
    var records = 0
    _ = try GoogleTimelineParser.parse(source,progress:{last=$0}) {_ in records += 1}
    #expect(last?.entries == 2)
    #expect(last?.metadata == 1)
    #expect(last?.skipped == 1)
    #expect(last?.partial == 1)
    #expect(records == 1)
}

@Test func gpxWriterDoesNotBridgeInvalidCoordinates() {
    let a = TrackPoint(latitude:53,longitude:8)
    let invalid = TrackPoint(latitude:.nan,longitude:8)
    let b = TrackPoint(latitude:53,longitude:9)
    let text = GPXWriter.write([GPXTrack(name:"Gap",points:[a,invalid,b])])
    #expect(text.components(separatedBy:"<trkseg>").count == 3)
    #expect(text.components(separatedBy:"<trkpt ").count == 3)
    #expect(!text.contains("nan"))
}

@Test func gpxStreamingRejectsWaypointsAfterTracks() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:url) }
    try Data().write(to:url)
    let handle = try FileHandle(forWritingTo:url)
    defer { try? handle.close() }
    let point = TrackPoint(latitude:53,longitude:8)
    var stream = try GPXWriter.Stream(handle:handle)
    try stream.append(tracks:[GPXTrack(name:"Track",points:[point])])
    #expect(throws: CocoaError.self) {
        try stream.append(waypoints:[GPXWaypoint(name:"Waypoint",point:point)])
    }
    try stream.finish()
}

@Test func recordingSegmentsRejectNonfiniteTimestamps() {
    let point = TrackPoint(latitude:53,longitude:8,timestamp:Date(timeIntervalSince1970:.infinity))
    #expect(throws: CocoaError.self) { try RecordingSegments.split([point],fallback:.now) }
}
