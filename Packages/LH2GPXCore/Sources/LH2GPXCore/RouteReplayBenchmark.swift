import Foundation

/// Synthetic workload only. Measures CPU wall time, not UI frames or energy.
public enum RouteReplayBenchmark {
    public struct Result: Sendable {
        public let points: Int
        public let lookups: Int
        public let preparationSeconds: Double
        public let lookupSeconds: Double
        public let checksum: Double
    }

    public static func run() throws -> Result {
        let count = 50_000, lookups = 20_000
        let date = Date(timeIntervalSince1970: 0)
        var points = [TrackPoint]()
        points.reserveCapacity(count)
        for i in 0..<count {
            if i.isMultiple(of: 512) { try Task.checkCancellation() }
            points.append(TrackPoint(latitude: 45 + Double(i) * 0.00001,
                                     longitude: 10 + Double(i) * 0.00001,
                                     timestamp: date.addingTimeInterval(Double(i))))
        }
        let start = ContinuousClock.now
        let replay = try RouteReplay(points: points)
        let prepared = ContinuousClock.now
        var checksum = 0.0
        for i in 0..<lookups {
            if i.isMultiple(of: 512) { try Task.checkCancellation() }
            let t = Double((i * 7919) % (count - 1)) + 0.5
            checksum += replay.sample(at: t).meters
        }
        let end = ContinuousClock.now
        func seconds(_ duration: Duration) -> Double {
            Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        }
        return Result(points: count, lookups: lookups, preparationSeconds: seconds(start.duration(to: prepared)),
                      lookupSeconds: seconds(prepared.duration(to: end)), checksum: checksum)
    }
}
