import Foundation
import Testing
import LH2GPXCore

@Test func mapScaleProfilesAndFullDetail() throws {
    let points = (0..<200).map { i in
        TrackPoint(latitude:53.2+Double(i)*0.00001,longitude:8.2+sin(Double(i)*0.3)*0.0002)
    }
    let path = try #require(MapRenderPath.build(points).first)
    #expect(path.originalCount == points.count)
    #expect(path.points(zoom:0).count < path.points(zoom:15).count)
    #expect(path.points(zoom:24) == points.map(MapRenderPoint.init))
    #expect(path.points(zoom:6).first == path.points(zoom:24).first)
    #expect(path.points(zoom:6).last == path.points(zoom:24).last)
    for z in 0...24 {
        let width = MapRenderProfile.lineWidth(zoom:Double(z),estimated:false)
        #expect(width >= 1 && width < 3)
        #expect(MapRenderProfile.lineWidth(zoom:Double(z),estimated:true) < width)
        #expect(MapRenderProfile.level(for:Double(z)) >= 0)
    }
    #expect(MapRenderProfile.heatRadius(zoom:0) > MapRenderProfile.heatRadius(zoom:20))
    #expect(!MapRenderProfile.showVisitMarkers(heatmap:true,zoom:8))
    #expect(MapRenderProfile.showVisitMarkers(heatmap:true,zoom:13))
    #expect(MapRenderProfile.showVisitMarkers(heatmap:false,zoom:0))
    #expect(MapRenderProfile.heatStrength(count:1) < MapRenderProfile.heatStrength(count:8))
    #expect(MapRenderProfile.heatStrength(count:64) == MapRenderProfile.heatStrength(count:1000))
}

@Test func mapBreaksDateLineAndChunks() throws {
    let t = Date(timeIntervalSince1970:1_700_000_000)
    let a = TrackPoint(latitude:53,longitude:8,timestamp:t)
    let b = TrackPoint(latitude:53.001,longitude:8,timestamp:t.addingTimeInterval(30))
    let c = TrackPoint(latitude:53.01,longitude:8,timestamp:t.addingTimeInterval(3600))
    let d = TrackPoint(latitude:53.011,longitude:8,timestamp:t.addingTimeInterval(3630))
    let paths = try MapRenderPath.build([a,b,c,d])
    #expect(paths.count == 2)
    #expect(paths.map(\.originalCount) == [2,2])
    #expect(try MapRenderPath.build([a,b,TrackPoint(latitude:.nan,longitude:1),c,d]).count == 2)
    #expect(try MapRenderPath.build([b,c],estimated:true).count == 1)
    let dateline = try MapRenderPath.build([TrackPoint(latitude:20,longitude:179.9),TrackPoint(latitude:20,longitude:-179.9)])
    #expect(dateline.count == 2)
    #expect(dateline.allSatisfy { $0.bounds.right-$0.bounds.left < 0.001 })
    let long = (0..<700).map { TrackPoint(latitude:53+Double($0)*0.00001,longitude:8) }
    let chunks = try MapRenderPath.build(long)
    #expect(chunks.count == 3)
    #expect(chunks.allSatisfy { $0.originalCount <= 256 })
    #expect(chunks[0].points(zoom:24).last == chunks[1].points(zoom:24).first)
    #expect(chunks[1].points(zoom:24).last == chunks[2].points(zoom:24).first)
    var end = a
    end.timestamp = t.addingTimeInterval(60)
    let loop = try #require(MapRenderPath.build([a,b,end]).first)
    #expect(loop.points(zoom:0).count == 3)
}

@Test func heatmapAcrossZoomsAndTileEdges() throws {
    let a = TrackPoint(latitude:45,longitude:-0.02)
    let b = TrackPoint(latitude:45,longitude:0.02)
    var index = HeatmapIndex()
    try index.add([a,b],distance:1)
    let center = MapRenderPoint(TrackPoint(latitude:45,longitude:0))
    for z in [0,2,5,8,12,16,20,24] {
        let tiles = 1 << z
        let y = Int(center.y*Double(tiles)),x = Int(center.x*Double(tiles))
        let right = index.raster(x:x,y:y,zoom:z)
        #expect(right.alpha.contains { $0 > 0 })
        #expect(right.intensity.max() == 1)
        if z>0 {
            let left = index.raster(x:x-1,y:y,zoom:z)
            #expect(left.alpha.contains { $0 > 0 })
            #expect((0..<256).contains { row in left.alpha[row*256+255]>0 && right.alpha[row*256]>0 })
        }
    }
    #expect(index.tile(x:1,y:-1,zoom:8).allSatisfy { $0 == 0 })
    var wrapped = HeatmapIndex()
    try wrapped.add([TrackPoint(latitude:20,longitude:179.99),TrackPoint(latitude:20,longitude:-179.99)],distance:1)
    let z = 10,y = Int(MapRenderPoint(TrackPoint(latitude:20,longitude:179.99)).y*1024)
    #expect(wrapped.tile(x:0,y:y,zoom:z) == wrapped.tile(x:1024,y:y,zoom:z))
    #expect(wrapped.tile(x:0,y:y,zoom:z).contains { $0 > 0 })
    #expect(wrapped.tile(x:1023,y:y,zoom:z).contains { $0 > 0 })
}

@Test func longestMapRoutesLocally() throws {
    let question = "Zeige mir die längste Strecke auf der Karte."
    guard case .longest(nil) = AssistantQueryPlan.parse(question,context:.empty) else {
        Issue.record("Global map intent not recognized"); return
    }
    let dates = try #require(LocalQuery.dates("2022",now:.now,calendar:.current))
    let filter = HistoryFilter(interval:dates,weekends:true,activity:.vehicle)
    guard case .longest(let prior) = AssistantQueryPlan.parse(question,context:.period(filter,distance:true)),
          case .destination(let norway) = AssistantQueryPlan.parse("Wo war ich in Norwegen?",context:.empty),
          case .regional(let regional) = AssistantQueryPlan.parse(question,context:.destination(norway)) else {
        Issue.record("Map intent lost prior scope"); return
    }
    #expect(prior == filter)
    #expect(regional.scope.country.code == "NO")
    #expect(regional.output == .longest)
}

@Test func mapContrastAndDeclutterProfiles() {
    #expect(MapRenderProfile.heatOpacity(strength:0) == 0)
    #expect(MapRenderProfile.heatOpacity(strength:1) == 175)
    #expect(MapRenderProfile.heatOpacity(strength:255) == 250)
    for count in 1..<64 {
        #expect(MapRenderProfile.heatOpacity(strength:MapRenderProfile.heatStrength(count:count)) <=
                MapRenderProfile.heatOpacity(strength:MapRenderProfile.heatStrength(count:count+1)))
    }
    for zoom in 0...24 {
        for estimated in [false,true] {
            let inner = MapRenderProfile.lineWidth(zoom:Double(zoom),estimated:estimated)
            let outer = MapRenderProfile.casingWidth(zoom:Double(zoom),estimated:estimated)
            #expect(outer > inner && outer-inner <= 1.51)
        }
    }
    #expect(!MapRenderProfile.showVisitMarkers(heatmap:true,zoom:12.99))
    #expect(MapRenderProfile.showVisitMarkers(heatmap:true,zoom:13))
}
