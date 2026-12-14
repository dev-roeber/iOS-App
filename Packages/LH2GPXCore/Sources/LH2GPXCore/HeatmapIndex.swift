import Foundation

/// Web Mercator world in 2^30 units. Index segments once, never join tracks.
/// Buckets contain nearby edges and their exact bounds, including crossings.
public struct HeatmapIndex: Sendable {
    private static let world = 1 << 30
    private struct Point: Sendable {
        let x, y: Int32
        init?(_ point: TrackPoint) {
            guard point.isValid else { return nil }
            let lat = max(-85.05112878, min(85.05112878, point.latitude))
            let half = Double(world) / 2
            x = Int32(((point.longitude / 180 + 1) * half).rounded())
            y = Int32(((1 - asinh(tan(lat * .pi / 180)) / .pi) * half).rounded())
        }
        init(x: Int32, y: Int32) { self.x = x; self.y = y }
    }
    private struct Edge: Sendable {
        let a, b: Point
        let track: Int
    }
    public struct Bounds: Sendable {
        public private(set) var left = 1.0, top = 1.0, right = 0.0, bottom = 0.0
        fileprivate mutating func include(_ x: Int32, _ y: Int32) {
            let nx = Double(x) / Double(world), ny = Double(y) / Double(world)
            left = min(left, nx)
            right = max(right, nx)
            top = min(top, ny)
            bottom = max(bottom, ny)
        }
    }
    private struct Bucket: Sendable {
        var bounds = Bounds()
        var indices: [Int] = []
        mutating func add(_ edge: Edge, index: Int) {
            bounds.include(edge.a.x, edge.a.y)
            bounds.include(edge.b.x, edge.b.y)
            indices.append(index)
        }
    }
    private var buckets: [Int: Bucket] = [:]
    public private(set) var bounds = Bounds()
    public private(set) var count = 0
    public private(set) var meters = 0.0
    private var edges: [Edge] = []
    public var edgeCount: Int { edges.count }
    public init() {}

    public mutating func add(_ points: [TrackPoint], distance: Double) throws {
        let before = edgeCount
        var previous: Point?
        for (i, sample) in points.enumerated() {
            if i.isMultiple(of: 2048) { try Task.checkCancellation() }
            guard let p = Point(sample) else { previous = nil; continue }
            defer { previous = p }
            guard let a = previous else { continue }
            let dx = Int(p.x) - Int(a.x)
            if abs(dx) > Self.world / 2 {
                let boundary = dx > 0 ? 0 : Self.world
                let delta = dx > 0 ? dx - Self.world : dx + Self.world
                guard delta != 0 else { continue }
                let t = Double(boundary - Int(a.x)) / Double(delta)
                let y = Int32(Double(a.y) + t * Double(p.y - a.y))
                append(a, Point(x: Int32(boundary), y: y))
                append(Point(x: Int32(Self.world - boundary), y: y), p)
            } else {
                append(a, p)
            }
        }
        if edgeCount > before {
            count += 1
            if distance.isFinite && distance >= 0 { meters += distance }
        }
    }

    private mutating func append(_ a: Point, _ b: Point) {
        let edge = Edge(a: a, b: b, track: count)
        // Keep long intercity links from inflating bounds of dense local buckets.
        let long = max(abs(a.x - b.x), abs(a.y - b.y)) > 1 << 18
        let key = long ? -1 : (Int(a.x) >> 18) * 4097 + (Int(a.y) >> 18)
        buckets[key, default: Bucket()].add(edge, index: edges.count)
        bounds.include(a.x, a.y)
        bounds.include(b.x, b.y)
        edges.append(edge)
    }

    /// One intensity per pixel, bounded work even for a world-spanning segment.
    /// Two extra pixels around each tile preserve strokes across tile boundaries.
    public func tile(x: Int, y: Int, zoom: Int) -> [UInt8] {
        let side = 260
        var hits = [UInt8](repeating: 0, count: side * side)
        var last = [Int](repeating: -1, count: side * side)
        let scale = Double(1 << min(24, max(0, zoom)))
        let factor = scale * 256 / Double(Self.world)
        let ox = Double(x) * 256 - 2, oy = Double(y) * 256 - 2
        // Preserve track order across buckets so a pixel counts each route only once.
        var candidates = [UInt64](repeating: 0, count: (edges.count + 63) / 64)
        for bucket in buckets.values {
            let b = bucket.bounds
            guard b.right * scale * 256 >= ox, b.left * scale * 256 < ox + 260,
                  b.bottom * scale * 256 >= oy, b.top * scale * 256 < oy + 260 else { continue }
            for i in bucket.indices { candidates[i >> 6] |= UInt64(1) << (i & 63) }
        }
        for (word, bits) in candidates.enumerated() where bits != 0 {
            var pending = bits
            while pending != 0 {
                let edge = edges[word * 64 + pending.trailingZeroBitCount]
                pending &= pending - 1
                let ax = Double(edge.a.x) * factor - ox, ay = Double(edge.a.y) * factor - oy
                let dx = Double(edge.b.x - edge.a.x) * factor, dy = Double(edge.b.y - edge.a.y) * factor
                var lo = 0.0, hi = 1.0
                guard Self.clip(ax, dx, &lo, &hi), Self.clip(ay, dy, &lo, &hi) else { continue }
                let steps = max(1, Int(ceil(max(abs(dx), abs(dy)) * (hi - lo))))
                for i in 0...steps {
                    let t = lo + (hi - lo) * Double(i) / Double(steps)
                    let px = Int(floor(ax + dx*t)), py = Int(floor(ay + dy*t))
                    guard px >= 0, px < side, py >= 0, py < side else { continue }
                    let index = py * side + px
                    if last[index] != edge.track {
                        last[index] = edge.track
                        hits[index] = min(12, hits[index] + 1)
                    }
                }
            }
        }
        var alpha = [UInt8](repeating: 0, count: 256 * 256)
        for i in hits.indices where hits[i] != 0 {
            let x = i % side - 2, y = i / side - 2
            let strength = min(250, 85 + (Int(hits[i]) - 1) * 33)
            for dy in -1...1 where (0..<256).contains(y + dy) {
                for dx in -1...1 where (0..<256).contains(x + dx) {
                    let j = (y + dy) * 256 + x + dx
                    alpha[j] = max(alpha[j], UInt8(dx*dy == 0 ? strength : strength/2))
                }
            }
        }
        return alpha
    }

    private static func clip(_ p: Double, _ d: Double, _ lo: inout Double, _ hi: inout Double) -> Bool {
        if d == 0 { return p >= 0 && p < 260 }
        let a = -p/d, b = (260-p)/d
        lo = max(lo, min(a,b))
        hi = min(hi, max(a,b))
        return lo <= hi
    }
}
