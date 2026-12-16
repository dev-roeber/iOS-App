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

extension GPXParser {
    public enum StreamRecord: Sendable {
        case track(GPXTrack)
        case waypoint(GPXWaypoint)
    }

    /// Streams segments rather than concatenating separate trkseg elements.
    /// Long segments are split with one shared endpoint to preserve distance.
    public struct StreamDiagnostics: Sendable {
        public let invalidPoints: Int
    }
    @discardableResult
    public static func stream(fileAt url:URL,progress:((Int64,Int64)->Void)? = nil,onRecord:@escaping (StreamRecord)throws->Void) throws -> StreamDiagnostics {
        guard let input = InputStream(url:url) else { throw ParseError.invalidXML("file") }
        let size = Int64((try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)
        let delegate = StreamDelegate(emit:onRecord,readProgress:{
            if size>0,let offset = input.property(forKey:.fileCurrentOffsetKey) as? NSNumber {
                progress?(min(size,max(0,offset.int64Value)),size)
            }
        })
        let parser = XMLParser(stream:input)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        let valid = parser.parse()
        if let error = delegate.failure { throw error }
        try Task.checkCancellation()
        guard valid,delegate.root,delegate.closed else { throw ParseError.invalidXML("invalid GPX") }
        guard delegate.count>0 else { throw ParseError.noTracks }
        if size>0 { progress?(size,size) }
        return StreamDiagnostics(invalidPoints:delegate.invalidPoints)
    }

    private final class StreamDelegate:NSObject,XMLParserDelegate {
        let emit:(StreamRecord)throws->Void
        let readProgress:()->Void
        private var elements = 0
        var failure:Error?
        var root = false
        var closed:Bool { root && stack.isEmpty }
        var count = 0
        var invalidPoints = 0
        private var stack:[String] = []
        private var trackName = ""
        private var waypointName:String?
        private var points:[TrackPoint] = []
        private var point:TrackPoint?
        private var text = ""
        private var chunked = false
        init(emit:@escaping (StreamRecord)throws->Void,readProgress:@escaping ()->Void) {
            self.emit = emit; self.readProgress = readProgress
        }

        func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String] = [:]) {
            do {
                try Task.checkCancellation()
                elements += 1
                if elements.isMultiple(of:1024) { readProgress() }
                let n = name.split(separator:":").last.map(String.init) ?? name
                if stack.isEmpty {
                    guard !root,n == "gpx" else { throw ParseError.invalidXML("root") }
                    root = true
                }
                stack.append(n)
                guard stack.count <= 128 else { throw ParseError.invalidXML("depth") }
                text = ""
                if n == "trk" || n == "rte" { trackName = "" }
                if n == "trkseg" || n == "rte" { points = []; chunked = false }
                if ["trkpt","rtept","wpt"].contains(n) {
                    point = nil
                    if n == "wpt" { waypointName = nil }
                    if let lat = attributes["lat"].flatMap(Double.init),let lon = attributes["lon"].flatMap(Double.init) {
                        let p = TrackPoint(latitude:lat,longitude:lon)
                        if p.isValid { point = p }
                    }
                }
            } catch { failure = error; parser.abortParsing() }
        }
        func parser(_ parser:XMLParser,foundCharacters string:String) {
            guard ["name","ele","time"].contains(stack.last ?? "") else { return }
            if text.utf8.count + string.utf8.count > 16_384 {
                failure = ParseError.invalidXML("text limit"); parser.abortParsing(); return
            }
            text += string
        }
        private func send(_ record:StreamRecord) throws {
            try Task.checkCancellation()
            try emit(record); count += 1
        }
        private func flush(keepEnd:Bool = false) throws {
            if !points.isEmpty && (!chunked || points.count>1) {
                try send(.track(GPXTrack(name:trackName,points:points)))
            }
            points = keepEnd ? Array(points.suffix(1)) : []
            chunked = keepEnd
        }
        func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
            do {
                let actual = name.split(separator:":").last.map(String.init) ?? name
                guard let n = stack.popLast(),n == actual else { throw ParseError.invalidXML("element mismatch") }
                let parent = stack.last ?? ""
                let value = text.trimmingCharacters(in:.whitespacesAndNewlines)
                switch n {
                case "name":
                    if parent == "trk" || parent == "rte" { trackName = value }
                    if parent == "wpt" { waypointName = value }
                case "ele":
                    if ["trkpt","rtept","wpt"].contains(parent),let v = Double(value),v.isFinite { point?.elevation = v }
                case "time":
                    if ["trkpt","rtept","wpt"].contains(parent) { point?.timestamp = DateParsing.iso8601(value) }
                case "trkpt","rtept":
                    if let point {
                        points.append(point)
                        if points.count >= 20_000 { try flush(keepEnd:true) }
                    } else { invalidPoints += 1; try flush() }
                    point = nil
                case "wpt":
                    if let point { try send(.waypoint(GPXWaypoint(name:waypointName,point:point))) }
                    else { invalidPoints += 1 }
                    point = nil
                case "trkseg","rte": try flush()
                default: break
                }
                text = ""
            } catch { failure = error; parser.abortParsing() }
        }
        func parser(_ parser:XMLParser,foundInternalEntityDeclarationWithName name:String,value:String?) {
            failure = ParseError.invalidXML("entity declaration"); parser.abortParsing()
        }
        func parser(_ parser:XMLParser,foundExternalEntityDeclarationWithName name:String,publicID:String?,systemID:String?) {
            failure = ParseError.invalidXML("entity declaration"); parser.abortParsing()
        }
    }
}
