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
        case iPhoneExport, semanticSegments, records, timelineObjects
    }

    public enum ParseError: Error, Equatable {
        case unknownFormat
        case ambiguousFormat
    }

    /// Liest die Datei gemappt und ruft `onRecord` für jeden Eintrag auf.
    public struct ScanProgress: Sendable {
        public let bytesRead:Int
        public let totalBytes:Int
        public let entries:Int
        public let skipped:Int
        public let metadata:Int
        public let partial:Int
    }

    @discardableResult
    public static func parse(fileAt url: URL, calendar: Calendar = .current, progress: ((ScanProgress)->Void)? = nil, onRecord: (TimelineRecord) throws -> Void) throws -> Format {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        return try parse(data, calendar: calendar, progress:progress, onRecord: onRecord)
    }

    @discardableResult
    public static func parse(_ data: Data, calendar: Calendar = .current, progress: ((ScanProgress)->Void)? = nil, onRecord: (TimelineRecord) throws -> Void) throws -> Format {
        try data.withUnsafeBytes { raw in
            let scanner = JSONElementScanner(raw)
            let decoder = JSONDecoder()
            let start = scanner.skipWhitespace(0)
            var entries = 0, skipped = 0, metadata = 0, partial = 0
            func report(_ end:Int,valid:Bool,metadataOnly:Bool = false,partiallyInvalid:Bool = false) {
                entries += 1
                if !valid { skipped += 1 }
                if metadataOnly { metadata += 1 }
                if partiallyInvalid { partial += 1 }
                progress?(ScanProgress(bytesRead:end,totalBytes:raw.count,entries:entries,skipped:skipped,metadata:metadata,partial:partial))
            }
            func segment(_ range:Range<Int>) throws {
                let bytes = scanner.data(range)
                let entry = try decoder.decode(SegmentEntry.self,from:bytes)
                let records = entry.records()
                var metadataOnly = false
                if records.isEmpty, let object = try? JSONSerialization.jsonObject(with:bytes) as? [String:Any] {
                    metadataOnly = object["timelineMemory"] != nil &&
                        Set(object.keys).isSubset(of:["startTime","endTime","timelineMemory"])
                }
                var partial = false
                if !records.isEmpty {
                    if let path = entry.timelinePath {
                        let decoded = records.compactMap { record -> TimelinePath? in
                            if case .path(let value) = record { return value }; return nil
                        }.first
                        partial = decoded?.points.count != path.count
                    }
                    if entry.visit != nil && !records.contains(where:{ if case .visit = $0 { return true }; return false }) { partial = true }
                    if entry.activity != nil && !records.contains(where:{ if case .activity = $0 { return true }; return false }) { partial = true }
                }
                try records.forEach(onRecord)
                report(range.upperBound,valid:!records.isEmpty,metadataOnly:metadataOnly,partiallyInvalid:partial)
            }

            switch scanner.byte(at: start) {
            case UInt8(ascii: "["):
                let end = try scanner.forEachElement(ofArrayAt:start,segment)
                try scanner.requireEnd(end)
                return .iPhoneExport

            case UInt8(ascii: "{"):
                var format: Format?
                var recordsCollector = RecordsCollector(calendar: calendar)
                let end = try scanner.forEachMember(ofObjectAt: start) { key, valueStart in
                    guard scanner.byte(at: valueStart) == UInt8(ascii: "[") else { return }
                    switch key {
                    case "semanticSegments":
                        guard format == nil else { throw ParseError.ambiguousFormat }
                        format = .semanticSegments
                        try scanner.forEachElement(ofArrayAt:valueStart,segment)
                    case "timelineObjects":
                        guard format == nil else { throw ParseError.ambiguousFormat }
                        format = .timelineObjects
                        try scanner.forEachElement(ofArrayAt:valueStart) { range in
                            let entry = try decoder.decode(LegacyTimelineObject.self,from:scanner.data(range))
                            let values = entry.records()
                            try values.forEach(onRecord)
                            report(range.upperBound,valid:!values.isEmpty)
                        }
                    case "locations":
                        guard format == nil else { throw ParseError.ambiguousFormat }
                        format = .records
                        try scanner.forEachElement(ofArrayAt: valueStart) { range in
                            let location = try decoder.decode(RecordsLocation.self, from: scanner.data(range))
                            if let path = recordsCollector.add(location) { try onRecord(.path(path)) }
                            report(range.upperBound,valid:location.point != nil)
                        }
                        if let path = recordsCollector.finish() { try onRecord(.path(path)) }
                    default:
                        break
                    }
                }
                try scanner.requireEnd(end)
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
                distanceMeters: activity.distanceMeters?.value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            )))
        }

        if let path = timelinePath {
            let points: [TrackPoint] = path.compactMap { item in
                guard var point = GoogleTimelineParser.coordinate(from: item.point) else { return nil }
                if let time = GoogleTimelineParser.date(from: item.time) {
                    point.timestamp = time
                } else if let minutes = item.durationMinutesOffsetFromStartTime?.value, minutes.isFinite, abs(minutes)<5_256_000 {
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

/// Older monthly Takeout semantic history. Only source-supported visits
/// and activity endpoints are imported; inferred waypoint paths are not
/// presented as recorded GPS.
struct LegacyTimelineObject:Decodable {
    struct Location:Decodable {
        let latitudeE7:Int?,longitudeE7:Int?
        let placeId:String?
        var point:TrackPoint? {
            guard let latitudeE7,let longitudeE7 else { return nil }
            let p = TrackPoint(latitude:Double(latitudeE7)/1e7,longitude:Double(longitudeE7)/1e7)
            return p.isValid ? p : nil
        }
    }
    struct Duration:Decodable {
        let startTimestamp:String?,endTimestamp:String?
        let startTimestampMs:String?,endTimestampMs:String?
        private func date(_ iso:String?,_ ms:String?) -> Date? {
            if let d = GoogleTimelineParser.date(from:iso) { return d }
            guard let value = ms.flatMap(Double.init),value.isFinite,abs(value)<32_503_680_000_000 else { return nil }
            return Date(timeIntervalSince1970:value/1000)
        }
        var start:Date? { date(startTimestamp,startTimestampMs) }
        var end:Date? { date(endTimestamp,endTimestampMs) }
    }
    struct Visit:Decodable { let location:Location?; let duration:Duration? }
    struct Activity:Decodable {
        let startLocation:Location?,endLocation:Location?
        let duration:Duration?
        let activityType:String?
        let distance:FlexibleDouble?
    }
    let placeVisit:Visit?
    let activitySegment:Activity?
    func records() -> [TimelineRecord] {
        var result:[TimelineRecord] = []
        if let v = placeVisit,let start = v.duration?.start,let p = v.location?.point {
            result.append(.visit(TimelineVisit(start:start,end:v.duration?.end,latitude:p.latitude,longitude:p.longitude,semanticType:nil,placeID:v.location?.placeId)))
        }
        if let a = activitySegment,let start = a.duration?.start,var from = a.startLocation?.point,var to = a.endLocation?.point {
            from.timestamp = start; to.timestamp = a.duration?.end
            result.append(.activity(TimelineActivity(start:start,end:a.duration?.end,from:from,to:to,type:a.activityType,
                distanceMeters:a.distance?.value.flatMap { $0.isFinite && $0>=0 ? $0 : nil })))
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
        if date == nil, let ms = timestampMs.flatMap(Double.init),ms.isFinite,abs(ms)<32_503_680_000_000 {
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
        } else if points.count >= 20_000,let last = points.last {
            finished = finish()
            points = [last]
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
