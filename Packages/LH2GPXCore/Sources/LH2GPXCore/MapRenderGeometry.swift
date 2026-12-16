import Foundation

/// Rendering only: normalized Web Mercator coordinates. Never used for distance
/// statistics, storage or exports.
public struct MapRenderPoint: Sendable, Equatable {
    public let x, y: Double
    public init(x:Double,y:Double) { self.x = x; self.y = y }
    public init(_ point:TrackPoint) {
        let lat = max(-85.05112878,min(85.05112878,point.latitude))
        x = (point.longitude+180)/360
        y = max(0,min(1,(1-asinh(tan(lat * .pi / 180)) / .pi)/2))
    }
}
public struct MapRenderBounds: Sendable, Equatable {
    public let left, top, right, bottom: Double
    public init(_ points:[MapRenderPoint]) {
        let first = points.first ?? MapRenderPoint(x:0,y:0)
        var l = first.x,r = first.x,t = first.y,b = first.y
        for p in points.dropFirst() { l = min(l,p.x); r = max(r,p.x); t = min(t,p.y); b = max(b,p.y) }
        left = l; right = r; top = t; bottom = b
    }
    public func intersects(_ other:Self) -> Bool {
        right >= other.left && left <= other.right && bottom >= other.top && top <= other.bottom
    }
    public init(left:Double,top:Double,right:Double,bottom:Double) {
        self.left = left; self.top = top; self.right = right; self.bottom = bottom
    }
}
public enum MapRenderProfile {
    public static let levels = [0,3,6,9,12,15,18,21,24]
    public static func zoom(scale:Double,worldWidth:Double) -> Double {
        guard scale.isFinite,worldWidth.isFinite,scale > 0,worldWidth > 0 else { return 0 }
        return max(0,min(24,log2(scale*worldWidth/256)))
    }
    public static func level(for zoom:Double) -> Int {
        let z = zoom.isFinite ? max(0,min(24,zoom)) : 0
        return levels.firstIndex(where:{ Double($0) >= z }) ?? levels.count-1
    }
    /// Width in screen points, not geographic meters.
    public static func lineWidth(zoom:Double,estimated:Bool) -> Double {
        let z = zoom.isFinite ? max(0,min(24,zoom)) : 0
        return estimated ? 0.9+min(1.0,z/20) : 1.15+min(1.7,z/13)
    }
    /// Pins can completely obscure small density clusters at overview scales.
    public static func showVisitMarkers(heatmap:Bool,zoom:Double) -> Bool {
        !heatmap || zoom >= 13
    }
    /// Slightly stronger opacity for isolated paths without saturating dense ones.
    public static func heatOpacity(strength:UInt8) -> UInt8 {
        guard strength > 0 else { return 0 }
        return UInt8((175 + Double(strength)*75/255).rounded())
    }
    /// A restrained casing keeps lines readable over any basemap.
    public static func casingWidth(zoom:Double,estimated:Bool) -> Double {
        lineWidth(zoom:zoom,estimated:estimated) + (estimated ? 0.9 : 1.5)
    }
    public static func heatRadius(zoom:Int) -> Int {
        switch zoom { case ..<6: 5; case ..<10: 4; case ..<15: 3; default: 2 }
    }
    /// A constant count scale across neighboring tiles; no per-tile normalization.
    public static func heatStrength(count:Int) -> UInt8 {
        guard count > 0 else { return 0 }
        return UInt8((1 + 254 * min(1,log2(Double(count))/6)).rounded())
    }
    public static func joins(_ a:TrackPoint,_ b:TrackPoint,estimated:Bool = false) -> Bool {
        guard a.isValid,b.isValid else { return false }
        if estimated { return true }
        if let start = a.timestamp,let end = b.timestamp {
            let dt = end.timeIntervalSince(start)
            guard dt.isFinite, dt > 0, dt <= 300 else { return false }
            let step = TrackStats.distance(a,b)
            if !step.isFinite || step / dt > 1200 / 3.6 { return false }
        }
        return true
    }
}
public struct MapRenderPath: Sendable {
    public let bounds: MapRenderBounds
    private let levels: [[MapRenderPoint]]
    public func points(zoom:Double) -> [MapRenderPoint] { levels[MapRenderProfile.level(for:zoom)] }
    public var originalCount: Int { levels.last?.count ?? 0 }

