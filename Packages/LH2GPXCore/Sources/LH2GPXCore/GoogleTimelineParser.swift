import Foundation

/// Ein Eintrag aus der Google-Zeitachse.
public enum TimelineRecord: Sendable {
    case visit(TimelineVisit)
    case activity(TimelineActivity)
    case path(TimelinePath)
}

public struct TimelineVisit: Sendable, Equatable {
    public var start: Date
    public var end: Date?
    public var latitude: Double
    public var longitude: Double
    public var semanticType: String?
    public var placeID: String?
}

public struct TimelineActivity: Sendable, Equatable {
    public var start: Date
    public var end: Date?
    public var from: TrackPoint
    public var to: TrackPoint
    /// Google-Typ, z. B. `walking` oder `IN_PASSENGER_VEHICLE`.
    public var type: String?
    public var distanceMeters: Double?
}

public struct TimelinePath: Sendable, Equatable {
    public var start: Date
    public var end: Date?
    public var points: [TrackPoint]
}

/// Liest Google-Zeitachsen-Exporte:
/// - iPhone (Google Maps → Zeitachse exportieren): JSON-Array mit `visit` / `activity` / `timelinePath`
/// - Android / neuer Export `Timeline.json`: Objekt mit `semanticSegments`
/// - alter Takeout-Export `Records.json`: Objekt mit `locations` (wird zu einem Weg pro Tag)
public enum GoogleTimelineParser {
    public enum Format: String, Sendable {
        case iPhoneExport, semanticSegments, records
    }

    public enum ParseError: Error, Equatable {
        case unknownFormat
    }

    /// Liest die Datei gemappt und ruft `onRecord` für jeden Eintrag auf.
    @discardableResult
    public static func parse(fileAt url: URL, calendar: Calendar = .current, onRecord: (TimelineRecord) throws -> Void) throws -> Format {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        return try parse(data, calendar: calendar, onRecord: onRecord)
    }

    @discardableResult
    public static func parse(_ data: Data, calendar: Calendar = .current, onRecord: (TimelineRecord) throws -> Void) throws -> Format {
        try data.withUnsafeBytes { raw in
            let scanner = JSONElementScanner(raw)
            let decoder = JSONDecoder()
            let start = scanner.skipWhitespace(0)

            switch scanner.byte(at: start) {
            case UInt8(ascii: "["):
                try scanner.forEachElement(ofArrayAt: start) { range in
                    let entry = try decoder.decode(SegmentEntry.self, from: scanner.data(range))
                    try entry.records().forEach(onRecord)
                }
                return .iPhoneExport

            case UInt8(ascii: "{"):
                var format: Format?
                var recordsCollector = RecordsCollector(calendar: calendar)
                try scanner.forEachMember(ofObjectAt: start) { key, valueStart in
                    guard scanner.byte(at: valueStart) == UInt8(ascii: "[") else { return }
                    switch key {
                    case "semanticSegments":
                        format = .semanticSegments
                        try scanner.forEachElement(ofArrayAt: valueStart) { range in
                            let entry = try decoder.decode(SegmentEntry.self, from: scanner.data(range))
                            try entry.records().forEach(onRecord)
                        }
                    case "locations":
                        format = .records
                        try scanner.forEachElement(ofArrayAt: valueStart) { range in
                            let location = try decoder.decode(RecordsLocation.self, from: scanner.data(range))
                            if let path = recordsCollector.add(location) { try onRecord(.path(path)) }
                        }
                        if let path = recordsCollector.finish() { try onRecord(.path(path)) }
                    default:
                        break
                    }
                }
                guard let format else { throw ParseError.unknownFormat }
                return format

            default:
                throw ParseError.unknownFormat
            }
        }
    }

    // MARK: - Hilfen

    /// Liest `geo:52.5,13.4` (iPhone) und `52.5°, 13.4°` (Android).
    static func coordinate(from text: String?) -> TrackPoint? {
        guard var text else { return nil }
        if text.hasPrefix("geo:") { text.removeFirst(4) }
        let parts = text.replacingOccurrences(of: "°", with: "").split(separator: ",")
        guard parts.count >= 2,
              let lat = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let lon = Double(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        let point = TrackPoint(latitude: lat, longitude: lon)
        return point.isValid ? point : nil
    }

    static func date(from text: String?) -> Date? {
        guard let text else { return nil }
        return DateParsing.iso8601(text)
    }
}

// MARK: - Dekodierbare Rohformen

/// Ein Wert, der als String oder als Objekt `{ "latLng": "…" }` vorkommt.
struct GeoValue: Decodable {
    let text: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            text = string
        } else {
            text = (try? container.decode(LatLngObject.self))?.latLng
        }
    }

    private struct LatLngObject: Decodable { let latLng: String? }
}

