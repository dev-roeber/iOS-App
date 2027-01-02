import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// Platform-independent track analytics, importer (GPX, GeoJSON, KML, Google Takeout JSON)
// and exporter (GPX, GeoJSON, KML, CSV). Compiled into TrackerCore and unit-tested on Linux.

// MARK: - Analytics

struct TrackPoint: Equatable, Sendable {
    let segment: Int
    let seq: Int
    let time: Date
    let lat: Double
    let lon: Double
    let altitude: Double?

    func follows(_ previous: TrackPoint) -> Bool {
        let dt = time.timeIntervalSince(previous.time)
        return segment == previous.segment && previous.seq < Int.max && seq == previous.seq + 1 &&
            dt >= 0 && dt <= 300
    }

    static func sections(_ points: [TrackPoint]) -> [[TrackPoint]] {
        var result: [[TrackPoint]] = []
        for point in points {
            if let last = result.last?.last, point.follows(last) {
                result[result.count - 1].append(point)
            } else {
                result.append([point])
            }
        }
        return result
    }

    init(segment: Int, seq: Int, time: Date, lat: Double, lon: Double, altitude: Double?) {
        self.segment = segment
        self.seq = seq
        self.time = time
        self.lat = lat
        self.lon = lon
        self.altitude = altitude
    }

    init?(row: [Double?]) {
        guard row.count >= 5,
              let seg = row[0], let seq = row[1], let ms = row[2],
              let lat = row[3], let lon = row[4],
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        guard let segment = Int(exactly: seg), let sequence = Int(exactly: seq), ms.isFinite else { return nil }
        self.segment = segment
        self.seq = sequence
        self.time = Date(timeIntervalSince1970: ms / 1000.0)
        self.lat = lat
        self.lon = lon
        self.altitude = row.count >= 6 ? row[5] : nil
    }
}

struct ElevationSample: Identifiable, Equatable, Sendable {
    let id: Int
    let distanceMetres: Double
    let altitudeMetres: Double
}

struct TrackMetrics: Equatable, Sendable {
    let pointCount: Int
    let distanceMetres: Double
    let durationSeconds: TimeInterval
    let movingSeconds: TimeInterval
    let ascentMetres: Double
    let descentMetres: Double
    let minAltitude: Double?
    let maxAltitude: Double?
    let averageSpeedKmh: Double
    let maxSpeedKmh: Double
    let start: Date?
    let end: Date?
    let elevationProfile: [ElevationSample]
}

enum TrackAnalytics {
    static func haversine(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }

    static func summarize(rows: [[Double?]]) -> TrackMetrics {
        summarize(rows.compactMap(TrackPoint.init))
    }

