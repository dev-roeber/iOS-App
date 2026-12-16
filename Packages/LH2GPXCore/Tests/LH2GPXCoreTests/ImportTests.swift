import Foundation
import Testing
@testable import LH2GPXCore

struct GoogleTimelineParserTests {
    private func records(_ json: String) throws -> (GoogleTimelineParser.Format, [TimelineRecord]) {
        var result: [TimelineRecord] = []
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let format = try GoogleTimelineParser.parse(Data(json.utf8), calendar: calendar) { result.append($0) }
        return (format, result)
    }

    @Test func readsIPhoneExport() throws {
        let json = """
        [
          {"startTime":"2024-05-01T08:00:00.000+02:00","endTime":"2024-05-01T09:00:00.000+02:00",
           "visit":{"hierarchyLevel":"0","topCandidate":{"placeID":"abc","semanticType":"Home","placeLocation":"geo:52.520000,13.405000"}}},
          {"startTime":"2024-05-01T09:00:00.000+02:00","endTime":"2024-05-01T09:30:00.000+02:00",
           "activity":{"start":"geo:52.520000,13.405000","end":"geo:52.530000,13.415000","distanceMeters":"1500.5",
                       "topCandidate":{"type":"walking","probability":"0.9"}}},
          {"startTime":"2024-05-01T08:00:00.000+02:00","endTime":"2024-05-01T10:00:00.000+02:00",
           "timelinePath":[{"point":"geo:52.52,13.405","durationMinutesOffsetFromStartTime":"0"},
                           {"point":"geo:52.53,13.415","durationMinutesOffsetFromStartTime":"30"}]}
        ]
        """
        let (format, result) = try records(json)
        #expect(format == .iPhoneExport)
        #expect(result.count == 3)

        guard case .visit(let visit) = result[0] else { Issue.record("Kein Aufenthalt"); return }
        #expect(visit.latitude == 52.52 && visit.longitude == 13.405)
        #expect(visit.placeID == "abc")

        guard case .activity(let activity) = result[1] else { Issue.record("Keine Aktivität"); return }
        #expect(activity.type == "walking")
        #expect(activity.distanceMeters == 1500.5)

        guard case .path(let path) = result[2] else { Issue.record("Kein Weg"); return }
        #expect(path.points.count == 2)
        #expect(path.points[1].timestamp == path.start.addingTimeInterval(30 * 60))
    }

    @Test func readsSemanticSegments() throws {
        let json = """
        {"semanticSegments":[
          {"startTime":"2024-05-01T08:00:00.000+02:00","endTime":"2024-05-01T10:00:00.000+02:00",
           "timelinePath":[{"point":"52.5200000°, 13.4050000°","time":"2024-05-01T08:05:00.000+02:00"}]},
          {"startTime":"2024-05-01T10:00:00.000+02:00","endTime":"2024-05-01T11:00:00.000+02:00",
           "visit":{"topCandidate":{"placeId":"xyz","semanticType":"WORK","placeLocation":{"latLng":"52.5300000°, 13.4150000°"}}}},
          {"startTime":"2024-05-01T11:00:00.000+02:00","endTime":"2024-05-01T11:20:00.000+02:00",
           "activity":{"start":{"latLng":"52.53°, 13.415°"},"end":{"latLng":"52.54°, 13.42°"},"distanceMeters":2100.0,
                       "topCandidate":{"type":"IN_PASSENGER_VEHICLE"}}}
        ],"rawSignals":[{"position":{"LatLng":"1°, 1°"}}],"userLocationProfile":{}}
        """
        let (format, result) = try records(json)
        #expect(format == .semanticSegments)
        #expect(result.count == 3)
        guard case .visit(let visit) = result[1] else { Issue.record("Kein Aufenthalt"); return }
        #expect(visit.placeID == "xyz")
        guard case .activity(let activity) = result[2] else { Issue.record("Keine Aktivität"); return }
        #expect(activity.distanceMeters == 2100)
        #expect(activity.type == "IN_PASSENGER_VEHICLE")
    }

