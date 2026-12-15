import Foundation
import LH2GPXCore
import MapKit
import UIKit

/// Immutable render-only geometry. MapKit can request concurrent tile draws.
nonisolated final class AdaptiveTrackOverlay: NSObject, MKOverlay, @unchecked Sendable {
    let paths:[MapRenderPath]
    let estimated:Bool
    let boundingMapRect:MKMapRect
    var coordinate:CLLocationCoordinate2D {
        MKMapPoint(x:boundingMapRect.midX,y:boundingMapRect.midY).coordinate
    }
    init(paths:[MapRenderPath],estimated:Bool) {
        self.paths = paths
        self.estimated = estimated
        let world = MKMapRect.world.size.width
        var rect = MKMapRect.null
        for path in paths {
            let b = path.bounds
            rect = rect.union(MKMapRect(x:b.left*world,y:b.top*world,width:max(1,(b.right-b.left)*world),height:max(1,(b.bottom-b.top)*world)))
        }
        boundingMapRect = rect.isNull ? rect : rect.insetBy(dx:-1,dy:-1)
        super.init()
    }
}

nonisolated final class AdaptiveTrackRenderer: MKOverlayRenderer, @unchecked Sendable {
    private let geometry:AdaptiveTrackOverlay
    private let ink:CGColor
    init(geometry:AdaptiveTrackOverlay,ink:CGColor) {
        self.geometry = geometry
        self.ink = ink
        super.init(overlay:geometry)
    }

    override func draw(_ mapRect:MKMapRect,zoomScale:MKZoomScale,in context:CGContext) {
        guard zoomScale>0 else { return }
        let world = MKMapRect.world.size.width
        let zoom = MapRenderProfile.zoom(scale:Double(zoomScale),worldWidth:world)
        let width = MapRenderProfile.lineWidth(zoom:zoom,estimated:geometry.estimated)
        let pad = (width+2)/Double(zoomScale)
        let visible = MapRenderBounds(left:(mapRect.minX-pad)/world,top:(mapRect.minY-pad)/world,
                                      right:(mapRect.maxX+pad)/world,bottom:(mapRect.maxY+pad)/world)
        let path = CGMutablePath()
        for segment in geometry.paths where segment.bounds.intersects(visible) {
            let points = segment.points(zoom:zoom)
            guard let first = points.first else { continue }
            path.move(to:point(for:MKMapPoint(x:first.x*world,y:first.y*world)))
            for p in points.dropFirst() { path.addLine(to:point(for:MKMapPoint(x:p.x*world,y:p.y*world))) }
        }
        guard !path.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(ink)
        context.setLineWidth(CGFloat(width)/zoomScale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if geometry.estimated {
            context.setLineDash(phase:0,lengths:[4/zoomScale,5/zoomScale])
        }
        // One stroke operation for each source type: overlapping routes do
        // not become a solid opaque mass by repeatedly compositing alpha.
        context.addPath(path)
        context.strokePath()
    }
}