    static func summarize(_ pts: [TrackPoint]) -> TrackMetrics {
        guard let first = pts.first, let last = pts.last else {
            return TrackMetrics(pointCount: 0, distanceMetres: 0, durationSeconds: 0, movingSeconds: 0,
                                ascentMetres: 0, descentMetres: 0, minAltitude: nil, maxAltitude: nil,
                                averageSpeedKmh: 0, maxSpeedKmh: 0, start: nil, end: nil, elevationProfile: [])
        }
        var totalDist = 0.0
        var moving = 0.0
        var climb = ClimbCounter()
        if let altitude = first.altitude { climb.add(altitude) }
        var maxSpeed = 0.0
        var minAlt: Double? = first.altitude
        var maxAlt: Double? = first.altitude
        var rawProfile: [(Double, Double)] = []
        if let alt = first.altitude { rawProfile.append((0, alt)) }

        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            if let alt = b.altitude {
                minAlt = min(minAlt ?? alt, alt)
                maxAlt = max(maxAlt ?? alt, alt)
            }
            guard b.follows(a) else {
                climb.interrupt()
                if let altitude = b.altitude { climb.add(altitude) }
                continue
            }
            let dt = b.time.timeIntervalSince(a.time)
            let d = haversine(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
            let speedMs = dt > 0 ? d / dt : 0
            guard speedMs <= 1200.0 / 3.6 else { continue }
            totalDist += d
            if speedMs > 0.4 { moving += dt }
            if dt >= 2, speedMs * 3.6 <= 1200 { maxSpeed = max(maxSpeed, speedMs * 3.6) }
            if let altitude = b.altitude { climb.add(altitude) }
            if let alt = b.altitude { rawProfile.append((totalDist, alt)) }
        }

        let profile: [ElevationSample]
        if rawProfile.count <= 160 {
            profile = rawProfile.enumerated().map { ElevationSample(id: $0.offset, distanceMetres: $0.element.0, altitudeMetres: $0.element.1) }
        } else {
            let step = Double(rawProfile.count - 1) / 159.0
            profile = (0..<160).map { idx in
                let sample = rawProfile[min(rawProfile.count - 1, Int((Double(idx) * step).rounded()))]
                return ElevationSample(id: idx, distanceMetres: sample.0, altitudeMetres: sample.1)
            }
        }

        let duration = max(0, last.time.timeIntervalSince(first.time))
        let avgSpeed = moving > 0 ? (totalDist / moving) * 3.6 : (duration > 0 ? (totalDist / duration) * 3.6 : 0)
        return TrackMetrics(
            pointCount: pts.count,
            distanceMetres: totalDist,
            durationSeconds: duration,
            movingSeconds: moving,
            ascentMetres: climb.ascent,
            descentMetres: climb.descent,
            minAltitude: minAlt,
            maxAltitude: maxAlt,
            averageSpeedKmh: avgSpeed,
            maxSpeedKmh: maxSpeed,
            start: first.time,
            end: last.time,
            elevationProfile: profile
        )
    }
}

// MARK: - Exporter

enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case gpx, geojson, kml, csv

    var id: String { rawValue }
    var fileExtension: String { rawValue }
    var displayName: String {
        switch self {
        case .gpx: return "GPX"
        case .geojson: return "GeoJSON"
        case .kml: return "KML"
        case .csv: return "CSV"
        }
    }
}

struct ExportableTrack: Sendable {
    let id: UUID
    let name: String
    let points: [TrackPoint]
}

