import Testing
@testable import LH2GPXCore

struct ContourTests {
    @Test func decodesTerrarium() {
        // R=128, G=0, B=0 → 128·256 − 32768 = 0 m; R=128, G=100, B=128 → 100,5 m
        let rgba: [UInt8] = [128, 0, 0, 255, 128, 100, 128, 255]
        let grid = ElevationGrid.terrarium(rgba: rgba, width: 2, height: 1, bytesPerRow: 8)
        #expect(grid.values == [0, 100.5])
    }

    @Test func slopeGivesStraightLine() {
        // Höhe steigt nach rechts: 0, 10, 20 – Linie bei 15 m liegt zwischen Spalte 1 und 2.
        let grid = ElevationGrid(width: 3, height: 2, values: [0, 10, 20, 0, 10, 20])
        let segments = ContourBuilder.segments(in: grid, interval: 15)
        #expect(segments.count == 1)
        let s = segments[0]
        #expect(s.level == 15)
        #expect(s.x1 == 1.5 && s.x2 == 1.5)
        #expect(Set([s.y1, s.y2]) == [0, 1])
    }

    @Test func hillGivesClosedRing() {
        var values = [Float](repeating: 0, count: 25)
        values[12] = 100 // Gipfel in der Mitte eines 5×5-Rasters
        let segments = ContourBuilder.segments(in: ElevationGrid(width: 5, height: 5, values: values), interval: 50)
        #expect(segments.count == 4) // eine Raute um den Gipfel
        #expect(segments.allSatisfy { $0.level == 50 })
    }

    @Test func flatOrSeaGivesNothing() {
        #expect(ContourBuilder.segments(in: ElevationGrid(width: 2, height: 2, values: [5, 5, 5, 5]), interval: 10).isEmpty)
        #expect(ContourBuilder.segments(in: ElevationGrid(width: 2, height: 2, values: [-20, -5, -20, -5]), interval: 10).isEmpty)
    }

    @Test func smoothingKeepsFlatGridAndSize() {
        let grid = ElevationGrid(width: 3, height: 3, values: Array(repeating: 7, count: 9))
        #expect(grid.smoothed() == grid)
    }

    @Test func intervalShrinksWithZoom() {
        #expect(ContourBuilder.interval(forZoom: 11) == 50)
        #expect(ContourBuilder.interval(forZoom: 14) == 20)
        #expect(ContourBuilder.interval(forZoom: 16) == 10)
    }
}
