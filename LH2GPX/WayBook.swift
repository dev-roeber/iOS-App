import Foundation

// Long tracks, such as an import of many years in one piece (tested on Linux): read quickly,
// cut into ways and remembered on the phone, so that map and statistics need not read them again.

extension TrackPoint {
    /// Reads `[[segment, seq, ms, lat, lon, altitude?], …]` without building objects for every number.
    /// A million points would otherwise need seconds and hundreds of megabytes. nil: an unexpected form.
    static func parse(_ data: Data) -> [TrackPoint]? {
        // strtod needs an end.
        var bytes = [CChar](repeating: 0, count: data.count + 1)
        bytes.withUnsafeMutableBytes { target in _ = data.copyBytes(to: target) }
        return bytes.withUnsafeBufferPointer { text -> [TrackPoint]? in
            guard var at = text.baseAddress else { return nil }
            func skip() { while at.pointee == 32 || at.pointee == 10 || at.pointee == 13 || at.pointee == 9 { at += 1 } }
            func take(_ sign: Character) -> Bool {
                skip()
                guard at.pointee == CChar(sign.asciiValue!) else { return false }
                at += 1
                return true
            }
            guard take("[") else { return nil }
            if take("]") { return [] }
            var points: [TrackPoint] = []
            points.reserveCapacity(data.count / 60)
            var row = [Double?](repeating: nil, count: 6)
            repeat {
                guard take("[") else { return nil }
                var count = 0
                repeat {
                    skip()
                    var value: Double?
                    if at.pointee == 110 { // null
                        guard strncmp(at, "null", 4) == 0 else { return nil }
                        at += 4
                    } else {
                        var end: UnsafeMutablePointer<CChar>?
                        let number = strtod(at, &end)
                        guard let end, UnsafePointer(end) != at else { return nil }
                        at = UnsafePointer(end)
                        value = number
                    }
                    if count < 6 { row[count] = value }
                    count += 1
                } while take(",")
                guard take("]") else { return nil }
                for index in count..<max(count, 6) { row[index] = nil }
                if count >= 5, let point = TrackPoint(row: row) { points.append(point) }
            } while take(",")
            return take("]") ? points : nil
        }
    }
}

extension SyncStore {
    static let longTrack = 20_000

    /// Where a result for a long track is kept. The name changes with the points, so an old result is never used.
    func digestFile(_ track: UUID, _ kind: String) -> URL? {
        let now = state
        guard !now.pendingPrivacyChange, let info = now.tracks[track], info.loaded, info.points >= Self.longTrack,
              let changed = (try? FileManager.default.attributesOfItem(atPath: pointsFile(track).path))?[.modificationDate] as? Date
        else { return nil }
        return root.appendingPathComponent("digests/\(track.uuidString.lowercased())-\(kind)-\(info.points)-\(Int(changed.timeIntervalSince1970)).bin")
    }

    func dropDigests(of track: UUID, _ kind: String = "") {
        let folder = root.appendingPathComponent("digests"), files = FileManager.default
        let start = track.uuidString.lowercased() + "-" + (kind.isEmpty ? "" : kind + "-")
        for old in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasPrefix(start) {
            try? files.removeItem(at: folder.appendingPathComponent(old))
        }
    }

    /// Keeps only the newest result of a kind.
    func keepDigest(_ data: Data, at file: URL, of track: UUID, _ kind: String) {
        dropDigests(of: track, kind)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

/// A piece of a track without a gap and within one day, thinned out for the map.
struct Way: Equatable, Sendable {
    var start: Date
    var metres: Double
    /// lat, lon, lat, lon …; exact to less than a metre.
    var places: [Float]

    static let spacing = 15.0

    /// Cut at midnight as on the website, so that every day has its own way. The step across belongs to the first day.
    private static func daily(_ section: [TrackPoint], _ calendar: Calendar) -> [ArraySlice<TrackPoint>] {
        var parts: [ArraySlice<TrackPoint>] = [], from = 0
        while from < section.count {
            guard let end = calendar.dateInterval(of: .day, for: section[from].time)?.end,
                  let next = section[from...].firstIndex(where: { $0.time >= end }), next > from else { parts.append(section[from...]); break }
            parts.append(section[from...next])
            from = next
        }
        return parts
    }

    static func make(_ points: [TrackPoint], spacing: Double = spacing, calendar: Calendar = .current) -> [Way] {
        TrackPoint.sections(points).flatMap { daily($0, calendar) }.compactMap { section in
            guard let first = section.first, let last = section.last, section.count >= 2 else { return nil }
            var way = Way(start: first.time, metres: 0, places: [Float(first.lat), Float(first.lon)])
            var kept = first
            for (a, b) in zip(section, section.dropFirst()) {
                way.metres += TrackAnalytics.haversine(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
                if TrackAnalytics.haversine(lat1: kept.lat, lon1: kept.lon, lat2: b.lat, lon2: b.lon) >= spacing {
                    way.places += [Float(b.lat), Float(b.lon)]
                    kept = b
                }
            }
            if kept != last { way.places += [Float(last.lat), Float(last.lon)] }
            return way
        }
    }

    static func pack(_ ways: [Way]) -> Data {
        var data = Data()
        func put<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        for way in ways {
            put(way.start.timeIntervalSince1970)
            put(way.metres)
            put(Int64(way.places.count))
            way.places.withUnsafeBytes { data.append(contentsOf: $0) }
        }
        return data
    }

    static func unpack(_ data: Data) -> [Way]? {
        data.withUnsafeBytes { raw in
            var ways: [Way] = [], at = 0
            while at < raw.count {
                guard at + 24 <= raw.count else { return nil }
                let start = raw.loadUnaligned(fromByteOffset: at, as: Double.self)
                let metres = raw.loadUnaligned(fromByteOffset: at + 8, as: Double.self)
                let count = Int(raw.loadUnaligned(fromByteOffset: at + 16, as: Int64.self))
                at += 24
                guard count >= 0, count <= (raw.count - at) / 4 else { return nil }
                let places = (0..<count).map { raw.loadUnaligned(fromByteOffset: at + $0 * 4, as: Float.self) }
                at += count * 4
                ways.append(Way(start: Date(timeIntervalSince1970: start), metres: metres, places: places))
            }
            return ways
        }
    }
}

extension SyncStore {
    /// Ways of a track; of a long one only the first call reads all points.
    func ways(_ track: UUID, spacing: Double = 0) -> [Way] {
        // "ways" without a cut at midnight came from version 2.1.
        guard let file = digestFile(track, "waydays") else { return Way.make(trackPoints(track), spacing: spacing) }
        if let data = try? Data(contentsOf: file), let ways = Way.unpack(data) { return ways }
        let ways = Way.make(trackPoints(track))
        if !ways.isEmpty { dropDigests(of: track, "ways"); keepDigest(Way.pack(ways), at: file, of: track, "waydays") }
        return ways
    }
}

extension SyncTrack {
    /// Longer than a month is no single way but a history, such as an import from Google.
    var isHistory: Bool { first.map { first in last.map { $0.timeIntervalSince(first) > 31 * 86400 } ?? false } ?? false }

    func years(_ calendar: Calendar = .current) -> ClosedRange<Int>? {
        guard let first, let last, first <= last else { return nil }
        return calendar.component(.year, from: first)...calendar.component(.year, from: last)
    }
}