enum TrackExporter {
    private static let isoLock = NSLock()
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func iso(_ date: Date) -> String {
        isoLock.lock()
        defer { isoLock.unlock() }
        return isoFormatter.string(from: date)
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func export(_ tracks: [ExportableTrack], format: ExportFormat) -> Data {
        switch format {
        case .gpx:
            var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            out += "<gpx version=\"1.1\" creator=\"LH2GPX Tracker\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
            for trk in tracks where !trk.points.isEmpty {
                out += "  <trk><name>\(xmlEscape(trk.name))</name>\n"
                for pts in TrackPoint.sections(trk.points) {
                    out += "    <trkseg>\n"
                    for p in pts {
                        out += "      <trkpt lat=\"\(p.lat)\" lon=\"\(p.lon)\">"
                        if let alt = p.altitude { out += "<ele>\(String(format: "%.1f", alt))</ele>" }
                        out += "<time>\(iso(p.time))</time></trkpt>\n"
                    }
                    out += "    </trkseg>\n"
                }
                out += "  </trk>\n"
            }
            out += "</gpx>\n"
            return Data(out.utf8)

        case .kml:
            var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            out += "<kml xmlns=\"http://www.opengis.net/kml/2.2\"><Document><name>LH2GPX Export</name>\n"
            for trk in tracks where !trk.points.isEmpty {
                for pts in TrackPoint.sections(trk.points) {
                    guard !pts.isEmpty else { continue }
                    let coords = pts.map { p in
                        if let alt = p.altitude { return "\(p.lon),\(p.lat),\(String(format: "%.1f", alt))" }
                        return "\(p.lon),\(p.lat)"
                    }.joined(separator: " ")
                    out += "  <Placemark><name>\(xmlEscape(trk.name))</name>"
                    if pts.count == 1 {
                        out += "<Point><coordinates>\(coords)</coordinates></Point>"
                    } else {
                        out += "<LineString><coordinates>\(coords)</coordinates></LineString>"
                    }
                    out += "</Placemark>\n"
                }
            }
            out += "</Document></kml>\n"
            return Data(out.utf8)

        case .csv:
            var out = "track_id,segment,seq,time,latitude,longitude,altitude_m\n"
            for trk in tracks {
                let tid = trk.id.uuidString.lowercased()
                for p in trk.points {
                    let alt = p.altitude.map { String(format: "%.1f", $0) } ?? ""
                    out += "\(tid),\(p.segment),\(p.seq),\(iso(p.time)),\(p.lat),\(p.lon),\(alt)\n"
                }
            }
            return Data(out.utf8)

        case .geojson:
            var features: [[String: Any]] = []
            for trk in tracks where !trk.points.isEmpty {
                for pts in TrackPoint.sections(trk.points) {
                    guard !pts.isEmpty else { continue }
                    let coords: [[Double]] = pts.map { p in
                        if let alt = p.altitude { return [p.lon, p.lat, alt] }
                        return [p.lon, p.lat]
                    }
                    let times = pts.map { iso($0.time) }
                    let geometry: [String: Any] = pts.count == 1
                        ? ["type": "Point", "coordinates": coords[0]]
                        : ["type": "LineString", "coordinates": coords]
                    features.append([
                        "type": "Feature",
                        "properties": [
                            "id": trk.id.uuidString.lowercased(),
                            "name": trk.name,
                            "segment": pts[0].segment,
                            "coordTimes": times
                        ],
                        "geometry": geometry
                    ])
                }
            }
            let fc: [String: Any] = ["type": "FeatureCollection", "features": features]
            return (try? JSONSerialization.data(withJSONObject: fc, options: [.sortedKeys])) ?? Data("{\"type\":\"FeatureCollection\",\"features\":[]}".utf8)
        }
    }
}

// MARK: - Importer

struct ImportedTrack: Equatable, Sendable {
    let name: String
    let fixes: [SyncFix]
    /// A planned tour without times: nothing that happened, but a way to follow.
    var planned = false
}

enum ImportError: LocalizedError, Equatable {
    case unsupportedFormat
    case emptyFile
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "Dateiformat nicht unterstützt. Unterstützt: GPX, GeoJSON, KML und Google Takeout JSON."
        case .emptyFile: return "In der Datei wurden keine gültigen GPS-Punkte gefunden."
        case .parseFailed(let detail): return "Datei konnte nicht gelesen werden: \(detail)"
        }
    }
}

enum TrackImporter {
    static func parse(data: Data, filename: String) throws -> [ImportedTrack] {
        guard !data.isEmpty else { throw ImportError.emptyFile }
        let ext = (filename as NSString).pathExtension.lowercased()
        let baseName = ((filename as NSString).lastPathComponent as NSString).deletingPathExtension
        let result: [ImportedTrack]
        switch ext {
        case "gpx":
            result = try parseGPX(data: data, fallbackName: baseName)
        case "kml":
            result = try parseKML(data: data, fallbackName: baseName)
        case "geojson":
            result = try parseJSON(data: data, fallbackName: baseName)
        case "json":
            result = try parseJSON(data: data, fallbackName: baseName)
        default:
            // Auto-detect from leading bytes
            let trimmed = String(data: data.prefix(512), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                result = try parseJSON(data: data, fallbackName: baseName)
            } else if trimmed.localizedCaseInsensitiveContains("<gpx") {
                result = try parseGPX(data: data, fallbackName: baseName)
            } else if trimmed.localizedCaseInsensitiveContains("<kml") {
                result = try parseKML(data: data, fallbackName: baseName)
            } else {
                throw ImportError.unsupportedFormat
            }
        }
        let nonEmpty = result.filter { !$0.fixes.isEmpty }
        guard !nonEmpty.isEmpty else { throw ImportError.emptyFile }
        return nonEmpty
    }

    // MARK: GPX