    @Test func readsRecordsAsOnePathPerDay() throws {
        let json = """
        {"locations":[
          {"latitudeE7":525200000,"longitudeE7":134050000,"timestamp":"2024-05-01T08:00:00Z"},
          {"latitudeE7":525300000,"longitudeE7":134150000,"timestamp":"2024-05-01T09:00:00.123Z"},
          {"latitudeE7":525400000,"longitudeE7":134250000,"timestampMs":"1714640400000"}
        ]}
        """
        let (format, result) = try records(json)
        #expect(format == .records)
        #expect(result.count == 2)
        guard case .path(let first) = result[0] else { Issue.record("Kein Weg"); return }
        #expect(first.points.count == 2)
    }

    @Test func handlesEscapedStringsAndNesting() throws {
        let json = """
        [{"startTime":"2024-05-01T08:00:00Z","visit":{"topCandidate":{"semanticType":"a \\"]}\\" b","placeLocation":"geo:1.5,2.5"}}}]
        """
        let (_, result) = try records(json)
        #expect(result.count == 1)
    }

    @Test func rejectsUnknownObject() {
        #expect(throws: GoogleTimelineParser.ParseError.unknownFormat) {
            _ = try records(#"{"foo":[1,2]}"#)
        }
    }

    @Test func parsesDateFormats() {
        let expected = Date(timeIntervalSince1970: 1_714_543_200) // 2024-05-01T06:00:00Z
        #expect(DateParsing.iso8601("2024-05-01T08:00:00.000+02:00") == expected)
        #expect(DateParsing.iso8601("2024-05-01T08:00:00+02:00") == expected)
        #expect(DateParsing.iso8601("2024-05-01T06:00:00Z") == expected)
        #expect(DateParsing.iso8601("2024-05-01T06:00:00.250Z") == expected.addingTimeInterval(0.25))
        #expect(DateParsing.iso8601("kein Datum") == nil)
    }

    @Test func parsesCoordinateFormats() {
        #expect(GoogleTimelineParser.coordinate(from: "geo:52.5,13.4,34") == TrackPoint(latitude: 52.5, longitude: 13.4))
        #expect(GoogleTimelineParser.coordinate(from: "52.5°, 13.4°") == TrackPoint(latitude: 52.5, longitude: 13.4))
        #expect(GoogleTimelineParser.coordinate(from: "kaputt") == nil)
    }
}

struct GPXParserTests {
    @Test func readsTracksAndRoutes() throws {
        let gpx = """
        <?xml version="1.0"?>
        <gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
          <wpt lat="1" lon="1"><name>Wegpunkt</name></wpt>
          <trk><name>Morgenrunde</name>
            <trkseg>
              <trkpt lat="52.5" lon="13.4"><ele>34.2</ele><time>2024-05-01T06:00:00Z</time></trkpt>
              <trkpt lat="52.51" lon="13.41"><time>2024-05-01T06:01:00.500Z</time></trkpt>
            </trkseg>
            <trkseg><trkpt lat="52.52" lon="13.42"/></trkseg>
          </trk>
          <rte><name>Plan</name><rtept lat="48.1" lon="11.5"/></rte>
        </gpx>
        """
        let tracks = try GPXParser.parse(Data(gpx.utf8))
        #expect(tracks.count == 2)
        #expect(tracks[0].name == "Morgenrunde")
        #expect(tracks[0].points.count == 3)
        #expect(tracks[0].points[0].elevation == 34.2)
        #expect(tracks[0].points[1].timestamp != nil)
        #expect(tracks[1].name == "Plan")
    }

