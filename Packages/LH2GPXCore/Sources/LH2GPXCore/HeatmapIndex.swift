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
        var priorSample: TrackPoint?
        for (i, sample) in points.enumerated() {
            if i.isMultiple(of: 2048) { try Task.checkCancellation() }
            guard let p = Point(sample) else { previous = nil; priorSample = nil; continue }
            defer { previous = p; priorSample = sample }
            guard let a = previous,let priorSample,MapRenderProfile.joins(priorSample,sample) else { continue }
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
        guard a.x != b.x || a.y != b.y else { return }
        let edge = Edge(a: a, b: b, track: count)
        // Keep long intercity links from inflating bounds of dense local buckets.
        let long = max(abs(a.x - b.x), abs(a.y - b.y)) > 1 << 18
        let key = long ? -1 : (Int(a.x) >> 18) * 4097 + (Int(a.y) >> 18)
        buckets[key, default: Bucket()].add(edge, index: edges.count)
        bounds.include(a.x, a.y)
        bounds.include(b.x, b.y)
        edges.append(edge)
    }

    public struct Raster: Sendable {
        public let alpha: [UInt8]
        public let intensity: [UInt8]
    }
    public func tile(x:Int,y:Int,zoom:Int) -> [UInt8] { raster(x:x,y:y,zoom:zoom).alpha }

    /// Fixed density scale and padded radial kernel. Count each source track
    /// only once per pixel, including across chunk and world-wrap boundaries.
    public func raster(x:Int,y:Int,zoom:Int) -> Raster {
        let z = min(24,max(0,zoom))
        let tiles = 1 << z
        let radius = MapRenderProfile.heatRadius(zoom:z)
        let padding = radius+2, side = 256+padding*2
        let blank = Raster(alpha:[UInt8](repeating:0,count:65536),intensity:[UInt8](repeating:0,count:65536))
        guard !edges.isEmpty,y>=0,y<tiles else { return blank }
        let wrappedX = ((x % tiles)+tiles)%tiles
        let worldPixels = Double(tiles)*256
        let factor = worldPixels/Double(Self.world)
        let ox = Double(wrappedX)*256-Double(padding), oy = Double(y)*256-Double(padding)
        var shifts = [0.0]
        if wrappedX == 0 { shifts.append(-worldPixels) }
        if wrappedX == tiles-1 { shifts.append(worldPixels) }
        var candidates = [UInt64](repeating:0,count:(edges.count+63)/64)
        var any = false
        for bucket in buckets.values {
            let b = bucket.bounds
            guard b.bottom*worldPixels>=oy,b.top*worldPixels<oy+Double(side),
                  shifts.contains(where:{ b.right*worldPixels+$0>=ox && b.left*worldPixels+$0<ox+Double(side) }) else { continue }
            any = true
            for i in bucket.indices { candidates[i>>6] |= UInt64(1) << (i&63) }
        }
        guard any else { return blank }
        var hits = [UInt16](repeating:0,count:side*side)
        var last = [Int](repeating:-1,count:side*side)
        for (word,bits) in candidates.enumerated() where bits != 0 {
            var pending = bits
            while pending != 0 {
                let edge = edges[word*64+pending.trailingZeroBitCount]
                pending &= pending-1
                let ay = Double(edge.a.y)*factor-oy
                let dx = Double(edge.b.x-edge.a.x)*factor,dy = Double(edge.b.y-edge.a.y)*factor
                for shift in shifts {
                    let ax = Double(edge.a.x)*factor-ox+shift
                    var lo = 0.0,hi = 1.0
                    guard Self.clip(ax,dx,&lo,&hi,side:side),Self.clip(ay,dy,&lo,&hi,side:side) else { continue }
                    let steps = max(1,Int(ceil(max(abs(dx),abs(dy))*(hi-lo))))
                    for i in 0...steps {
                        let t = lo+(hi-lo)*Double(i)/Double(steps)
                        let px = Int(floor(ax+dx*t)),py = Int(floor(ay+dy*t))
                        guard px>=0,px<side,py>=0,py<side else { continue }
                        let j = py*side+px
                        if last[j] != edge.track {
                            last[j] = edge.track
                            hits[j] = min(1024,hits[j]+1)
                        }
                    }
                }
            }
        }
        var alpha = blank.alpha, intensity = blank.intensity
        var kernel:[(Int,Int,Double)] = []
        for dy in -radius...radius {
            for dx in -radius...radius {
                let d = Double(dx*dx+dy*dy)/Double(radius*radius)
                if d<=1 { kernel.append((dx,dy,exp(-2.2*d)*(1-0.65*d))) }
            }
        }
        // Spread the strongest local evidence with a soft edge. A single
        // repeated vertex cannot create artificial high density.
        for i in hits.indices where hits[i]>0 {
            let x = i%side-padding,y = i/side-padding
            let strength = MapRenderProfile.heatStrength(count:Int(hits[i]))
            let base = Double(MapRenderProfile.heatOpacity(strength:strength))
            for (dx,dy,weight) in kernel where (0..<256).contains(x+dx) && (0..<256).contains(y+dy) {
                let j = (y+dy)*256+x+dx
                let opacity = UInt8((base*weight).rounded())
                if opacity>alpha[j] || (opacity==alpha[j] && strength>intensity[j]) {
                    alpha[j] = opacity
                    intensity[j] = strength
                }
            }
        }
        return Raster(alpha:alpha,intensity:intensity)
    }

    private static func clip(_ p:Double,_ d:Double,_ lo:inout Double,_ hi:inout Double,side:Int) -> Bool {
        if d == 0 { return p>=0 && p<Double(side) }
        let a = -p/d,b = (Double(side)-p)/d
        lo = max(lo,min(a,b)); hi = min(hi,max(a,b))
        return lo<=hi
    }
}