    private final class GPXDelegate: NSObject, XMLParserDelegate {
        var tracks: [ImportedTrack] = []
        private var currentName = ""
        private var currentFixes: [SyncFix] = []
        private var lat: Double?
        private var lon: Double?
        private var ele: Double?
        private var time: Date?
        private var inTrk = false
        private var inPt = false
        private var text = ""
        /// Points without a time; they only count if the whole track has none.
        private var untimed: [SyncFix] = []
        private let fallbackName: String

        init(fallbackName: String) { self.fallbackName = fallbackName }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let tag = elementName.lowercased()
            text = ""
            if tag == "trk" || tag == "rte" {
                if !inTrk { close(fallbackName) }
                inTrk = true
                currentName = ""
            } else if tag == "trkpt" || tag == "rtept" || tag == "wpt" {
                inPt = true
                lat = attributeDict["lat"].flatMap(Double.init)
                lon = attributeDict["lon"].flatMap(Double.init)
                ele = nil
                time = nil
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let tag = elementName.lowercased()
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if inPt {
                if tag == "ele" { ele = Double(trimmed) }
                else if tag == "time" { time = SyncAPI.date(trimmed) }
                else if tag == "trkpt" || tag == "rtept" || tag == "wpt" {
                    if let lat, let lon, (-90...90).contains(lat), (-180...180).contains(lon) {
                        let cleanAlt = ele.flatMap { (-12000...100000).contains($0) ? $0 : nil }
                        if let time { currentFixes.append(SyncFix(lat: lat, lon: lon, time: time, altitude: cleanAlt)) }
                        // Single places of interest are no way.
                        else if tag != "wpt" { untimed.append(SyncFix(lat: lat, lon: lon, time: .distantPast, altitude: cleanAlt)) }
                    }
                    inPt = false
                }
            } else if inTrk && tag == "name" && currentName.isEmpty && !trimmed.isEmpty {
                currentName = trimmed
            } else if tag == "trk" || tag == "rte" {
                close(currentName.isEmpty ? fallbackName : currentName)
                inTrk = false
            }
            text = ""
        }

        private func close(_ name: String) {
            if !currentFixes.isEmpty {
                tracks.append(ImportedTrack(name: name, fixes: currentFixes.sorted { $0.time < $1.time }))
            } else if untimed.count > 1 {
                tracks.append(ImportedTrack(name: name, fixes: untimed, planned: true))
            }
            currentFixes = []
            untimed = []
        }

        func finish() { if !inTrk { close(fallbackName) } }
    }