    @Test func roundTripsWithWriter() throws {
        let original = [GPXTrack(name: "A & B", points: [
            TrackPoint(latitude: 52.5, longitude: 13.4, timestamp: Date(timeIntervalSince1970: 1_700_000_000), elevation: 12),
            TrackPoint(latitude: 52.6, longitude: 13.5),
        ])]
        let parsed = try GPXParser.parse(Data(GPXWriter.write(original).utf8))
        #expect(parsed.count == 1)
        #expect(parsed[0].name == "A & B")
        #expect(parsed[0].points.count == 2)
        #expect(parsed[0].points[0].timestamp == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func rejectsFileWithoutTracks() {
        #expect(throws: GPXParser.ParseError.noTracks) {
            _ = try GPXParser.parse(Data(#"<gpx><wpt lat="1" lon="1"/></gpx>"#.utf8))
        }
    }
}

@Test func stagedImportRoundTripAndCleanup() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:base) }
    let stage = try ImportStaging(base:base)
    let date = Date(timeIntervalSince1970:1_700_000_000)
    let day = Calendar.current.startOfDay(for:date)
    let points = [TrackPoint(latitude:53,longitude:8,timestamp:date),TrackPoint(latitude:53.001,longitude:8,timestamp:date.addingTimeInterval(30))]
    for n in 0..<1200 {
        let d = day.addingTimeInterval(Double(n%2)*86400)
        try stage.append(StagedImportRecord(kind:.googleTrack,date:d,name:"synthetic",points:points))
    }
    let batches = try stage.finish()
    #expect(batches.count==2)
    #expect(batches.allSatisfy{$0.records==600})
    var records = 0
    for batch in batches {
        try ImportStaging.read(batch) { record in
            #expect(record.kind == .googleTrack)
            let blob = try #require(record.blob)
            #expect(try PointCodec.decode(blob) == points)
            records += 1
        }
        try ImportStaging.discard(batch)
    }
    #expect(records==1200)
    #expect(stage.totalBytes>0)
    let folder = stage.folder
    stage.cleanup()
    #expect(!FileManager.default.fileExists(atPath:folder.path))
}

@Test func timelineProgressAndMalformedEnd() throws {
    let json = #"{"semanticSegments":[{"startTime":"2024-05-01T08:00:00Z","visit":{"topCandidate":{"placeLocation":"geo:53,8"}}},{"startTime":"invalid"}]}"#
    var events:[GoogleTimelineParser.ScanProgress] = []
    var records = 0
    _ = try GoogleTimelineParser.parse(Data(json.utf8),progress:{events.append($0)}) { _ in records += 1 }
    #expect(records==1)
    #expect(events.last?.entries==2)
    #expect(events.last?.skipped==1)
    #expect(events.last?.totalBytes==json.utf8.count)
    #expect(events[0].bytesRead<events[1].bytesRead)
    for invalid in [json+"garbage","[] trailing","[{} , ]",#"{"locations":[],"semanticSegments":[]}"#] {
        do {
            _ = try GoogleTimelineParser.parse(Data(invalid.utf8)) { _ in }
            Issue.record("Invalid or ambiguous input accepted")
        } catch { }
    }
}

@Test func streamingGPXSegmentsWaypointsAndLargeTrack() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".gpx")
    defer { try? FileManager.default.removeItem(at:file) }
    let xml = """
    <gpx version="1.1"><wpt lat="53" lon="8"><name>Test</name></wpt><trk><name>Test track</name>
    <trkseg><trkpt lat="53" lon="8"/><trkpt lat="53.01" lon="8"/></trkseg>
    <trkseg><trkpt lat="54" lon="9"/><trkpt lat="54.01" lon="9"/></trkseg></trk></gpx>
    """
    try Data(xml.utf8).write(to:file)
    var tracks:[GPXTrack] = []
    var waypoints:[GPXWaypoint] = []
    try GPXParser.stream(fileAt:file) { record in
        switch record { case .track(let t):tracks.append(t); case .waypoint(let w):waypoints.append(w) }
    }
    #expect(tracks.map(\.name)==["Test track","Test track"])
    #expect(tracks.map{$0.points.count}==[2,2])
    #expect(waypoints.first?.name=="Test")
    let body = (0..<40_005).map { "<trkpt lat=\"53\" lon=\"\(8+Double($0)*0.000001)\"/>" }.joined()
    try Data(("<gpx><trk><trkseg>"+body+"</trkseg></trk></gpx>").utf8).write(to:file)
    tracks = []
    try GPXParser.stream(fileAt:file) { if case .track(let t) = $0 { tracks.append(t) } }
    #expect(tracks.map{$0.points.count}==[20_000,20_000,7])
    #expect(tracks[0].points.last==tracks[1].points.first)
    #expect(tracks[1].points.last==tracks[2].points.first)
    try Data("<gpx><trk><trkseg><trkpt lat=\"53\" lon=\"8\"/></trkseg>".utf8).write(to:file)
    #expect(throws:GPXParser.ParseError.self) { try GPXParser.stream(fileAt:file) { _ in } }
}

