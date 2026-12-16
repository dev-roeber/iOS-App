import Foundation

/// Local append-only recording journal. Only the small cursor is rewritten.
/// Files written before a failed cursor advance are harmless and can be replaced
/// on retry. The committed prefix is never modified.
public enum RecordingJournal {
    private struct Cursor: Codable {
        let version: Int
        let start: Date
        var blocks: Int
        var points: Int
        var waypoints: Int
    }
    private struct Block: Codable {
        let points: Data
        let waypoints: Data
    }
    public struct Snapshot: Sendable {
        public let start: Date
        public let points: [TrackPoint]
        public let waypoints: [TrackPoint]
    }
    private static let blockSize = 256
    private static let maxBlocks = 100_000
    private static let maxPoints = 5_000_000
    private static func cursorURL(_ folder: URL) -> URL { folder.appendingPathComponent("cursor.json") }
    private static func blockURL(_ folder: URL, _ index: Int) -> URL { folder.appendingPathComponent("block-\(index).json") }
    private static func read<T: Decodable>(_ type: T.Type, _ url: URL, limit: Int) throws -> T {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, size > 0, size <= limit else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode(type,from:Data(contentsOf:url))
    }
    private static func write<T: Encodable>(_ value: T, _ url: URL) throws {
        let data = try JSONEncoder().encode(value)
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to:url,options:.atomic)
        #endif
    }
    private static func cursor(_ folder: URL) throws -> Cursor {
        let c = try read(Cursor.self,cursorURL(folder),limit:4096)
        guard c.version == 1, c.start.timeIntervalSinceReferenceDate.isFinite,
              (0...maxBlocks).contains(c.blocks), (0...maxPoints).contains(c.points),
              (0...maxPoints).contains(c.waypoints) else { throw CocoaError(.fileReadCorruptFile) }
        return c
    }
    public static func append(folder: URL, start: Date, points: [TrackPoint], waypoints: [TrackPoint]) throws {
        guard start.timeIntervalSinceReferenceDate.isFinite,
              points.count <= maxPoints, waypoints.count <= maxPoints else { throw CocoaError(.fileWriteOutOfSpace) }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var c = FileManager.default.fileExists(atPath:cursorURL(folder).path)
            ? try cursor(folder) : Cursor(version:1,start:start,blocks:0,points:0,waypoints:0)
        guard c.start == start, c.points <= points.count, c.waypoints <= waypoints.count else { throw CocoaError(.fileWriteUnknown) }
        if !FileManager.default.fileExists(atPath:cursorURL(folder).path) { try write(c,cursorURL(folder)) }
        // The recorder's point/waypoint arrays are append-only for this session.
        while c.points < points.count || c.waypoints < waypoints.count {
            guard c.blocks < maxBlocks else { throw CocoaError(.fileWriteOutOfSpace) }
            let p = min(points.count,c.points+blockSize), w = min(waypoints.count,c.waypoints+blockSize)
            let block = Block(points:PointCodec.encode(Array(points[c.points..<p])),
                              waypoints:PointCodec.encode(Array(waypoints[c.waypoints..<w])))
            try write(block,blockURL(folder,c.blocks))
            c.blocks += 1; c.points = p; c.waypoints = w
            try write(c,cursorURL(folder))
        }
    }
    public static func load(folder: URL) throws -> Snapshot {
        let c = try cursor(folder)
        var points: [TrackPoint] = [], waypoints: [TrackPoint] = []
        points.reserveCapacity(c.points); waypoints.reserveCapacity(c.waypoints)
        for index in 0..<c.blocks {
            try Task.checkCancellation()
            let b = try read(Block.self,blockURL(folder,index),limit:32_768)
            let p = try PointCodec.decode(b.points), w = try PointCodec.decode(b.waypoints)
            guard p.count <= blockSize, w.count <= blockSize,
                  b.points.count == 5 + p.count * 32,b.waypoints.count == 5 + w.count * 32,
                  (p+w).allSatisfy({ $0.isValid && ($0.timestamp?.timeIntervalSinceReferenceDate.isFinite ?? true) }),
                  !p.isEmpty || !w.isEmpty, points.count+p.count <= c.points,
                  waypoints.count+w.count <= c.waypoints else { throw CocoaError(.fileReadCorruptFile) }
            points += p; waypoints += w
        }
        guard points.count == c.points, waypoints.count == c.waypoints else { throw CocoaError(.fileReadCorruptFile) }
        return Snapshot(start:c.start,points:points,waypoints:waypoints)
    }
}
