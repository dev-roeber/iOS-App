import Foundation
import Testing
@testable import LH2GPXCore

struct ProfileTests {
    private func line(_ elevations: [Double?], secondsApart: Double = 60) -> [TrackPoint] {
        elevations.enumerated().map { index, elevation in
            TrackPoint(
                latitude: 47.0 + Double(index) * 0.001, // ~111 m je Schritt
                longitude: 11.0,
                timestamp: Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * secondsApart),
                elevation: elevation
            )
        }
    }

    @Test func elevationFollowsDistance() {
        let samples = TrackProfile.elevation(line([500, nil, 520]))
        #expect(samples.count == 2)
        #expect(samples[0].distance == 0)
        #expect(abs(samples[1].distance - 222) < 2)
        #expect(samples[1].elevation == 520)
    }

    @Test func speedIsMetersPerSecond() {
        let samples = TrackProfile.speed(line([nil, nil, nil]), window: 1)
        #expect(samples.count == 2)
        #expect(abs(samples[0].speed - 111.2 / 60) < 0.05)
    }

    @Test func speedSkipsImplausibleJumps() {
        let samples = TrackProfile.speed(line([nil, nil], secondsApart: 1))
        #expect(samples.isEmpty)
    }

    @Test func ascentIgnoresNoise() {
        let result = TrackProfile.ascentDescent(line([100, 101, 100, 102, 110, 105, 100]))
        #expect(result.ascent == 10)
        #expect(result.descent == 10)
    }

    @Test func downsampleKeepsEnds() {
        let values = Array(0..<1000)
        let reduced = TrackProfile.downsample(values, to: 10)
        #expect(reduced.count == 10)
        #expect(reduced.first == 0)
        #expect(reduced.last == 999)
    }
}