    private init(_ points:[MapRenderPoint]) {
        bounds = MapRenderBounds(points)
        // Each level is derived from the source points, so error does not accumulate.
        // Finest level always contains the original coordinates.
        levels = MapRenderProfile.levels.map { z in
            z == 24 ? points : Self.simplify(points,tolerance:0.65/(256*pow(2,Double(z))))
        }
    }

    /// Bounded chunks with a shared end point, preserving original track breaks.
    /// Split the date line rather than drawing a connection across the planet.
    public static func build(_ points:[TrackPoint],estimated:Bool = false) throws -> [Self] {
        var result:[Self] = []
        var path:[MapRenderPoint] = []
        var previous:TrackPoint?
        func flush(keepEnd:Bool = false) {
            if path.count >= 2 { result.append(Self(path)) }
            path = keepEnd ? Array(path.suffix(1)) : []
        }
        func append(_ point:MapRenderPoint) {
            path.append(point)
            if path.count >= 256 { flush(keepEnd:true) }
        }
        for (i,sample) in points.enumerated() {
            if i.isMultiple(of:256) { try Task.checkCancellation() }
            guard sample.isValid else { flush(); previous = nil; continue }
            let point = MapRenderPoint(sample)
            if let prior = previous,MapRenderProfile.joins(prior,sample,estimated:estimated) {
                let a = MapRenderPoint(prior)
                let dx = point.x-a.x
                if abs(dx)>0.5 {
                    let boundary = dx>0 ? 0.0 : 1.0
                    let delta = dx>0 ? dx-1 : dx+1
                    if delta != 0 {
                        let t = (boundary-a.x)/delta
                        let y = a.y+t*(point.y-a.y)
                        append(MapRenderPoint(x:boundary,y:y))
                        flush()
                        append(MapRenderPoint(x:1-boundary,y:y))
                    } else { flush() }
                }
            } else { flush() }
            append(point)
            previous = sample
        }
        flush()
        return result
    }

    private static func simplify(_ points:[MapRenderPoint],tolerance:Double) -> [MapRenderPoint] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating:false,count:points.count)
        keep[0] = true; keep[points.count-1] = true
        var stack = [(0,points.count-1)]
        let limit = tolerance*tolerance
        while let (first,last) = stack.popLast() {
            guard last>first+1 else { continue }
            let a = points[first], b = points[last]
            let dx = b.x-a.x,dy = b.y-a.y, length = dx*dx+dy*dy
            var best = limit, index:Int?
            for i in first+1..<last {
                let p = points[i]
                let t = length == 0 ? 0 : max(0,min(1,((p.x-a.x)*dx+(p.y-a.y)*dy)/length))
                let x = p.x-a.x-t*dx,y = p.y-a.y-t*dy,d = x*x+y*y
                if d>best { best = d; index = i }
            }
            if let i = index { keep[i] = true; stack.append((first,i)); stack.append((i,last)) }
        }
        // Preserve tiny closed loops as a visible mark even at overview zoom.
        if points.first == points.last && keep.filter({$0}).count == 2,let first = points.first,
           let far = points.indices.max(by:{ a,b in
               let ax = points[a].x-first.x,ay = points[a].y-first.y
               let bx = points[b].x-first.x,by = points[b].y-first.y
               return ax*ax+ay*ay < bx*bx+by*by
           }) { keep[far] = true }
        return zip(points,keep).compactMap { $1 ? $0 : nil }
    }
}
