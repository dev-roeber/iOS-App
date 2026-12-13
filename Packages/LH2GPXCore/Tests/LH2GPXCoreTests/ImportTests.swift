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