@Test func largeRawTimelineBoundedChunks() throws {
    let date = "2024-05-01T08:00:00Z"
    let record = "{\"latitudeE7\":530000000,\"longitudeE7\":80000000,\"timestamp\":\"\(date)\"}"
    let count = 40_005
    let json = "{\"locations\":["+Array(repeating:record,count:count).joined(separator:",")+"]}"
    var paths:[Int] = []
    _ = try GoogleTimelineParser.parse(Data(json.utf8)) { if case .path(let p) = $0 { paths.append(p.points.count) } }
    #expect(paths==[20_000,20_000,7])
}

@Test func legacySemanticTimeline() throws {
    let json = """
    {"timelineObjects":[
    {"placeVisit":{"location":{"latitudeE7":530000000,"longitudeE7":80000000,"placeId":"test"},"duration":{"startTimestamp":"2024-05-01T08:00:00Z"}}},
    {"activitySegment":{"startLocation":{"latitudeE7":530000000,"longitudeE7":80000000},"endLocation":{"latitudeE7":531000000,"longitudeE7":80100000},"duration":{"startTimestampMs":"1714550400000","endTimestampMs":"1714554000000"},"activityType":"IN_PASSENGER_VEHICLE","distance":1234}}
    ]}
    """
    var records:[TimelineRecord] = []
    let format = try GoogleTimelineParser.parse(Data(json.utf8)) { records.append($0) }
    #expect(format == .timelineObjects)
    #expect(records.count==2)
    guard case .activity(let activity) = records[1] else { Issue.record("Missing activity"); return }
    #expect(activity.distanceMeters==1234)
}

@Test func pointCodecLargeBlobWithoutCopy() throws {
    let count = 100_000
    let points = (0..<count).map { TrackPoint(latitude:53,longitude:8+Double($0)*0.000001,
        timestamp:Date(timeIntervalSince1970:1_700_000_000+Double($0)),elevation:15) }
    let encoded = PointCodec.encode(points)
    #expect(encoded.count==5+count*32)
    #expect(try PointCodec.decode(encoded)==points)
    #expect(throws:PointCodec.DecodingError.self) { try PointCodec.decode(Data(encoded.dropLast())) }
}

@Test func importStageValidationAndProgress() throws {
    let stage = try ImportStaging()
    defer { stage.cleanup() }
    let date = Date(timeIntervalSince1970:1_700_000_000)
    try stage.append(StagedImportRecord(kind:.gpxTrack,date:date,name:"test",points:[
        TrackPoint(latitude:53,longitude:8),TrackPoint(latitude:53.001,longitude:8)
    ]))
    let batches = try stage.finish()
    let batch = try #require(batches.first)
    try ImportStaging.validate(batch)
    // Corrupt a staged file without relying on private filename properties.
    let files = try FileManager.default.contentsOfDirectory(at:stage.folder,includingPropertiesForKeys:nil)
    let file = try #require(files.first)
    try Data([0,0,0,0]).write(to:file)
    #expect(throws:ImportStaging.Failure.self) { try ImportStaging.validate(batch) }

    let p = ImportWorkProgress.self
    #expect(p.fraction(phase:.preparing,file:1,files:2,phaseFraction:0) == 0)
    #expect(p.fraction(phase:.scanning,file:2,files:2,phaseFraction:1) == 0.45)
    #expect(p.fraction(phase:.validating,file:2,files:2,phaseFraction:1) >= 0.55)
    #expect(p.fraction(phase:.saving,file:2,files:2,phaseFraction:1) >= 0.99)
    #expect(p.fraction(phase:.indexing,file:2,files:2,phaseFraction:nil) >= 0.99)
    #expect(p.fraction(phase:.done,file:2,files:2,phaseFraction:nil) == 1)
    #expect(p.fraction(phase:.scanning,file:1,files:1,phaseFraction:.nan) == 0.225)
}