    private static func parseGPX(data: Data, fallbackName: String) throws -> [ImportedTrack] {
        let delegate = GPXDelegate(fallbackName: fallbackName)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw ImportError.parseFailed(parser.parserError?.localizedDescription ?? "Ungültiges GPX")
        }
        delegate.finish()
        return delegate.tracks
    }

    // MARK: KML

    private final class KMLDelegate: NSObject, XMLParserDelegate {
        var tracks: [ImportedTrack] = []
        private var currentName = ""
        private var inPlacemark = false
        private var inPoint = false
        private var text = ""
        /// gx:Track: times and places in two lists.
        private var times: [Date?] = []
        private var spots: [(lat: Double, lon: Double, altitude: Double?)?] = []
        private var fallbackName: String

        init(fallbackName: String) { self.fallbackName = fallbackName }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let tag = elementName.lowercased()
            text = ""
            if tag == "placemark" {
                inPlacemark = true
                currentName = ""
            } else if tag == "point" {
                inPoint = true
            } else if tag == "gx:track" {
                times = []
                spots = []
            }
        }

        private func spot(_ parts: [Double]) -> (lat: Double, lon: Double, altitude: Double?)? {
            guard parts.count >= 2, (-90...90).contains(parts[1]), (-180...180).contains(parts[0]) else { return nil }
            return (parts[1], parts[0], parts.count >= 3 && (-12000...100000).contains(parts[2]) ? parts[2] : nil)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let tag = elementName.lowercased()
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if inPlacemark && tag == "name" && currentName.isEmpty && !trimmed.isEmpty {
                currentName = trimmed
            } else if tag == "when" {
                times.append(SyncAPI.date(trimmed))
            } else if tag == "gx:coord" {
                spots.append(spot(trimmed.split(whereSeparator: \.isWhitespace).compactMap { Double($0) }))
            } else if tag == "gx:track" {
                let fixes = zip(times, spots).compactMap { time, spot in
                    time.flatMap { time in spot.map { SyncFix(lat: $0.lat, lon: $0.lon, time: time, altitude: $0.altitude) } }
                }
                if !fixes.isEmpty {
                    tracks.append(ImportedTrack(name: currentName.isEmpty ? fallbackName : currentName, fixes: fixes.sorted { $0.time < $1.time }))
                }
            } else if tag == "point" {
                inPoint = false
            } else if tag == "coordinates" && !inPoint {
                let fixes = trimmed.split(whereSeparator: \.isWhitespace).compactMap { token in
                    spot(token.split(separator: ",").compactMap { Double($0) }).map { SyncFix(lat: $0.lat, lon: $0.lon, time: .distantPast, altitude: $0.altitude) }
                }
                if fixes.count > 1 {
                    tracks.append(ImportedTrack(name: currentName.isEmpty ? fallbackName : currentName, fixes: fixes, planned: true))
                }
            } else if tag == "placemark" {
                inPlacemark = false
            }
            text = ""
        }
    }

    private static func parseKML(data: Data, fallbackName: String) throws -> [ImportedTrack] {
        let delegate = KMLDelegate(fallbackName: fallbackName)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw ImportError.parseFailed(parser.parserError?.localizedDescription ?? "Ungültiges KML")
        }
        return delegate.tracks
    }

    // MARK: GeoJSON & Google Takeout JSON

    private static func parseJSON(data: Data, fallbackName: String) throws -> [ImportedTrack] {
        guard let raw = try? JSONSerialization.jsonObject(with: data) else {
            throw ImportError.parseFailed("Ungültiges JSON")
        }
        if let dict = raw as? [String: Any] {
            // 1. GeoJSON FeatureCollection / Feature / Geometry
            if let type = dict["type"] as? String {
                if type == "FeatureCollection", let features = dict["features"] as? [[String: Any]] {
                    return features.compactMap { parseGeoJSONFeature($0, fallbackName: fallbackName) }
                }
                if type == "Feature" {
                    return [parseGeoJSONFeature(dict, fallbackName: fallbackName)].compactMap { $0 }
                }
                if let found = parseGeoJSONGeometry(dict, times: nil, name: fallbackName) { return [found] }
            }
            // 2. Google Takeout Records.json ("locations" with latitudeE7 / longitudeE7)
            if let locations = dict["locations"] as? [[String: Any]] {
                let fixes = parseGoogleLocations(locations)
                if !fixes.isEmpty { return [ImportedTrack(name: fallbackName, fixes: fixes)] }
            }
            // 3. Google Android/iOS Timeline.json ("semanticSegments")
            if let segments = dict["semanticSegments"] as? [[String: Any]] {
                let fixes = parseSemanticSegments(segments)
                if !fixes.isEmpty { return [ImportedTrack(name: fallbackName, fixes: fixes)] }
            }
        } else if let list = raw as? [[String: Any]] {
            // iOS location-history.json root array of segments
            let fixes = parseSemanticSegments(list)
            if !fixes.isEmpty { return [ImportedTrack(name: fallbackName, fixes: fixes)] }
        }
        throw ImportError.emptyFile
    }

    private static func parseGeoJSONFeature(_ feature: [String: Any], fallbackName: String) -> ImportedTrack? {
        guard let geom = feature["geometry"] as? [String: Any] else { return nil }
        let props = feature["properties"] as? [String: Any]
        let name = (props?["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName
        // One list, or one per line of a MultiLineString.
        let given = props?["coordTimes"] ?? props?["times"]
        let times = (given as? [String]) ?? (given as? [[String]])?.flatMap { $0 }
        return parseGeoJSONGeometry(geom, times: times, name: name)
    }

    private static func parseGeoJSONGeometry(_ geom: [String: Any], times: [String]?, name: String) -> ImportedTrack? {
        let places: [[Double]]
        switch geom["type"] as? String {
        case "LineString": places = geom["coordinates"] as? [[Double]] ?? []
        case "MultiLineString": places = (geom["coordinates"] as? [[[Double]]] ?? []).flatMap { $0 }
        case "Point": places = (geom["coordinates"] as? [Double]).map { [$0] } ?? []
        default: return nil
        }
        var timed: [SyncFix] = [], untimed: [SyncFix] = []
        for (index, place) in places.enumerated() where place.count >= 2 && (-90...90).contains(place[1]) && (-180...180).contains(place[0]) {
            let altitude = place.count >= 3 && (-12000...100000).contains(place[2]) ? place[2] : nil
            let time = times.flatMap { index < $0.count ? SyncAPI.date($0[index]) : nil }
            let fix = SyncFix(lat: place[1], lon: place[0], time: time ?? .distantPast, altitude: altitude)
            if time != nil { timed.append(fix) } else { untimed.append(fix) }
        }
        if !timed.isEmpty { return ImportedTrack(name: name, fixes: timed) }
        return untimed.count > 1 ? ImportedTrack(name: name, fixes: untimed, planned: true) : nil
    }

    private static func parseGoogleLocations(_ list: [[String: Any]]) -> [SyncFix] {
        var fixes: [SyncFix] = []
        fixes.reserveCapacity(min(list.count, 50_000))
        for item in list {
            guard let latE7 = item["latitudeE7"] as? Int, let lonE7 = item["longitudeE7"] as? Int else { continue }
            let lat = Double(latE7) / 1e7, lon = Double(lonE7) / 1e7
            guard (-90...90).contains(lat), (-180...180).contains(lon) else { continue }
            let time: Date?
            if let iso = item["timestamp"] as? String {
                time = SyncAPI.date(iso)
            } else if let msStr = item["timestampMs"] as? String, let ms = Double(msStr) {
                time = Date(timeIntervalSince1970: ms / 1000)
            } else {
                time = nil
            }
            guard let ts = time else { continue }
            let alt = (item["altitude"] as? Double) ?? (item["altitude"] as? Int).map(Double.init)
            let cleanAlt = alt.flatMap { (-12000...100000).contains($0) ? $0 : nil }
            fixes.append(SyncFix(lat: lat, lon: lon, time: ts, altitude: cleanAlt))
        }
        return fixes.sorted { $0.time < $1.time }
    }

    private static func parseLatLngString(_ raw: String) -> (Double, Double)? {
        // Supports "geo:53.1,8.2" and "53.1°, 8.2°"
        let cleaned = raw
            .replacingOccurrences(of: "geo:", with: "")
            .replacingOccurrences(of: "°", with: "")
        let parts = cleaned.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return (lat, lon)
    }

    private static func parseSemanticSegments(_ segments: [[String: Any]]) -> [SyncFix] {
        var fixes: [SyncFix] = []
        for seg in segments {
            let startTime = (seg["startTime"] as? String).flatMap(SyncAPI.date)
            if let path = seg["timelinePath"] as? [[String: Any]] {
                for entry in path {
                    guard let pointStr = entry["point"] as? String,
                          let (lat, lon) = parseLatLngString(pointStr) else { continue }
                    let ts: Date?
                    if let t = entry["time"] as? String {
                        ts = SyncAPI.date(t)
                    } else if let minsStr = entry["durationMinutesOffsetFromStartTime"] as? String,
                              let mins = Double(minsStr), let startTime {
                        ts = startTime.addingTimeInterval(mins * 60)
                    } else {
                        ts = startTime
                    }
                    if let ts { fixes.append(SyncFix(lat: lat, lon: lon, time: ts, altitude: nil)) }
                }
            }
        }
        return fixes.sorted { $0.time < $1.time }
    }
}
