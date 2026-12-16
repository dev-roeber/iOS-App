import Foundation
import Testing
@testable import LH2GPXCore

struct SimplifierTests {
    @Test func straightLineKeepsEnds() {
        let points = (0..<100).map { TrackPoint(latitude: 47 + Double($0) * 0.0001, longitude: 11) }
        let simple = TrackSimplifier.simplify(points, tolerance: 1)
        #expect(simple.count == 2)
        #expect(simple.first == points.first)
        #expect(simple.last == points.last)
    }

    @Test func cornerIsKept() {
        let up = (0...50).map { TrackPoint(latitude: 47 + Double($0) * 0.0001, longitude: 11) }
        let right = (1...50).map { TrackPoint(latitude: 47.005, longitude: 11 + Double($0) * 0.0001) }
        let simple = TrackSimplifier.simplify(up + right, tolerance: 5)
        #expect(simple.count == 3)
        #expect(simple[1] == up.last)
    }

    @Test func smallNoiseIsRemovedButShapeStays() {
        let points = (0..<1000).map { i in
            TrackPoint(latitude: 47 + Double(i) * 0.00005 + (i.isMultiple(of: 2) ? 0.000005 : 0), longitude: 11 + sin(Double(i) / 100) * 0.01)
        }
        let simple = TrackSimplifier.simplify(points, tolerance: 5)
        #expect(simple.count < 200)
        #expect(simple.count > 5)
        let lengthRatio = TrackStats.totalDistance(simple) / TrackStats.totalDistance(points)
        #expect(lengthRatio > 0.95)
    }

    @Test func shortInputUnchanged() {
        let points = [TrackPoint(latitude: 1, longitude: 1), TrackPoint(latitude: 2, longitude: 2)]
        #expect(TrackSimplifier.simplify(points, tolerance: 10) == points)
    }
}
