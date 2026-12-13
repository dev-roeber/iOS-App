import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Liest GPX 1.0/1.1: jede `<trk>` (alle Segmente zusammen) und jede `<rte>` wird zu einem `GPXTrack`.
public enum GPXParser {
    public enum ParseError: Error, Equatable {
        case invalidXML(String)
        case noTracks
    }

    public static func parse(_ data: Data) throws -> [GPXTrack] {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw ParseError.invalidXML(parser.parserError?.localizedDescription ?? "unbekannt")
        }
        let tracks = delegate.tracks.filter { !$0.points.isEmpty }
        guard !tracks.isEmpty else { throw ParseError.noTracks }
        return tracks
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var tracks: [GPXTrack] = []
        private var current: GPXTrack?
        private var point: TrackPoint?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            switch localName(name) {
            case "trk", "rte":
                current = GPXTrack(name: "", points: [])
            case "trkpt", "rtept":
                if let lat = attributes["lat"].flatMap(Double.init), let lon = attributes["lon"].flatMap(Double.init) {
                    point = TrackPoint(latitude: lat, longitude: lon)
                }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch localName(name) {
            case "ele":
                point?.elevation = Double(value)
            case "time":
                if point != nil { point?.timestamp = DateParsing.iso8601(value) }
            case "name":
                if point == nil, current?.name.isEmpty == true { current?.name = value }
            case "trkpt", "rtept":
                if let point, point.isValid { current?.points.append(point) }
                point = nil
            case "trk", "rte":
                if let current { tracks.append(current) }
                current = nil
            default:
                break
            }
            text = ""
        }

        private func localName(_ name: String) -> String {
            name.split(separator: ":").last.map(String.init) ?? name
        }
    }
}
