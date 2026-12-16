import Foundation

/// Erzeugt GPX 1.1. Ein `GPXTrack` wird zu einem `<trk>` mit einem `<trkseg>`.
public struct GPXTrack: Sendable {
    public var name: String
    public var points: [TrackPoint]

    public init(name: String, points: [TrackPoint]) {
        self.name = name
        self.points = points
    }
}

/// Ein Wegpunkt (`<wpt>`), z. B. ein Aufenthalt.
public struct GPXWaypoint: Sendable {
    public var name: String?
    public var point: TrackPoint

    public init(name: String?, point: TrackPoint) {
        self.name = name
        self.point = point
    }
}

public enum GPXWriter {
    public static func write(_ tracks: [GPXTrack], waypoints: [GPXWaypoint] = [], creator: String = "LH2GPX") -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="\(escape(creator))" xmlns="http://www.topografix.com/GPX/1/1">

        """
        for waypoint in waypoints where waypoint.point.isValid {
            xml += "  <wpt lat=\"\(format(waypoint.point.latitude))\" lon=\"\(format(waypoint.point.longitude))\">"
            if let time = waypoint.point.timestamp, time.timeIntervalSinceReferenceDate.isFinite { xml += "<time>\(iso.string(from: time))</time>" }
            if let name = waypoint.name { xml += "<name>\(escape(name))</name>" }
            xml += "</wpt>\n"
        }
        for track in tracks {
            xml += "  <trk>\n    <name>\(escape(track.name))</name>\n    <trkseg>\n"
            for point in track.points where point.isValid {
                xml += "      <trkpt lat=\"\(format(point.latitude))\" lon=\"\(format(point.longitude))\">"
                if let elevation = point.elevation, elevation.isFinite {
                    xml += "<ele>\(String(format: "%.1f", elevation))</ele>"
                }
                if let time = point.timestamp, time.timeIntervalSinceReferenceDate.isFinite {
                    xml += "<time>\(iso.string(from: time))</time>"
                }
                xml += "</trkpt>\n"
            }
            xml += "    </trkseg>\n  </trk>\n"
        }
        xml += "</gpx>\n"
        return xml
    }

    public struct Stream {
        private let handle: FileHandle
        private var closed = false
        private var buffer = Data()
        public init(handle: FileHandle) throws {
            self.handle = handle
            let header = GPXWriter.write([])
            try handle.write(contentsOf: Data(header.dropLast("</gpx>\n".count).utf8))
        }
        public mutating func append(tracks: [GPXTrack] = [], waypoints: [GPXWaypoint] = []) throws {
            try Task.checkCancellation()
            guard !closed else { throw CocoaError(.fileWriteUnknown) }
            let xml = GPXWriter.write(tracks, waypoints: waypoints)
            guard let start = xml.range(of: "<gpx "), let end = xml.range(of: ">\n", range: start.upperBound..<xml.endIndex) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let fragment = Data(xml[end.upperBound..<xml.index(xml.endIndex, offsetBy:-7)].utf8)
            buffer.append(fragment)
            if buffer.count >= 65536 { try flush() }
        }
        private mutating func flush() throws {
            if !buffer.isEmpty { try handle.write(contentsOf:buffer); buffer.removeAll(keepingCapacity:true) }
        }
        public mutating func finish() throws {
            try Task.checkCancellation()
            guard !closed else { return }
            try flush()
            try handle.write(contentsOf: Data("</gpx>\n".utf8))
            try handle.synchronize()
            closed = true
        }
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.7f", value)
    }

    static func escape(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0.value == 9 || $0.value == 10 || $0.value == 13 ||
            (0x20...0xD7FF).contains($0.value) || (0xE000...0xFFFD).contains($0.value) ||
            (0x10000...0x10FFFF).contains($0.value)
        })).replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