@Test func persistentImportCheckpointAndReplayBoundary() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:base) }
    var stage:ImportStaging? = try ImportStaging(base:base)
    let date = Date(timeIntervalSince1970:1_700_000_000)
    for i in 0..<3 {
        try stage?.append(StagedImportRecord(kind:.gpxTrack,date:date.addingTimeInterval(Double(i)*86400),name:"synthetic",
            points:[TrackPoint(latitude:53,longitude:8),TrackPoint(latitude:53.001,longitude:8)]))
    }
    let folder = try #require(stage?.folder)
    let finished = try stage?.finish()
    let batches = try #require(finished)
    var job = ImportCheckpoint(files:1,tracks:3,visits:0,points:6,skipped:0,batches:batches)
    job.approved = true
    try job.write(in:folder)
    stage?.retainForRecovery()
    stage = nil
    let manifest = try Data(contentsOf:folder.appendingPathComponent("checkpoint.json"))
    job.counts.days = 1; job.counts.tracks = 1; job.counts.points = 2
    try job.write(in:folder)
    try ImportStaging.discard(batches[0])
    let restored = try ImportCheckpoint.load(from:folder)
    #expect(restored.approved && !restored.paused)
    #expect(restored.remaining == 2)
    #expect(restored.counts.tracks == 1)
    #expect(try Data(contentsOf:folder.appendingPathComponent("checkpoint.json")) == manifest)
    for reference in restored.batches.dropFirst(restored.counts.days) {
        try ImportStaging.validate(reference.resolve(in:folder))
    }
    // A corrupted cursor must fail closed instead of silently resuming at zero.
    try Data("{}".utf8).write(to:folder.appendingPathComponent("cursor.json"))
    do { _ = try ImportCheckpoint.load(from:folder); Issue.record("Corrupt cursor accepted") } catch { }
}

@Test func importMemoryAndSimilarityPolicies() {
    #expect(ImportResourcePolicy.delayMilliseconds(availableBytes:1024*1024*1024,lowPower:false,thermal:0)==15)
    #expect(ImportResourcePolicy.delayMilliseconds(availableBytes:300*1024*1024,lowPower:false,thermal:0)==150)
    #expect(ImportResourcePolicy.delayMilliseconds(availableBytes:200*1024*1024,lowPower:false,thermal:0)==600)
    #expect(ImportResourcePolicy.shouldSuspend(availableBytes:0))
    #expect(ImportResourcePolicy.shouldSuspend(availableBytes:100*1024*1024))
    #expect(!ImportResourcePolicy.shouldSuspend(availableBytes:nil))
    let a = TrackPoint(latitude:53,longitude:8), b = TrackPoint(latitude:53.00001,longitude:8)
    let date = Date(timeIntervalSince1970:1_700_000_000)
    #expect(ImportSimilarity.visit(placeID:"synthetic",otherID:"synthetic",a:a,b:b,start:date,end:date.addingTimeInterval(300),otherStart:date.addingTimeInterval(30),otherEnd:date.addingTimeInterval(310)))
    #expect(!ImportSimilarity.visit(placeID:"synthetic",otherID:"other",a:a,b:b,start:date,end:date,otherStart:date,otherEnd:date))
    #expect(!ImportSimilarity.visit(placeID:"synthetic",otherID:"synthetic",a:a,b:b,start:nil,end:nil,otherStart:nil,otherEnd:nil))
}

@Test func importSyntheticMillionPointBenchmark() throws {
    let count = ProcessInfo.processInfo.environment["LH2GPX_IMPORT_BENCHMARK"] == "1" ? 2_000_000 : 40_000
    let result = try ImportBenchmark.run(points:count)
    #expect(result.points == count)
    #expect(result.bytes > 0)
    #expect(result.totalSeconds >= result.stagingSeconds)
    print("IMPORT_BENCHMARK points=\(result.points) staging_bytes=\(result.bytes) stage_seconds=\(result.stagingSeconds) total_seconds=\(result.totalSeconds)")
}

