/// Shared by the compact and full-screen maps. Indices include both end
/// points so adjacent runs share a vertex without losing a segment.
struct OverviewSpeedRun: Equatable, Sendable {
    let indices: ClosedRange<Int>
    let normalized: Double
}

enum OverviewSpeedPlan {
    // At most 300 selected paths today, each with a halo and one stroke.
    static let lineLimit = 600

    static func runs(samples: [Double], routeCount: Int) -> [OverviewSpeedRun] {
        guard samples.count >= 2, routeCount > 0 else { return [] }
        let budget = lineLimit / routeCount - 1
        guard budget > 0 else { return [] }
        var result: [OverviewSpeedRun] = []
        var start = 0
        var band: Int?
        for i in 0..<(samples.count - 1) {
            let a = samples[i], b = samples[i + 1]
            guard a.isFinite, b.isFinite, a >= 0, b >= 0 else { return [] }
            let next = Int((min((a + b) / 33.4, 1) * 32).rounded())
            if let previous = band, previous != next {
                // A uniform stroke for the entire path is preferable to a
                // partial track. Empty runs select that existing fallback.
                guard result.count + 1 < budget else { return [] }
                result.append(OverviewSpeedRun(indices: start...i, normalized: Double(previous) / 32))
                start = i
            }
            band = next
        }
        if let band {
            result.append(OverviewSpeedRun(indices: start...(samples.count - 1), normalized: Double(band) / 32))
        }
        return result
    }
}
