import Foundation

/// Body sizes and reported tokens only. No prompt, response, endpoint, or key.
public struct AIDiagnosticSample: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var date = Date()
    public let provider: String
    public let stage: String
    public var http: Int?
    public var seconds: Double = 0
    public var firstText: Double?
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var sentBytes: Int = 0
    public var receivedBytes: Int = 0
    public var result: String = ""
    public var finishReason: String?
    public var route: String?

    public init(provider: String, stage: String) {
        self.provider = provider
        self.stage = stage
    }

    public static func retained(_ entries: [Self], now: Date = .now) -> [Self] {
        let cutoff = now.addingTimeInterval(-30 * 86400)
        return Array(entries.filter { $0.date >= cutoff && $0.date <= now }
            .sorted { $0.date > $1.date }.prefix(100))
    }
}

public struct AIUsageSummary: Sendable {
    public let count: Int
    public let successes: Int
    public let httpSuccesses: Int
    public let httpReports: Int
    public let reportedInput: Int?
    public let reportedOutput: Int?
    public let tokenReports: Int
    public let sentBytes: Int
    public let receivedBytes: Int
    public let medianSeconds: Double?
    public let p95Seconds: Double?

    public init(_ samples: [AIDiagnosticSample]) {
        count = samples.count
        successes = samples.filter { $0.result == "OK" }.count
        httpSuccesses = samples.filter { $0.http == 200 }.count
        httpReports = samples.filter { $0.http != nil }.count
        let inputs = samples.compactMap(\.inputTokens).filter { (0...2_000_000).contains($0) }
        let outputs = samples.compactMap(\.outputTokens).filter { (0...2_000_000).contains($0) }
        reportedInput = inputs.isEmpty ? nil : inputs.reduce(0,+)
        reportedOutput = outputs.isEmpty ? nil : outputs.reduce(0,+)
        tokenReports = samples.filter { sample in
            guard let input = sample.inputTokens, let output = sample.outputTokens else { return false }
            return (0...2_000_000).contains(input) && (0...2_000_000).contains(output)
        }.count
        sentBytes = samples.reduce(0) { $0 + min(2_097_152,max(0,$1.sentBytes)) }
        receivedBytes = samples.reduce(0) { $0 + min(2_097_152,max(0,$1.receivedBytes)) }
        let times = samples.map(\.seconds).filter { $0.isFinite && $0 >= 0 }.sorted()
        func percentile(_ fraction: Double) -> Double? {
            guard !times.isEmpty else { return nil }
            let rank = max(0,Int(ceil(Double(times.count) * fraction)) - 1)
            return times[rank]
        }
        medianSeconds = percentile(0.5)
        p95Seconds = percentile(0.95)
    }
}
