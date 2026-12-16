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
    private static func header(_ creator: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="\(escape(creator))" xmlns="http://www.topografix.com/GPX/1/1">

        """
    }
    private static let footer = "</gpx>\n"
    private static func formatter() -> ISO8601DateFormatter {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        return iso
    }
    private static func waypointXML(_ waypoint: GPXWaypoint, iso: ISO8601DateFormatter) -> String {
        guard waypoint.point.isValid else { return "" }
        var xml = "  <wpt lat=\"\(format(waypoint.point.latitude))\" lon=\"\(format(waypoint.point.longitude))\">"
        if let time = waypoint.point.timestamp, time.timeIntervalSinceReferenceDate.isFinite {
            xml += "<time>\(iso.string(from: time))</time>"
        }
        if let name = waypoint.name { xml += "<name>\(escape(name))</name>" }
        return xml + "</wpt>\n"
    }
    private static func pointXML(_ point: TrackPoint, iso: ISO8601DateFormatter) -> String {
        var xml = "      <trkpt lat=\"\(format(point.latitude))\" lon=\"\(format(point.longitude))\">"
        if let elevation = point.elevation, elevation.isFinite {
            xml += "<ele>\(String(format: "%.1f", elevation))</ele>"
        }
        if let time = point.timestamp, time.timeIntervalSinceReferenceDate.isFinite {
            xml += "<time>\(iso.string(from: time))</time>"
        }
        return xml + "</trkpt>\n"
    }
    private static func renderTrack(_ track: GPXTrack, iso: ISO8601DateFormatter,
                                    checkpoint: () throws -> Void, emit: (String) throws -> Void) rethrows {
        try emit("  <trk>\n    <name>\(escape(track.name))</name>\n")
        var open = false
        for (index, point) in track.points.enumerated() {
            if index.isMultiple(of: 512) { try checkpoint() }
            guard point.isValid else {
                if open { try emit("    </trkseg>\n"); open = false }
                continue
            }
            if !open { try emit("    <trkseg>\n"); open = true }
            try emit(pointXML(point, iso: iso))
        }
        if open { try emit("    </trkseg>\n") }
        try emit("  </trk>\n")
    }

    public static func write(_ tracks: [GPXTrack], waypoints: [GPXWaypoint] = [], creator: String = "LH2GPX") -> String {
        let iso = formatter()
        var xml = header(creator)
        for waypoint in waypoints { xml += waypointXML(waypoint, iso: iso) }
        for track in tracks { renderTrack(track, iso: iso, checkpoint: {}) { xml += $0 } }
        return xml + footer
    }

    /// Keep a bounded XML buffer even when a single source track is huge.
    /// GPX 1.1 requires waypoints before tracks. Reject order violations.
    public struct Stream {
        private let handle: FileHandle
        private let iso = GPXWriter.formatter()
        private var closed = false
        private var startedTracks = false
        private var buffer = Data()
        public init(handle: FileHandle) throws {
            self.handle = handle
            try handle.write(contentsOf: Data(GPXWriter.header("LH2GPX").utf8))
        }
        public mutating func append(tracks: [GPXTrack] = [], waypoints: [GPXWaypoint] = []) throws {
            try Task.checkCancellation()
            guard !closed, !startedTracks || waypoints.isEmpty else { throw CocoaError(.fileWriteUnknown) }
            for waypoint in waypoints {
                try Task.checkCancellation()
                try emit(GPXWriter.waypointXML(waypoint, iso: iso))
            }
            if !tracks.isEmpty { startedTracks = true }
            let formatter = iso
            for track in tracks {
                try GPXWriter.renderTrack(track, iso: formatter, checkpoint: { try Task.checkCancellation() }) {
                    try emit($0)
                }
            }
        }
        private mutating func emit(_ fragment: String) throws {
            buffer.append(contentsOf: fragment.utf8)
            if buffer.count >= 65536 { try flush() }
        }
        private mutating func flush() throws {
            if !buffer.isEmpty { try handle.write(contentsOf:buffer); buffer.removeAll(keepingCapacity:true) }
        }
        public mutating func finish() throws {
            try Task.checkCancellation()
            guard !closed else { return }
            try flush()
            try handle.write(contentsOf: Data(GPXWriter.footer.utf8))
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