/// Zahl, die mal als Zahl, mal als String exportiert wird.
struct FlexibleDouble: Decodable {
    let value: Double?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            value = number
        } else if let string = try? container.decode(String.self) {
            value = Double(string)
        } else {
            value = nil
        }
    }
}

struct SegmentEntry: Decodable {
    struct Candidate: Decodable {
        let placeLocation: GeoValue?
        let semanticType: String?
        let placeID: String?
        let placeId: String?
        let type: String?
    }

    struct Visit: Decodable { let topCandidate: Candidate? }

    struct Activity: Decodable {
        let start: GeoValue?
        let end: GeoValue?
        let distanceMeters: FlexibleDouble?
        let topCandidate: Candidate?
    }

    struct PathPoint: Decodable {
        let point: String?
        let time: String?
        let durationMinutesOffsetFromStartTime: FlexibleDouble?
    }

    let startTime: String?
    let endTime: String?
    let visit: Visit?
    let activity: Activity?
    let timelinePath: [PathPoint]?

    func records() -> [TimelineRecord] {
        guard let start = GoogleTimelineParser.date(from: startTime) else { return [] }
        let end = GoogleTimelineParser.date(from: endTime)
        var result: [TimelineRecord] = []

        if let candidate = visit?.topCandidate,
           let point = GoogleTimelineParser.coordinate(from: candidate.placeLocation?.text) {
            result.append(.visit(TimelineVisit(
                start: start, end: end,
                latitude: point.latitude, longitude: point.longitude,
                semanticType: candidate.semanticType,
                placeID: candidate.placeID ?? candidate.placeId
            )))
        }

        if let activity,
           var from = GoogleTimelineParser.coordinate(from: activity.start?.text),
           var to = GoogleTimelineParser.coordinate(from: activity.end?.text) {
            from.timestamp = start
            to.timestamp = end
            result.append(.activity(TimelineActivity(
                start: start, end: end, from: from, to: to,
                type: activity.topCandidate?.type,
                distanceMeters: activity.distanceMeters?.value
            )))
        }

        if let path = timelinePath {
            let points: [TrackPoint] = path.compactMap { item in
                guard var point = GoogleTimelineParser.coordinate(from: item.point) else { return nil }
                if let time = GoogleTimelineParser.date(from: item.time) {
                    point.timestamp = time
                } else if let minutes = item.durationMinutesOffsetFromStartTime?.value {
                    point.timestamp = start.addingTimeInterval(minutes * 60)
                }
                return point
            }
            if !points.isEmpty {
                result.append(.path(TimelinePath(start: start, end: end, points: points)))
            }
        }
        return result
    }
}

struct RecordsLocation: Decodable {
    let latitudeE7: Int?
    let longitudeE7: Int?
    let altitude: Double?
    let timestamp: String?
    let timestampMs: String?

    var point: TrackPoint? {
        guard let latitudeE7, let longitudeE7 else { return nil }
        var date = GoogleTimelineParser.date(from: timestamp)
        if date == nil, let ms = timestampMs.flatMap(Double.init) {
            date = Date(timeIntervalSince1970: ms / 1000)
        }
        let point = TrackPoint(latitude: Double(latitudeE7) / 1e7, longitude: Double(longitudeE7) / 1e7, timestamp: date, elevation: altitude)
        return point.isValid && date != nil ? point : nil
    }
}

/// Sammelt `Records.json`-Punkte und gibt pro Kalendertag einen Weg aus.
struct RecordsCollector {
    let calendar: Calendar
    private var day: Date?
    private var points: [TrackPoint] = []

    init(calendar: Calendar) {
        self.calendar = calendar
    }

    mutating func add(_ location: RecordsLocation) -> TimelinePath? {
        guard let point = location.point, let time = point.timestamp else { return nil }
        let pointDay = calendar.startOfDay(for: time)
        var finished: TimelinePath?
        if let day, day != pointDay {
            finished = finish()
        }
        day = pointDay
        points.append(point)
        return finished
    }

    mutating func finish() -> TimelinePath? {
        defer { points = []; day = nil }
        guard let first = points.first?.timestamp else { return nil }
        return TimelinePath(start: first, end: points.last?.timestamp, points: points)
    }
}

enum DateParsing {
    // Format-Styles sind Werttypen und threadsicher, anders als ISO8601DateFormatter.
    // Google schreibt Offsets mit Doppelpunkt (+02:00), andere Quellen manchmal ohne.
    private static let styles: [Date.ISO8601FormatStyle] = [true, false].flatMap { fraction in
        [Date.ISO8601FormatStyle.TimeZoneSeparator.colon, .omitted].map { separator in
            Date.ISO8601FormatStyle(timeZoneSeparator: separator, includingFractionalSeconds: fraction)
        }
    }

    static func iso8601(_ text: String) -> Date? {
        for style in styles {
            if let date = try? style.parse(text) { return date }
        }
        return nil
    }
}
