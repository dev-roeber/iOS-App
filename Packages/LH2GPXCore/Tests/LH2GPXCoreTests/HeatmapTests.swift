import Foundation
import Testing
import LH2GPXCore

@Test func heatmapDensityAndGaps() throws {
    let a = TrackPoint(latitude: 45, longitude: -10)
    let b = TrackPoint(latitude: 45, longitude: 10)
    var index = HeatmapIndex()
    try index.add([a, a, a, b], distance: 45)
    let single = index.tile(x: 0, y: 0, zoom: 0)
    #expect(single.max() == 175)
    #expect(index.raster(x:0,y:0,zoom:0).intensity.max() == 1)
    try index.add([b, a], distance: 40)
    #expect(index.tile(x: 0, y: 0, zoom: 0).max() == 188)
    #expect(index.raster(x:0,y:0,zoom:0).intensity.max() == MapRenderProfile.heatStrength(count:2))
    #expect(index.count == 2 && index.meters == 85)
    #expect(index.tile(x: 0, y: 0, zoom: 2).allSatisfy { $0 == 0 })
    for x in [1,2] {
        #expect(index.tile(x: x, y: 1, zoom: 2).contains { $0 > 0 })
    }
    try index.add([a, TrackPoint(latitude: .nan, longitude: 1), b], distance: 10)
    #expect(index.count == 2)
}

@Test func heatmapDateLine() throws {
    var index = HeatmapIndex()
    try index.add([TrackPoint(latitude: 20, longitude: 179), TrackPoint(latitude: 20, longitude: -179)], distance: 1)
    let tile = index.tile(x: 0, y: 0, zoom: 0)
    #expect(tile.contains { $0 > 0 })
    #expect(tile.indices.allSatisfy { tile[$0] == 0 || abs($0 % 256 - 128) > 118 })
}

@Test func denseHeatmap() throws {
    var index = HeatmapIndex()
    let path = (0..<25).map { TrackPoint(latitude: 50 + Double($0)*0.00001, longitude: 10) }
    for _ in 0..<20000 { try index.add(path, distance: 3) }
    #expect(index.edgeCount == 480000)
    #expect(index.tile(x: 0, y: 0, zoom: 0).max() == 250)
    #expect(index.tile(x: 0, y: 0, zoom: 18).allSatisfy { $0 == 0 })
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["LH2GPX_TEST_ARCHIVE"] != nil))
func privateHeatmap() throws {
    let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LH2GPX_TEST_ARCHIVE"]!)
    var index = HeatmapIndex()
    _ = try TimelineArchive.withJSON(at: url) { file in
        try GoogleTimelineParser.parse(fileAt: file) { record in
            if case .path(let path) = record {
                try index.add(path.points, distance: TrackStats.totalDistance(path.points))
            }
        }
    }
    #expect(index.count > 0)
    let start = ContinuousClock.now
    let visible = index.tile(x: 0, y: 0, zoom: 0)
    print("Heatmap: tracks", index.count, "edges", index.edgeCount, "world", start.duration(to: .now))
    #expect(visible.contains { $0 > 0 })
}