@Test func singletonTimelineAndGPXSurviveStagingValidation() throws {
    let inputs = [
        #"[{"startTime":"2024-05-01T08:00:00Z","timelinePath":[{"point":"geo:53,8","time":"2024-05-01T08:05:00Z"}]}]"#,
        #"{"semanticSegments":[{"startTime":"2024-05-02T08:00:00Z","timelinePath":[{"point":"53°, 8°"}]}]}"#,
        #"{"locations":[{"latitudeE7":530000000,"longitudeE7":80000000,"timestamp":"2024-05-03T08:00:00Z"}]}"#
    ]
    let stage = try ImportStaging()
    defer { stage.cleanup() }
    var expected = [TrackPoint]()
    for json in inputs {
        try GoogleTimelineParser.parse(Data(json.utf8)) { record in
            guard case .path(let path) = record else { Issue.record("Expected path"); return }
            #expect(path.points.count == 1)
            expected += path.points
            try stage.append(StagedImportRecord(kind:.googleTrack,date:path.start,name:"synthetic",points:path.points))
        }
    }
    let file = stage.folder.appendingPathComponent("synthetic.gpx")
    try Data(#"<gpx><trk><trkseg><trkpt lat="53" lon="8"><time>2024-05-04T08:00:00Z</time></trkpt></trkseg></trk></gpx>"#.utf8).write(to:file)
    try GPXParser.stream(fileAt:file) { record in
        guard case .track(let track) = record else { Issue.record("Expected GPX track"); return }
        let date = try #require(track.points.first?.timestamp)
        expected += track.points
        try stage.append(StagedImportRecord(kind:.gpxTrack,date:date,name:"synthetic",points:track.points))
    }
    let batches = try stage.finish()
    #expect(batches.count == 4)
    var actual = [TrackPoint]()
    for batch in batches {
        try ImportStaging.validate(batch)
        try ImportStaging.read(batch) { record in
            #expect(record.pointCount == 1)
            #expect(record.meters == 0)
            let blob = try #require(record.blob)
            actual += try PointCodec.decode(blob)
        }
    }
    #expect(actual == expected)
}

@Test func invalidStagedTracksRemainRejectedWithReason() throws {
    let date = Date(timeIntervalSince1970:1_700_000_000)
    let p = TrackPoint(latitude:53,longitude:8)
    let invalid:[(StagedImportRecord,ImportStaging.ValidationFailure.Reason)] = [
        (.init(kind:.googleTrack,date:date,name:nil,points:[]),.pointCount),
        (.init(kind:.googleTrack,date:date,name:nil,points:[p],activity:"walking"),.pointCount),
        (.init(kind:.gpxTrack,date:date,name:nil,points:[p],reportedMeters:42),.singletonDistance),
        (.init(kind:.googleTrack,date:date,name:nil,points:[TrackPoint(latitude:91,longitude:8)]),.coordinate),
        (.init(kind:.googleTrack,date:date,name:nil,points:[TrackPoint(latitude:53,longitude:8,elevation:.infinity)]),.coordinate)
    ]
    for (record,reason) in invalid {
        let stage = try ImportStaging()
        defer { stage.cleanup() }
        try stage.append(.init(kind:.googleTrack,date:date,name:nil,points:[p]))
        try stage.append(record)
        let batches = try stage.finish()
        let batch = try #require(batches.first)
        do {
            try ImportStaging.validate(batch)
            Issue.record("Invalid staged record accepted")
        } catch let failure as ImportStaging.ValidationFailure {
            #expect(failure.record == 2)
            #expect(failure.reason == reason)
        }
    }
}

@Test func multiYearMixedStagingValidation() throws {
    // Match the reported day and record counts, not the user's location data.
    var calendar = Calendar(identifier:.gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT:0)!
    let stage = try ImportStaging(calendar:calendar)
    defer { stage.cleanup() }
    let date = Date(timeIntervalSince1970:1_400_000_000)
    var tracks = 0, visits = 0, points = 0
    for day in 0..<4_425 {
        let d = date.addingTimeInterval(Double(day)*86400)
        let p = TrackPoint(latitude:53,longitude:8,timestamp:d)
        let q = TrackPoint(latitude:53.001,longitude:8,timestamp:d.addingTimeInterval(60))
        for i in 0..<10 {
            let samples = i == 0 ? [p] : [p,q]
            try stage.append(.init(kind:.googleTrack,date:d,name:nil,points:samples))
            tracks += 1; points += samples.count
        }
        for _ in 0..<(day<1_448 ? 6 : 5) {
            try stage.append(.init(kind:.googleVisit,date:d,name:nil,latitude:53,longitude:8,start:d,end:nil))
            visits += 1
        }
    }
    let batches = try stage.finish()
    #expect(batches.count == 4_425)
    #expect(tracks == 44_250)
    #expect(visits == 23_573)
    var readTracks = 0,readVisits = 0,readPoints = 0
    for batch in batches {
        try ImportStaging.validate(batch)
        try ImportStaging.read(batch) { record in
            if record.isTrack { readTracks += 1; readPoints += record.pointCount }
            else { readVisits += 1 }
        }
    }
    #expect(readTracks == tracks && readVisits == visits && readPoints == points)
}
